# Speed Toolbox — spec v0 (draft)

Control **Lightroom Classic** with a Blackmagic **DaVinci Speed Editor**, TourBox-style: a full-screen overlay shown on a key press, and a wheel that adjusts the chosen value.

Status: draft of 2026-12-06 (historical; the code has moved on). **Sections 5, 6 and 11 are replaced by `TOURBOX-ANALYSE.md`** (a home-made Lightroom plugin instead of MIDI2LR, behaviours modelled on TourBox, everything written from scratch). Choices marked **[reco]** are recommendations to validate, **[?]** are open questions (section 10).

---

## 1. Goals

1. Edit photos in Lightroom Classic without touching mouse or keyboard for repetitive gestures: Develop sliders, rating, culling, navigation, undo.
2. A discreet **overlay**, usable full screen, showing the active tool and its value.
3. Everything is **remappable** (readable JSON file, a UI later).
4. 100 % local: no account, no telemetry, no network calls.

Out of scope for v1: Windows/Linux, software other than Lightroom Classic (planned in the architecture, not in the schedule), Lightroom CC (the cloud app), Bluetooth.

## 2. Hardware: what the Speed Editor offers

- ~40 keys (several with LEDs), **a single wheel** (jog) with 3 hardware modes (jog, shuttle, scroll), no potentiometers or extra encoders.
- Consequence: we cannot adjust several sliders in parallel like with a TourBox. The model is **"I pick a parameter, the wheel adjusts it"**.
- The HID protocol requires **authentication** (challenge/response) and periodic renewal. References: `smunaut/blackmagic-misc` (`bmd.py`) and FreeWheel's `crates/freewheel-core/src/auth.rs` (with test vectors in `auth_vectors.txt`).
- Only one program can hold the device at a time: **incompatible with DaVinci Resolve being open** (detect it and step back, like FreeWheel).

## 3. Architecture

```
Speed Editor ──HID──> [HID layer + auth] ──events──> [Engine: modes, profiles, state]
                                                          │            │
                                          ┌───────────────┘            └───────────────┐
                                          v                                            v
                                 [Lightroom outputs]                              [Overlay (UI)]
                                  • virtual MIDI → MIDI2LR                         • panel/radial
                                  • keyboard shortcuts (CGEvent)                   • value HUD
                                          │
                                          v
                                   Lightroom Classic
                                          ^
                   Speed Editor LEDs <────┘ (state feedback, engine side)
```

Principles:
- **Abstract outputs** (`Output`: `setParam`, `nudgeParam`, `sendShortcut`). v1 = MIDI2LR + shortcuts. A home-made Lua plugin can replace MIDI2LR later without touching the engine.
- **Pure, testable engine**: inputs = key/wheel events; outputs = commands + overlay/LED updates. No UI or HID inside, so it can be tested with a fake device (idea taken from FreeWheel's `simulator.rs` and bmse-midi's `dummy_speed_editor.py`).

## 4. Tech stack **[reco]**

**Native Swift, menu bar app** (SwiftUI + AppKit), macOS 14+.

Why: macOS-only target; the overlay needs non-activating `NSPanel`s above full-screen apps, which is more direct natively; CoreMIDI (virtual port), CGEvent and IOKit HID are Apple APIs. Alternative: Rust/Tauri (like FreeWheel), more portable but the overlay and CoreMIDI need a native bridge. Reconsider only if a Windows port becomes a goal.

HID: IOKit HID Manager directly (or `hidapi`). Auth: Swift port of `bmd.py`, validated against FreeWheel's test vectors.

## 5. Controlling Lightroom Classic

| Route | Pros | Cons | Use |
|---|---|---|---|
| **MIDI to MIDI2LR** (virtual CoreMIDI port created by our app) **[reco v1]** | Direct control of Develop sliders (exposure, contrast, HSL, etc.), absolute or relative values, no Lua to write | Depends on a third-party plugin (GPL) the user must install; wheel latency to be measured | Sliders, tools, modules |
| **Keyboard shortcuts** (CGEvent) | No prerequisites | No continuous value, depends on Lightroom's shortcuts | Rating, flags, navigation, undo, copy/paste settings |
| **Home-made Lua plugin** (LrDevelopController, local socket) | Full control, no dependency | More work, Lightroom SDK to learn | Later, if MIDI2LR is limiting |

The MIDI2LR profile (`.xml`) would be **generated** by our app from our parameter table, to avoid manual mapping (bmse-midi has a `generate_profiles.py` that already does this: to be read as a reference).

## 6. Interaction model

