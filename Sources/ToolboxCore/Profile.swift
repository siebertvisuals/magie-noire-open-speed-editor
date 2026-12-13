import Foundation
import SpeedEditorKit

/// What a key does in a profile.
public struct KeyBinding: Codable, Equatable, Sendable {
    public var press: ActionSpec?
    public var double: ActionSpec?
    public var long: ActionSpec?

    public init(press: ActionSpec? = nil, double: ActionSpec? = nil, long: ActionSpec? = nil) {
        self.press = press; self.double = double; self.long = long
    }
}

/// Held key + another key.
public struct Combo: Codable, Equatable, Sendable {
    public var held: String
    public var key: String
    public var action: ActionSpec

    public init(held: String, key: String, action: ActionSpec) {
        self.held = held; self.key = key; self.action = action
    }

    enum CodingKeys: String, CodingKey { case held, key, action = "do" }
}

public struct Profile: Codable, Equatable, Sendable {
    public var name: String
    /// App identifiers (bundle IDs). Empty = the "Global" profile.
    public var apps: [String]
    /// Shows the Floating Panel (Lightroom profiles).
    public var panel: Bool
    public var wheel: WheelRole
    /// Keys, by their printed name: "CAM 1", "TRIM IN"…
    public var keys: [String: KeyBinding]
    public var combos: [Combo]
    /// Quick Menus: entries "action | label", "-" for a separator.
    public var menus: [String: [String]]
    /// Lightroom modules where this profile applies ("library", "develop"…). Empty = all:
    /// this is what allows automatic "layers" depending on the module.
    public var modules: [String]

    public init(name: String, apps: [String] = [], modules: [String] = [], panel: Bool = false, wheel: WheelRole = .scroll,
                keys: [String: KeyBinding] = [:], combos: [Combo] = [], menus: [String: [String]] = [:]) {
        self.name = name; self.apps = apps; self.modules = modules; self.panel = panel; self.wheel = wheel
        self.keys = keys; self.combos = combos; self.menus = menus
    }

    enum CodingKeys: String, CodingKey { case name, apps, panel, wheel, keys, combos, menus, modules }

