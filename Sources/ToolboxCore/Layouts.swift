import Foundation

/// Ready-made layouts for Lightroom Classic, applicable from the Settings.
public enum LightroomLayout: String, CaseIterable, Sendable {
    /// A single layout, the same in all modules.
    case classic
    /// Two layers that change by themselves with the module: culling in Library, editing in Develop.
    case sortAndEdit

    public var title: String {
        switch self {
        case .classic: "Classic: a single layout"
        case .sortAndEdit: "Cull and edit: automatic layers depending on the module"
        }
    }

    public var detail: String {
        switch self {
        case .classic:
            "The same keys everywhere: stars on CAM 1 to 5, slider groups on TRIM IN/OUT, SLIP SRC/DEST."
        case .sortAndEdit:
            "The left hand stays on the middle pad. Library: stars at the bottom, flags in the middle, colors while holding the thumb (STOP/PLAY), views on the TRANS row. Develop: Light, Color, Presence, Detail panels in the middle, undo / redo at the bottom, culling while holding the thumb. STOP/PLAY = next photo."
        }
    }

    public var profiles: [Profile] {
        switch self {
        case .classic: Config.defaults.profiles.filter { $0.apps.contains(Config.lightroomBundleID) }
        case .sortAndEdit: [Self.library, Self.develop]
        }
    }

    // MARK: Library layer

    private static func b(_ press: String? = nil, double: String? = nil, long: String? = nil) -> KeyBinding {
        KeyBinding(press: press.map { ActionSpec($0)! }, double: double.map { ActionSpec($0)! }, long: long.map { ActionSpec($0)! })
    }

    /// Keys common to both layers: same places, same gestures.
    private static func common() -> [String: KeyBinding] {
        [
            "ESC": b("escape"),
            "FULL VIEW": b("keymap"),
            "SYNC BIN": b("key:⇧⌘C | Copy settings"),
            "AUDIO LEVEL": b("key:⇧⌘V | Paste settings"),
            "SOURCE": b("lr:module library | Library"),
            "TIMELINE": b("lr:module develop | Develop"),
            "SHTL": b("wheel:adjust"), "JOG": b("wheel:navigate"), "SCRL": b("wheel:scroll"),
            // The thumb: next photo; held, it switches layer (see the combinations).
            "STOP/PLAY": b("lr:next | Next photo"),
        ]
    }

    /// Culling: stars at the bottom and right, flags in the middle, previous at the top right.
    private static func sortKeys() -> [String: KeyBinding] {
        [
            "CAM 1": b("lr:rating 1", double: "lr:rating 0"), "CAM 2": b("lr:rating 2"), "CAM 3": b("lr:rating 3"),
            "AUDIO ONLY": b("lr:rating 4"), "VIDEO ONLY": b("lr:rating 5"),
            "CAM 4": b("lr:reject | Reject"), "CAM 5": b("lr:unflag | Unflag"), "CAM 6": b("lr:pick | Pick"),
            "LIVE O/WR": b("lr:previous | Previous photo"),
        ]
    }

    private static func sortCombos(held: String) -> [Combo] {
        [
            ("CAM 1", "lr:rating 1"), ("CAM 2", "lr:rating 2"), ("CAM 3", "lr:rating 3"),
            ("AUDIO ONLY", "lr:rating 4"), ("VIDEO ONLY", "lr:rating 5"),
            ("CAM 4", "lr:reject | Reject"), ("CAM 5", "lr:unflag | Unflag"), ("CAM 6", "lr:pick | Pick"),
            ("LIVE O/WR", "lr:previous | Previous photo"),
            ("CAM 7", "lr:rotate left | Rotate left"), ("CAM 8", "lr:rotate right | Rotate right"),
        ].map { Combo(held: held, key: $0.0, action: ActionSpec($0.1)!) }
    }

    // MARK: Library layer

    static let library: Profile = {
        var keys = common()
        keys.merge(sortKeys()) { $1 }
        keys.merge([
            // Left block: organization, export, rare settings.
            "SMART INSRT": b("key:B | Quick collection", double: "key:⌘B | Show quick collection"),
            "APPND": b("key:⌘G | Stack"),
            "RIPL O/WR": b("key:⇧⌘G | Unstack"),
            "CLOSE UP": b("key:Z | Zoom"),
            "PLACE ON TOP": b("key:I | View info"),
            "SRC O/WR": b("key:L | Lights out"),
            "IN": b("key:⇧⌘E | Export…"),
            "OUT": b("key:⌥⇧⌘E | Export (previous settings)"),
            "TRIM IN": b("key:⌘E | Edit in Photoshop"),
            "TRIM OUT": b("key:⇧⌘S | Sync settings"),
            "CUT": b("advance"),
            // Views row, within easy reach.
            "TRANS": b("key:E | Loupe"),
            "SPLIT": b("key:G | Grid"),
            "SNAP": b("key:C | Compare"),
            "RIPL DEL": b("key:N | Survey"),
            // Top of the pad: rotation and menu.
            "CAM 7": b("lr:rotate left | Rotate left"),
            "CAM 8": b("lr:rotate right | Rotate right"),
            "CAM 9": b("menu:lightroom"),
        ]) { $1 }
        // Thumb held: colors, in the places of the stars.
        let colors: [(String, String)] = [
            ("CAM 1", "lr:label red"), ("CAM 2", "lr:label yellow"), ("CAM 3", "lr:label green"),
            ("AUDIO ONLY", "lr:label blue"), ("VIDEO ONLY", "lr:label purple"), ("CAM 5", "lr:label none | No label"),
        ]
        return Profile(
            name: "Cull and edit · Library",
            apps: [Config.lightroomBundleID],
            modules: ["library"],
            panel: true,
            wheel: .navigate,
            keys: keys,
            combos: colors.map { Combo(held: "STOP/PLAY", key: $0.0, action: ActionSpec($0.1)!) },
            menus: ["lightroom": Config.defaults.profiles[0].menus["lightroom"] ?? []]
        )
    }()