### 6.1 Concepts
- **Active parameter**: the one the wheel adjusts (e.g. Exposure).
- **Group/page**: a set of parameters (Light, Color, Detail, Crop…), like a TourBox page.
- **Overlay**: display of the current group and the active parameter.

### 6.2 Gestures **[reco]**
- **Hold a "tool" key**: the overlay appears, the wheel steps through the group's parameters; **releasing** validates the active parameter.
- **Wheel alone (no key held)**: adjusts the active parameter; the value HUD appears for 1 s then fades.
- **Shift key (modifier)**: fine adjustment; another key: coarse step.
- **Wheel double click / dedicated key**: reset the parameter (equivalent of double-clicking the slider).
- **Direct keys**: rating 1-5, flags, previous/next image, undo, before/after, copy/paste settings, auto, etc.

### 6.3 Initial key mapping **[to refine at the first hardware test]**
The Speed Editor has key groups by function (source, trim, edit, timeline…) whose names do not match photography. We reassign them by **position**, not by name. The first deliverable (M0) includes a key map with their real identifiers.

### 6.4 LED feedback
Active group's key lit; wheel-mode LED; fine/normal indication.

## 7. Overlay

- Non-activating `NSPanel` (does not take Lightroom's focus), level above full screen (`canJoinAllSpaces`, `fullScreenAuxiliary`), click-through.
- **Two elements**: the group panel (list/grid of parameters, the current one highlighted) and the value HUD (name, value, mini bar).
- Configurable position (screen edge, near the cursor, or fixed), multi-display: the Lightroom window's display.
- Neutral dark theme (must not distort color perception while retouching: neutral grey background, no vivid colors).
- Can be disabled ("no overlay" mode: LEDs only).

## 8. Configuration

- A versioned JSON file in `~/Library/Application Support/SpeedToolbox/` (published schema, strict validation like FreeWheel).
- Contents: profiles, groups, parameters (name, MIDI2LR identifier, range, normal/fine step, curve), keys → actions, overlay options.
- Profile **per frontmost application** (NSWorkspace): Lightroom active = photo profile; other app = nothing (or generic shortcuts).
- Configuration UI: **not in v1** (JSON editing + hot reload); visual UI in M4.

## 9. Permissions, security, distribution

- macOS: **Input Monitoring** (HID), **Accessibility** (CGEvent shortcuts). No network access, no automatic updates in v1.
- v1 distribution: local build / personal use, not notarized. Notarization only if shared.
- No secrets, no accounts. Local logs without private values.

## 10. Open questions **[?]**

1. **Native Swift or Rust/Tauri?** (reco Swift; tell me if a Windows port matters.)
2. **Is MIDI2LR already installed** in your Lightroom? If not, we install it at the start of M1.
3. **Which adjustments do you use most** in Develop? This decides the groups and the initial mapping (top 10-15 parameters, plus your culling gestures).
4. **Overlay: radial or panel?** A TourBox-style wheel is pretty but the single wheel favors a panel/list. I propose the panel in M2 and we try the radial afterwards.
5. **Bluetooth or USB-C?** v1 over USB; Bluetooth adds complexity (reconnection, authentication).
6. Do you plan to **share the app** someday? (conditions notarization, license, name, and care with trademarks: "DaVinci" and "Blackmagic" must not appear in the product name.)

## 11. Milestones

| # | Content | Success criterion |
|---|---|---|
| **M0** | HID + auth + key map, LEDs, wheel, fake device for tests | All keys and the wheel readable in a log; LEDs controllable; tests without hardware |
| **M1** | Virtual MIDI output + generated MIDI2LR profile | Wheel adjusts Exposure in Lightroom; 5-10 parameters + direct keys |
| **M2** | Overlay (panel + HUD), hold/release gestures, fine shift, reset | Usable full screen on Lightroom without stealing focus |
| **M3** | Full JSON config, per-app profiles, hot reload, LED feedback | Remap a key without recompiling |
| **M4** | Config UI, overlay options, polish, possible radial overlay | To be decided after real use |

## 12. Risks

- **HID auth**: the periodic renewal can cut the device off if mishandled → long-duration tests (> 30 min) in M0.
- **Wheel latency through MIDI2LR**: to measure in M1; plan B = Lua plugin + socket.
- **Overlay and macOS full screen**: Spaces behaviour to check early (overlay prototype from M0/M1).
- **Wheel resolution**: a single wheel for all adjustments; per-parameter acceleration curves will be needed.
- **Dependence on an unofficial protocol**: Blackmagic could change it (unlikely, but possible).