    /// Older configurations have no "modules": tolerated.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        apps = try c.decode([String].self, forKey: .apps)
        panel = try c.decode(Bool.self, forKey: .panel)
        wheel = try c.decode(WheelRole.self, forKey: .wheel)
        keys = try c.decode([String: KeyBinding].self, forKey: .keys)
        combos = try c.decode([Combo].self, forKey: .combos)
        menus = try c.decode([String: [String]].self, forKey: .menus)
        modules = try c.decodeIfPresent([String].self, forKey: .modules) ?? []
    }

    public func binding(_ key: Key) -> KeyBinding? { keys[key.label] }

    public func combo(held: Key, key: Key) -> ActionSpec? {
        combos.first { $0.held == held.label && $0.key == key.label }?.action
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var doubleDelay: TimeInterval
    public var longDelay: TimeInterval
    public var hideDelay: TimeInterval
    public var pauseWhenResolveRuns: Bool
    /// Presets: applies each preset live while browsing (undoable).
    public var presetPreview: Bool
    /// Favorite presets ("folder · name"), in the order Lightroom lists them.
    public var favoritePresets: [String] = []
    /// Size of the floating panels (1 = original size) and their placement: "anchored" (on the left, movable, position remembered) or "mouse" (near the mouse).
    public var panelScale: Double = 0.8
    public var panelPlacement: String = "anchored"
    /// The Floating Panel follows the Lightroom tool (Masking, Crop).
    public var autoToolPanels: Bool
    /// After a rating, a flag or a reject, moves straight on to the next photo.
    public var autoAdvance: Bool
    /// HSL mixer layout in the panel: "kind" (by setting) or "color" (by color).
    public var hslLayout: String
    /// Sleep: the device does nothing (keys, wheel, LEDs) when the frontmost app has no profile.
    public var sleepWhenIdle: Bool
    /// Mini-HUD of the active layer: "auto" (on layer change and while the thumb is held), "always" or "off".
    public var hudMode: String
    /// Interface language: "en" or "fr".
    public var language: String = "en"
    /// Macros: name → steps ("key:⌘C", "wait:200", "text:…", "lr:…"…).
    public var macros: [String: [String]]
    public var profiles: [Profile]
    /// Custom panels; absent = default panels.
    public var panels: [PanelDef]?

    public var effectivePanels: [PanelDef] { panels ?? Catalog.develop.map(PanelDef.init) }
    public var groups: [ParamGroup] { panels?.map(\.group) ?? Catalog.develop }

    public init(doubleDelay: TimeInterval = 0.3, longDelay: TimeInterval = 0.45, hideDelay: TimeInterval = 2,
                pauseWhenResolveRuns: Bool = true, presetPreview: Bool = false, autoToolPanels: Bool = true, autoAdvance: Bool = false, hslLayout: String = "kind", sleepWhenIdle: Bool = false, hudMode: String = "auto", macros: [String: [String]] = [:], profiles: [Profile], panels: [PanelDef]? = nil) {
        self.panels = panels
        self.doubleDelay = doubleDelay; self.longDelay = longDelay; self.hideDelay = hideDelay
        self.pauseWhenResolveRuns = pauseWhenResolveRuns; self.presetPreview = presetPreview; self.autoToolPanels = autoToolPanels; self.autoAdvance = autoAdvance; self.hslLayout = hslLayout; self.sleepWhenIdle = sleepWhenIdle; self.hudMode = hudMode; self.macros = macros; self.profiles = profiles
    }

    enum CodingKeys: String, CodingKey {
        case doubleDelay, longDelay, hideDelay, pauseWhenResolveRuns, presetPreview, favoritePresets, panelScale, panelPlacement, autoToolPanels, autoAdvance, hslLayout, sleepWhenIdle, hudMode, language, macros, profiles, panels
    }

    /// Older configurations have no "macros": tolerated.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        doubleDelay = try c.decode(TimeInterval.self, forKey: .doubleDelay)
        longDelay = try c.decode(TimeInterval.self, forKey: .longDelay)
        hideDelay = try c.decode(TimeInterval.self, forKey: .hideDelay)
        pauseWhenResolveRuns = try c.decode(Bool.self, forKey: .pauseWhenResolveRuns)
        presetPreview = try c.decodeIfPresent(Bool.self, forKey: .presetPreview) ?? false
        favoritePresets = try c.decodeIfPresent([String].self, forKey: .favoritePresets) ?? []
        panelScale = try c.decodeIfPresent(Double.self, forKey: .panelScale) ?? 0.8
        panelPlacement = try c.decodeIfPresent(String.self, forKey: .panelPlacement) ?? "anchored"
        autoToolPanels = try c.decodeIfPresent(Bool.self, forKey: .autoToolPanels) ?? true
        autoAdvance = try c.decodeIfPresent(Bool.self, forKey: .autoAdvance) ?? false
        hslLayout = try c.decodeIfPresent(String.self, forKey: .hslLayout) ?? "kind"
        sleepWhenIdle = try c.decodeIfPresent(Bool.self, forKey: .sleepWhenIdle) ?? false
        hudMode = try c.decodeIfPresent(String.self, forKey: .hudMode) ?? "auto"
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "en"
        macros = try c.decodeIfPresent([String: [String]].self, forKey: .macros) ?? [:]
        profiles = try c.decode([Profile].self, forKey: .profiles)
        panels = try c.decodeIfPresent([PanelDef].self, forKey: .panels)
    }

    /// Unknown key names or unreadable actions, to warn the user.
    public func problems() -> [String] {
        let names = Set(Key.allCases.map(\.label))
        var out: [String] = []
        for (name, steps) in macros {
            for s in steps {
                guard let spec = ActionSpec(s) else { out.append("Macro \(name): unreadable step \"\(s)\""); continue }
                if case .macro(let m) = spec.action, !macros.keys.contains(m) { out.append("Macro \(name): unknown macro \"\(m)\"") }
            }
        }
        for p in profiles {
            for k in p.keys.keys where !names.contains(k) { out.append("\(p.name): unknown key \"\(k)\"") }
            for c in p.combos {
                for k in [c.held, c.key] where !names.contains(k) { out.append("\(p.name): unknown key \"\(k)\"") }
            }
            for (id, items) in p.menus {
                for i in items where i != "-" && ActionSpec(i) == nil { out.append("\(p.name), menu \(id): \"\(i)\"") }
            }
        }
        return out
    }

    /// After an update: adds the keys, menus and macros of the default settings
    /// that are missing, without touching what the user has set.
    public func addingMissingDefaults(from defaults: Config = .defaults) -> (config: Config, added: Int) {
        var out = self
        var added = 0
        for d in defaults.profiles {
            guard let i = out.profiles.firstIndex(where: { $0.name == d.name }) else { continue }
            for (k, b) in d.keys where out.profiles[i].keys[k] == nil { out.profiles[i].keys[k] = b; added += 1 }
            for (k, m) in d.menus where out.profiles[i].menus[k] == nil { out.profiles[i].menus[k] = m; added += 1 }
            for c in d.combos where !out.profiles[i].combos.contains(where: { $0.held == c.held && $0.key == c.key }) {
                out.profiles[i].combos.append(c); added += 1
            }
        }
        for (k, m) in defaults.macros where out.macros[k] == nil { out.macros[k] = m; added += 1 }
        return (out, added)
    }

    public static func load(from url: URL) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(self).write(to: url, options: .atomic)
    }
}

