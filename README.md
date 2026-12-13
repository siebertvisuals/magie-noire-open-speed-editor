# Magie noire: open speed editor

Turn a Blackmagic **DaVinci Speed Editor** into a TourBox-style controller for **Adobe Lightroom Classic** on macOS: a floating develop panel, per-key menus, a full key map, per-app profiles, and the jog wheel as a precise slider knob.

Everything is written from scratch in Swift (no TourBox, FreeWheel or MIDI2LR code). It runs 100 % locally: no account, no telemetry, no network access beyond `127.0.0.1`. See [NOTICE.md](NOTICE.md) for attributions, [SPEC.md](SPEC.md) for the original spec and [TOURBOX-ANALYSE.md](TOURBOX-ANALYSE.md) for the behaviour analysis.

> **Beta (0.6.0-beta.1), work in progress.** Expect rough edges. See [CHANGELOG.md](CHANGELOG.md).

## What it does

- **Floating panel** over Lightroom (also in full screen): sliders grouped as Light, Color, Presence, Detail. Hold a group key and turn the wheel to pick a slider, release to select it; press the group key again to jump to the next slider (it loops). The wheel adjusts, ROLL held = fine steps, CUT = reset, ESC = back to the value before the edit.
- **Full Develop panel** with an editable tone curve (RGB / Red / Green / Blue channels, click to add a point, drag, double-click to remove, wheel on a hovered point).
- **Live preset preview**: scroll through presets and see each one applied temporarily (one undoable step at a time, nothing stacked), then validate with a key.
- **Press types**: tap, double tap, long press, key combinations, key + wheel. The wheel has three roles: adjust (SHTL), navigate photos (JOG), scroll (SCRL).
- **Quick menus** opened by a key; pressing the same key again goes to the next line, holding it validates.
- **Key map** (hold FULL VIEW): a near full-screen picture of the device with the actions of the current profile.
- **Per-app profiles** (Lightroom Classic, Global), shareable as files; the app steps back when DaVinci Resolve is open.
- Special panels: composition/crop, color grading wheels, HSL by color.

## Requirements

- macOS 14+, Swift 6 toolchain.
- Lightroom Classic (developed against 16.0).
- A DaVinci Speed Editor, over USB (USB wins over Bluetooth). Close DaVinci Resolve first: only one program can hold the device.
- macOS permissions: **Accessibility** (shortcuts, scrolling) and **Input Monitoring** (HID).

## Install

1. Build and install the app:

   ```bash
   scripts/make-app.sh --install
   ```

   This builds `build/SpeedToolbox.app` (menu bar icon, no Dock icon) and copies it to `~/Applications`. The menu offers "launch at login".

   Without a signing identity the build is signed ad hoc and macOS asks for the Accessibility permission again after every rebuild. To keep it, create a code-signing certificate named **Speed Toolbox Local** once (Keychain Access › Certificate Assistant › Create a Certificate, type "Code Signing"); the script uses it automatically.

2. Install the Lightroom plugin: in Lightroom Classic, **File › Plug-in Manager › Add**, then choose the folder `lightroom/SpeedToolbox.lrplugin`. After updating the app, reload the plugin from the same dialog.
   - Plugin trace: `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SpeedToolbox-trace.txt`.
   - **File › Plug-in Extras › Speed Toolbox: status** shows the server state.

3. Configuration lives in `~/Library/Application Support/SpeedToolbox/config.json` (written on first launch, reloadable from the menu bar icon). Actions are plain text: `lr:rating 3`, `key:⇧⌘C | Copy settings`, `menu:lightroom`, `wheelhold:navigate`… (full list in `Sources/ToolboxCore/Action.swift`).

## Architecture

| Target | Role |
|---|---|
| `SpeedEditorKit` | HID protocol, authentication, session (keys → press/release, LEDs, wheel mode), IOKit transport, fake device for tests, wheel stepper |
| `LightroomKit` | Text protocol and connection to the plugin (auto reconnect) |
| `ToolboxCore` | Engine (profiles, press types, menus, panels, curve editor), slider catalog, config |
| `speed-toolbox` | The menu bar app: overlays, panels, settings |
| `se-probe` | Command-line probe: logs keys, wheel and battery, lights the LEDs of held keys |
| `se-lightroom` | Command-line demo of the Lightroom link |
| `lightroom/SpeedToolbox.lrplugin` | Lua plugin (Adobe SDK): listens on `127.0.0.1:58761` (commands) and `58762` (events) |

Run the tests with `swift test` (no hardware needed).

### Lightroom SDK pitfalls found on the way

- On the tested Lightroom, `require` fails for any plugin module ("Could not load toolkit script"). The plugin therefore uses none: the whole server is in `Init.lua`, and state shared with `Status.lua` and `Shutdown.lua` goes through `LrPrefs`.
- `LrLogger` writes nothing; the trace is written with `io.open`.

## Device observations

- Authentication is accepted over USB; the announced timeout is 600 s and it is renewed automatically.
- All 43 keys answer with the expected codes; up to 6 keys held together are reported (combinations work).
- The battery report also arrives over USB without being asked.
- The wheel in relative mode: one turn ≈ 1.47 million units ≈ 4,096 steps of 360. Slow rotation produces isolated steps in the opposite direction, so the stepper has hysteresis. Pressing the wheel sends nothing: "validate" and "reset" live on keys.
- `se-probe` (`swift run se-probe`, `--seconds 30` to stop by itself, `--wheel-test`, `--jog-mode 0|1|2|3`) lists never-pressed keys and unknown codes on exit.

## Status

Personal project, beta, in active development, tested on one machine (Lightroom Classic 16.0). Expect rough edges. Issues and pull requests are welcome.

## License

[MIT](LICENSE) © siebertvisuals. Third-party attributions in [NOTICE.md](NOTICE.md).

*DaVinci, Blackmagic Design, TourBox and Lightroom are trademarks of their respective owners; this project is independent and unaffiliated.*
