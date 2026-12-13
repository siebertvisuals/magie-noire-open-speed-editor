# TourBox → Speed Editor: behaviour analysis and adaptation

Status: 2026-12-06. This document **replaces sections 5 and 6 of `SPEC.md`** (Lightroom control and interaction model); the rest of the spec stands.

## 0. "Clean room" rule

We imitate **behaviours**, never code, visuals or names.

- **Allowed sources**: TourBox's public documentation (manual, tutorials, product pages), tests, reviews. No decompiling of TourBox Console, no capture of its traffic, no reuse of its icons, templates, texts or function names ("TourMenu", "Dynamic Panel", "HoverAdjust" remain theirs: we use our own names below).
- **No third-party code** either: neither FreeWheel (MIT though), nor MIDI2LR (GPL), nor bmse-midi. They were read to understand; everything is rewritten.
- **Speed Editor protocol**: the authentication algorithm is interoperability data; we implement it ourselves from its description and validate it against test vectors that **we** capture from the device (FreeWheel's can serve as a cross-check, with the source credited).
- I am not a lawyer: if the app is ever distributed or sold, a quick legal opinion on this point is worth it.

## 1. What TourBox does (from its public documentation)

| Feature | Observed behaviour | Source |
|---|---|---|
| **Per-key context menu** | Each key can open its own menu (shortcuts, built-in functions, macros, separators). The *scroll* wheel steps through entries, a click on the *knob* (or the mouse) runs one. Another key closes it. Template, text size and appearance position are adjustable. | [TourMenu](https://www.tourboxtech.com/manual/tourmenu), [tutorial](https://www.tourboxtech.com/en/news/how-to-use-tourmenu-in-tourbox.html) |
| **Adjusting the selected slider** | The *knob* changes the active Lightroom slider; pressing the *knob* resets it. With the menu: key → pick a slider with the wheel → adjust with the knob → press = original value. | [4 Lightroom tips](https://www.tourboxtech.com/en/news/how-to-use-tourbox-in-lightroom.html) |
| **Hover adjust** | Point at a slider with the mouse without clicking, then turn the knob. | same |
| **HUD** | Permanent display of the assigned commands (at least for the D-pad), adjustable color, size and opacity; changes with the active preset. A "guide" shows the full map of the device. | [HUD and guide](https://www.tourboxtech.com/manual/hud-guide-and-notice), [HUD tutorial](https://www.tourboxtech.com/en/news/how-to-use-hud-in-tourbox.html) |
| **Action types** | Shortcut, mouse action, built-in function (software, system, console), macro (shortcuts, mouse, delays, text, open file/URL), menu. | [Customize buttons](https://www.tourboxtech.com/manual/how-to-customize-buttons), [actions](https://www.tourboxtech.com/en/news/how-to-create-custom-actions.html) |
| **Press types** | Single; **double click** on any key; **combinations of at most two keys**; "up" mode (the held key becomes a modifier); "rep" mode (repeat while held). | same, [shortcuts](https://www.tourboxtech.com/en/news/how-to-customize-shortcuts.html) |
| **Rotaries** | Three (knob, scroll, dial) + wheel; three speeds (standard, slow 1, slow 2). | [Customize buttons](https://www.tourboxtech.com/manual/how-to-customize-buttons) |
| **Presets** | Automatic switch by frontmost app, a "Global" preset for the rest, several presets per app cycled by a key, on-screen notification on change. | [Presets](https://www.tourboxtech.com/manual/how-to-switch-among-presets), [tutorial](https://www.tourboxtech.com/en/news/how-to-switch-tourbox-presets.html) |
| **Floating panel (Dynamic Panel)** | A panel of sliders **that appears under the mouse** over the photo, to edit full screen without Lightroom's panels. Freely composed (add, sort, group). **Follows the module**: Library → culling, Develop → adjustments, Masks → dedicated panel. Values identical to Lightroom, numeric entry. | [Lightroom Classic](https://tourboxtech.com/photo-editing/tourbox-for-lightroom-classic/), [V2](https://www.tourboxtech.com/en/news/tourbox-dynamic-panel-v2.html) |
| **Special panels (V2)** | Tone curve (4 modes, add/move points with the knob, fine adjustment with the dial); Crop (angle, aspect with submenu, rotation, ratio, composition mode); Grading (hover a wheel, knob = hue, scroll = saturation, press = reset); Color mixer; **Presets** with live preview while scrolling. | same |
| **"Swing"** | Back-and-forth of the knob around a value for fine adjustment. | [Lightroom Classic](https://tourboxtech.com/photo-editing/tourbox-for-lightroom-classic/) |
| **Lightroom integration** | Requires Lightroom Classic 14.1+. When something goes wrong, TourBox asks to tick "Enable external controllers" in Lightroom's preferences: its functions therefore go through the official external-controller interface (Lightroom SDK), not keyboard shortcuts. *Deduction, not a documented fact.* | [V2](https://www.tourboxtech.com/en/news/tourbox-dynamic-panel-v2.html), TourBox search result |

Not found in the documentation: long press, the HUD hide delay, the exact menu layout (list/wheel), the maximum number of entries. We set our own values.

## 2. The hardware difference that changes everything

| | TourBox Elite | Speed Editor |
|---|---|---|
| Rotaries | 3 + wheel, including a **clickable** knob | **A single wheel**, not clickable, 3 hardware modes |
| Keys | ~11-14 | **~40**, several with **LEDs** |
| Combinations | 2 keys | the device reports several keys held at once: combinations possible |
| Feedback | haptic (recent models) | LEDs on keys and wheel modes |

Consequences:
1. We cannot "pick with the scroll, adjust with the knob" in parallel. We need a **mode**: either the wheel selects (key held), or it adjusts.
2. We have **many more keys**: less need for nested menus. Keys can target a slider or a group directly.
3. The knob click (reset, validate) must become a **dedicated key** or a double press.
4. **LEDs** are a real plus: they show state (group, mode, fine) without looking at the screen.

## 3. Behaviours adapted to the Speed Editor

Our own names: **Quick Menu**, **Floating Panel**, **Key Map**, **Profiles**.

### 3.1 The wheel: three roles, chosen with the SHTL / JOG / SCRL keys
- **Adjust** (SHTL LED): adjusts the active slider in Lightroom. Acceleration depends on rotation speed (replaces TourBox's three speeds with a continuous curve, more natural on a heavy wheel).
- **Navigate** (JOG LED): previous/next photo at each notch.
- **Scroll** (SCRL LED): mouse wheel (generic scrolling, also outside Lightroom).

### 3.2 Pick, then adjust (equivalent of menu + knob)
- **Hold a group key** (e.g. TRIM IN = Light): the Floating Panel opens on that group, the wheel **steps through** the sliders, LED on.
- **Release**: the highlighted slider becomes active, the wheel goes back to adjusting.
- **Short press** on the same key: reopens the last slider used in that group without stepping through.
- Variant without holding (like the TourBox menu): short press = open, wheel = choose, second press = validate, ESC = close. Configurable per key.

### 3.3 The knob's gestures, without a knob
| TourBox | Speed Editor |
|---|---|
| Knob press = reset | dedicated **RESET** key (e.g. CUT); double press on the group key = reset the active slider |
| Dial = fine adjustment | **ROLL held** = fine steps (÷4); or the wheel turned slowly (acceleration curve) |
| Swing | natural: the acceleration curve gives minimal steps at low speed |
| Original value ("restore when the menu opened") | **ESC** during adjustment = back to the value before the adjustment session |

### 3.4 Press types (taken from TourBox, extended)
Single · double · **long** (> 400 ms, adjustable) · **combination** (held key + other key, at most two in v1) · **key + wheel** (a held key changes what the wheel does, e.g. CAM 1 held + wheel = step through presets) · **repeat** while held (navigation).

### 3.5 Actions
Keyboard shortcut · Lightroom action (through our plugin, see §4) · macro (shortcuts, delays, text) · open app/file/URL · quick menu · change profile · system action (volume, brightness).

### 3.6 Floating Panel (equivalent of Dynamic Panel)
- Appears **near the mouse** or at a fixed position (setting), does not take Lightroom's focus.
- **Follows the Lightroom module**: Library → culling (stars, flags, colors); Develop → slider groups; Masks → mask sliders. The plugin tells the app which module is active.
- Values **read from Lightroom** (not just our estimates): the display stays right when you touch the mouse.
- Composable: groups and sliders defined in the config.
- Auto-hides after N seconds of inactivity (default 2 s), adjustable, or pinned.

### 3.7 Key Map (equivalent of HUD + guide)
- Dedicated key (e.g. FULL VIEW): shows a map of the Speed Editor with the current profile's actions, on screen while held.
- Brief notification when the profile changes (can be disabled).

### 3.8 Profiles (equivalent of presets)
- One profile per frontmost app, a "Global" profile otherwise.
- Several profiles per app, cycled by a key; the SOURCE/TIMELINE LED or a dedicated LED shows which.
- Steps back when DaVinci Resolve is open.

### 3.9 Later (phase 2+)
Lightroom presets with live preview · tone curve · crop · grading · hover adjust (hard: Lightroom does not expose the slider under the mouse; to be studied).

## 4. Driving Lightroom: our own plugin (replaces MIDI2LR)

Since we write everything ourselves and TourBox most likely goes through the official interface:

- **A Lightroom Classic Lua plugin** (`SpeedToolbox.lrplugin`), written from scratch with the Adobe SDK:
  - `LrDevelopController`: read/write/increment a slider, reset it, know its range, show a panel, pick a tool.
  - `LrApplicationView`: know which module is active (for the Floating Panel).
  - `LrSocket`: local channel to the app (127.0.0.1 only).
- **The Swift app** talks to the plugin through this local socket: `nudge exposure +1`, `reset contrast`, `get exposure`; the plugin returns values and module changes.
- **Keyboard shortcuts** remain for what the SDK does not cover.
- Advantages: no virtual MIDI, no GPL dependency, real values shown in the overlay.
- Risk: Lightroom SDK latency on the wheel. To be measured with the first prototype; if it gets in the way, we batch notches (send "+3" rather than three "+1").

## 5. What this changes in the milestones

| # | Content |
|---|---|
| **M0** | HID + auth (written from scratch), real key map, LEDs, wheel, fake device for tests |
| **M1** | Lua plugin + local socket: the wheel adjusts Exposure, value read back |
| **M2** | Floating Panel: groups, pick/adjust, reset, fine, ESC = original value, module tracking |
| **M3** | Press types (double, long, combinations, key + wheel), per-app profiles, Key Map, quick menus |
| **M4** | Visual config, macros, presets with preview, special panels |