// MARK: Default configuration (from the "Key Map" mockup)

private func b(_ press: String? = nil, double: String? = nil, long: String? = nil) -> KeyBinding {
    KeyBinding(press: press.flatMap(ActionSpec.init), double: double.flatMap(ActionSpec.init), long: long.flatMap(ActionSpec.init))
}

public extension Config {
    static let lightroomBundleID = "com.adobe.LightroomClassicCC7"

    static let defaults = Config(macros: [
        // The Crop tool must be active for these keys to have their crop meaning.
        "crop-swap": ["lr:tool crop", "wait:80", "key:X"],
        "crop-lock": ["lr:tool crop", "wait:80", "key:A"],
        "crop-grid": ["lr:tool crop", "wait:80", "key:O"],
    ], profiles: [
        Profile(
            name: "Lightroom Classic",
            apps: [lightroomBundleID],
            panel: true,
            wheel: .adjust,
            keys: [
                "ESC": b("escape"),
                "FULL VIEW": b("keymap"),
                "SYNC BIN": b("none"),
                "SMART INSRT": b("key:F | Full screen"),
                "APPND": b("lr:tool crop"),
                "RIPL O/WR": b("lr:tool masking"),
                "CLOSE UP": b("lr:autotone", long: "lr:reset-all"),
                "PLACE ON TOP": b("lr:toggle-module"),
                "SRC O/WR": b("key:Y | Before / after"),
                "TRIM IN": b("group:Light"),
                "TRIM OUT": b("group:Color"),
                "ROLL": b("fine"),
                "SLIP SRC": b("group:Presence"),
                "SLIP DEST": b("group:Detail"),
                "IN": b("key:⌘Z | Undo"),
                "OUT": b("key:⇧⌘Z | Redo"),
                "CUT": b("reset"),
                "CAM 1": b("lr:rating 1", double: "lr:rating 0"),
                "CAM 2": b("lr:rating 2"),
                "CAM 3": b("lr:rating 3"),
                "CAM 4": b("lr:rating 4"),
                "CAM 5": b("lr:rating 5"),
                "CAM 6": b("lr:pick", double: "lr:unflag"),
                "CAM 7": b("lr:reject"),
                "CAM 8": b("key:⇧⌘C | Copy settings"),
                "CAM 9": b("menu:lightroom"),
                "DIS": b("presets"),
                "SMTH CUT": b("preset:apply"),
                "STOP/PLAY": b("panel"),
                "SOURCE": b("lr:previous"),
                "TIMELINE": b("lr:next"),
                "SHTL": b("wheel:adjust"),
                "JOG": b("wheel:navigate"),
                "SCRL": b("wheel:scroll"),
                "TRANS DUR": b("group:Calibrage"),
                "LIVE O/WR": b("wheelhold:navigate"),
                "SNAP": b("group:Grading"),
                "SPLIT": b("group:Curve"),
                "TRANS": b("group:Recadrage"),
                "VIDEO ONLY": b("lr:rotate left | Rotate left"),
                "AUDIO ONLY": b("group:Luminance"),
                "RIPL DEL": b("group:Teinte"),
                "AUDIO LEVEL": b("group:Saturation"),
            ],
            combos: [
                Combo(held: "SYNC BIN", key: "CAM 8", action: ActionSpec("key:⇧⌘V | Paste settings")!),
                Combo(held: "SYNC BIN", key: "CAM 1", action: ActionSpec("lr:label red")!),
                Combo(held: "SYNC BIN", key: "CAM 2", action: ActionSpec("lr:label yellow")!),
                Combo(held: "SYNC BIN", key: "CAM 3", action: ActionSpec("lr:label green")!),
                Combo(held: "SYNC BIN", key: "CAM 4", action: ActionSpec("lr:label blue")!),
                Combo(held: "SYNC BIN", key: "CAM 5", action: ActionSpec("lr:label purple")!),
                Combo(held: "SYNC BIN", key: "CAM 6", action: ActionSpec("lr:label none")!),
                Combo(held: "SNAP", key: "CAM 1", action: ActionSpec("grade | Grading wheels")!),
                Combo(held: "SNAP", key: "CAM 2", action: ActionSpec("curve | Tone curve")!),
                Combo(held: "TRANS", key: "CAM 1", action: ActionSpec("lr:rotate left | Rotate left")!),
                Combo(held: "TRANS", key: "CAM 2", action: ActionSpec("lr:rotate right | Rotate right")!),
                Combo(held: "TRANS", key: "CAM 3", action: ActionSpec("macro:crop-swap | Swap ratio")!),
                Combo(held: "TRANS", key: "CAM 4", action: ActionSpec("macro:crop-lock | Lock ratio")!),
                Combo(held: "TRANS", key: "CAM 5", action: ActionSpec("macro:crop-grid | Crop grid")!),
                Combo(held: "TRANS", key: "CAM 6", action: ActionSpec("key:⌥⌘R | Reset crop")!),
                Combo(held: "TRANS", key: "CAM 7", action: ActionSpec("menu:crop | Formats")!),
            ],
            menus: [
                "crop": [
                    "lr:crop-ratio original | Original ratio",
                    "-",
                    "lr:crop-ratio 1:1 | 1 × 1",
                    "lr:crop-ratio 4:5 | 4 × 5",
                    "lr:crop-ratio 5:7 | 5 × 7",
                    "lr:crop-ratio 2:3 | 2 × 3",
                    "lr:crop-ratio 3:4 | 3 × 4",
                    "lr:crop-ratio 16:9 | 16 × 9",
                    "lr:crop-ratio 16:10 | 16 × 10",
                    "lr:crop-ratio 1.91:1 | 1.91 × 1",
                ],
                "lightroom": [
                    "key:⌥⇧⌘E | Export (previous settings)",
                    "key:⇧⌘C | Copy settings",
                    "key:⇧⌘V | Paste settings",
                    "key:⇧⌘S | Sync settings",
                    "-",
                    "key:⌘' | Create virtual copy",
                    "key:⌘E | Open in Photoshop",
                    "-",
                    "lr:reset-all",
                    "profile:next",
                ],
            ]
        ),
        Profile(
            name: "Global",
            wheel: .scroll,
            keys: [
                "ESC": b("key:esc | Esc"),
                "FULL VIEW": b("keymap"),
                "IN": b("key:⌘Z | Undo"),
                "OUT": b("key:⇧⌘Z | Redo"),
                "SOURCE": b("key:← | Previous"),
                "TIMELINE": b("key:→ | Next"),
                "SHTL": b("wheel:adjust"),
                "JOG": b("wheel:navigate"),
                "SCRL": b("wheel:scroll"),
                "CAM 9": b("menu:global"),
                "TRANS DUR": b("profile:next"),
            ],
            menus: [
                "global": [
                    "key:⌘C | Copy",
                    "key:⌘V | Paste",
                    "-",
                    "key:⌘Z | Undo",
                    "key:⇧⌘Z | Redo",
                ],
            ]
        ),
    ])
}