    // MARK: Develop layer

    static let develop: Profile = {
        var keys = common()
        keys.merge([
            // Left block: tools (then back to the mouse), rare settings.
            "SMART INSRT": b("lr:tool crop"),
            "APPND": b("lr:tool masking"),
            "RIPL O/WR": b("lr:tool dust | Spot removal"),
            "CLOSE UP": b("lr:tool loupe | Close the tool"),
            "PLACE ON TOP": b("key:W | White balance"),
            "SRC O/WR": b("lr:autotone", long: "lr:reset-all"),
            "IN": b("presets", long: "presets:fav | Favorite presets"),
            "OUT": b("menu:crop | Crop formats"),
            "TRIM IN": b("lr:rotate left | Rotate left"),
            "TRIM OUT": b("lr:rotate right | Rotate right"),
            "ROLL": b("key:J | Clipping"),
            "SLIP SRC": b("key:Z | Zoom"),
            "SLIP DEST": b("key:F | Full screen"),
            "TRANS DUR": b("group:Calibrage"),
            "CUT": b("advance"),
            "DIS": b("value"),
            "SMTH CUT": b("preset:apply"),
            // Groups row: crop and color mixer.
            "TRANS": b("group:Recadrage"),
            "SPLIT": b("group:Teinte"),
            "SNAP": b("group:Saturation"),
            "RIPL DEL": b("group:Luminance"),
            // Top of the pad: curve, wheels, menu; precision at the end.
            "CAM 7": b("curve | Tone curve"),
            "CAM 8": b("grade | Grading wheels"),
            "CAM 9": b("menu:lightroom"),
            "LIVE O/WR": b("fine"),
            // Middle row: the three everyday panels.
            "CAM 4": b("group:Light"),
            "CAM 5": b("group:Color"),
            "CAM 6": b("group:Presence"),
            "VIDEO ONLY": b("group:Detail"),
            // Bottom row: history, reset, before / after.
            "CAM 1": b("key:⌘Z | Undo"),
            "CAM 2": b("key:⇧⌘Z | Redo"),
            "CAM 3": b("reset"),
            "AUDIO ONLY": b("key:Y | Before / after"),
        ]) { $1 }
        var combos = sortCombos(held: "STOP/PLAY")
        combos += [
            Combo(held: "TRANS", key: "CAM 1", action: ActionSpec("lr:rotate left | Rotate left")!),
            Combo(held: "TRANS", key: "CAM 2", action: ActionSpec("lr:rotate right | Rotate right")!),
            Combo(held: "TRANS", key: "CAM 3", action: ActionSpec("macro:crop-swap | Swap ratio")!),
            Combo(held: "TRANS", key: "CAM 4", action: ActionSpec("macro:crop-lock | Lock ratio")!),
            Combo(held: "TRANS", key: "CAM 5", action: ActionSpec("macro:crop-grid | Crop grid")!),
            Combo(held: "TRANS", key: "CAM 6", action: ActionSpec("key:⌥⌘R | Reset crop")!),
            Combo(held: "TRANS", key: "CAM 7", action: ActionSpec("menu:crop | Formats")!),
            Combo(held: "TRANS", key: "CAM 8", action: ActionSpec("compose | Composition mode")!),
            Combo(held: "TRANS", key: "CAM 9", action: ActionSpec("fullpanel | Full panel")!),
            Combo(held: "SPLIT", key: "SNAP", action: ActionSpec("hsl-layout | HSL layout")!),
        ]
        return Profile(
            name: "Cull and edit · Develop",
            apps: [Config.lightroomBundleID],
            modules: ["develop"],
            panel: true,
            wheel: .adjust,
            keys: keys,
            combos: combos,
            menus: Config.defaults.profiles[0].menus
        )
    }()
}

public extension Config {
    /// Replaces the Lightroom profiles with a ready-made layout; the other profiles stay.
    func applying(_ layout: LightroomLayout) -> Config {
        var out = self
        let isLightroom: (Profile) -> Bool = { $0.apps.contains(Config.lightroomBundleID) }
        let at = out.profiles.firstIndex(where: isLightroom) ?? 0
        out.profiles.removeAll(where: isLightroom)
        out.profiles.insert(contentsOf: layout.profiles, at: min(at, out.profiles.count))
        for (k, m) in Config.defaults.macros where out.macros[k] == nil { out.macros[k] = m }
        return out
    }
}
