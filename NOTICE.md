# Sources and attributions

All code in this repository is written from scratch. No file, function or excerpt is copied from another project.

## Speed Editor protocol

The following interoperability facts come from the description published by **Sylvain Munaut**, project [smunaut/blackmagic-misc](https://github.com/smunaut/blackmagic-misc), file `bmd.py` (Copyright (C) 2021 Sylvain Munaut, Apache-2.0):

- USB identifiers, key codes, LED bits, jog wheel modes, input and output report formats;
- the authentication steps and the response function, with its two tables of 8 constants and its mask.

They are reimplemented in Swift in `Sources/SpeedEditorKit/Auth.swift` and `Protocol.swift`.

## Authentication test vectors

The 8 challenge → response pairs in `Tests/SpeedEditorKitTests/AuthTests.swift` come from the **FreeWheel** project ([brinkercode/freewheel](https://github.com/brinkercode/freewheel), v1.1.4, `crates/freewheel-core/src/auth_vectors.txt`, MIT license, Copyright (c) 2026 brinkercode). They are reference data only; no FreeWheel code is used.

## TourBox-like behaviours

The behaviours we imitate (menus, floating panel, key map) are described from TourBox's public documentation; see `TOURBOX-ANALYSE.md`. No TourBox code, visuals or names are reused.

## Trademarks

DaVinci Resolve, DaVinci Speed Editor and Blackmagic Design are trademarks of Blackmagic Design Pty Ltd. TourBox is a trademark of its owner. Adobe Lightroom Classic is a trademark of Adobe. This project is independent and is not affiliated with, endorsed by or sponsored by any of them.
