# Changelog

## Unreleased

- Language selection (English or French) in Settings › General. The choice applies immediately; a first run follows the Mac's language.
- The Masking tool no longer pops the floating panel up by itself.

## 0.6.0-beta.1 (work in progress)

First public beta. Expect rough edges; tested on one machine (macOS 26, Lightroom Classic 16.0, Speed Editor over USB).

- Interface, comments and documentation are now in English. Existing French configuration files keep working (old group names such as `group:Lumière` are still understood), but their custom labels stay as written.
- Full Develop Panel with an editable tone curve (RGB / Red / Green / Blue).
- Live preset preview, one undoable step at a time (Cmd+Z is sent to Lightroom, only while it is frontmost).
- Pressing a group key again cycles through that group's sliders; pressing a quick-menu or preset key again moves to the next row (hold to confirm).
- Key Map now fills almost the whole screen.
- Lightroom plugin 0.2.9.

Known issues: not notarized (right-click › Open the first time); Lightroom menu commands (`lrmenu:`) use the menu names of your Lightroom language.
