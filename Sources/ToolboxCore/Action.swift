import Foundation

/// Wheel role (SHTL / JOG / SCRL LED).
public enum WheelRole: String, Codable, Sendable, CaseIterable {
    case adjust, navigate, scroll

    public var label: String {
        switch self {
        case .adjust: "Wheel: adjust"
        case .navigate: "Wheel: navigate"
        case .scroll: "Wheel: scroll"
        }
    }
}

/// Keyboard shortcut described by its characters: "⇧⌘C", "⌘Z", "←", "F", "esc".
/// The key is found in the active keyboard layout (AZERTY included).
public struct Shortcut: Equatable, Sendable {
    public var command = false, shift = false, option = false, control = false
    /// A character ("c", "\\") or a named key ("←", "esc", "space", "f1"…).
    public var key: String

    public init?(_ text: String) {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        while let c = rest.first, "⌘⇧⌥⌃".contains(c) {
            switch c {
            case "⌘": command = true
            case "⇧": shift = true
            case "⌥": option = true
            default: control = true
            }
            rest = rest.dropFirst()
        }
        guard !rest.isEmpty else { return nil }
        key = rest.count == 1 ? rest.lowercased() : rest.lowercased()
    }

    public var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
            + (key.count == 1 ? key.uppercased() : key)
    }
}

/// What a key does. Written as text in the configuration:
///
///     lr:rating 3          Lightroom plugin command (see Init.lua, "do")
///     key:⇧⌘C              keyboard shortcut
///     reset / origin       reset the slider / go back to the previous value
///     escape               close a menu, cancel a choice, otherwise "origin"
///     group:Light          (hold) pick a slider of the group
///     fine                 (hold) fine adjustment
///     keymap               (hold) Key Map
///     wheel:navigate       wheel role (press)
///     wheelhold:navigate   (hold) wheel role for the duration of the press
///     menu:lightroom       Menu rapide
///     macro:name           sequence of actions defined in the configuration's "macros"
///     wait:200             (in a macro) pause in milliseconds
///     text:Hello           (in a macro) typing text
///     open:https://…       open an app, a file or a URL
///     profile:next         next profile for this app
///     presets              browse the Lightroom presets (the wheel chooses, nothing is applied)
///     param:<id>           adjusts this slider directly (e.g. param:Exposure2012)
///     lrmenu:A>B>C         clicks this command in Lightroom's menus (accessibility required)
///     applypreset:<name>   applies a preset ("Folder · Name") to the selected photos
///     presets:fav          browse only the favorite presets (DIS adds or removes them while browsing)
///     fullpanel            Full Develop Panel: all sliders in Lightroom's order, hover to adjust
///     compose              Composition mode: angle, move, zoom of the frame; CAM 1 to 7 choose the row
///     preset:apply         while browsing: apply the highlighted preset
///     curve                Tone curve: points with the wheel (see CurveEditor)
///     grade                Grading wheels: hue, saturation, luminance per wheel
///     panel                pin / release the Floating Panel
///     none                 nothing (key reserved for combinations)
///
/// A label may follow after "|": `key:⌘Z | Undo`.
public enum Action: Equatable, Sendable {
    case lightroom(String)
    case shortcut(Shortcut)
    case reset, origin, escape
    case group(String)
    case fine, keyMap, panel, nextProfile, presets, presetApply, curve, grade, autoAdvance, value, hslLayout, presetsFavorites, compose, fullPanel, none
    case wheel(WheelRole)
    case wheelWhileHeld(WheelRole)
    case menu(String)
    case macro(String)
    case wait(Int)          // milliseconds, in a macro
    case text(String)       // saisie de texte
    case open(String)       // app, file or URL
    case param(String)      // a specific slider, adjusted directly with the wheel
    case lrMenu(String)     // a command of Lightroom's menus: "Photo>Rotate>Rotate Left"
    case applyPreset(String) // a preset by its name ("Folder · Name"), on the selected photos

    public init?(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        func arg(_ prefix: String) -> String? {
            t.hasPrefix(prefix) ? String(t.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces) : nil
        }
        if let a = arg("lr:"), !a.isEmpty { self = .lightroom(a) }
        else if let a = arg("key:"), let s = Shortcut(a) { self = .shortcut(s) }
        else if let a = arg("group:"), !a.isEmpty { self = .group(ToolboxController.legacyGroupNames[a] ?? a) }
        else if let a = arg("wheel:"), let r = WheelRole(rawValue: a) { self = .wheel(r) }
        else if let a = arg("wheelhold:"), let r = WheelRole(rawValue: a) { self = .wheelWhileHeld(r) }
        else if let a = arg("menu:"), !a.isEmpty { self = .menu(a) }
        else if let a = arg("macro:"), !a.isEmpty { self = .macro(a) }
        else if let a = arg("wait:"), let ms = Int(a), ms >= 0 { self = .wait(ms) }
        else if t.hasPrefix("text:") { self = .text(String(t.dropFirst(5))) }
        else if let a = arg("open:"), !a.isEmpty { self = .open(a) }
        else if let a = arg("param:"), !a.isEmpty { self = .param(a) }
        else if let a = arg("lrmenu:"), !a.isEmpty { self = .lrMenu(a) }
        else if let a = arg("applypreset:"), !a.isEmpty { self = .applyPreset(a) }
        else {
            switch t {
            case "reset": self = .reset
            case "origin": self = .origin
            case "escape": self = .escape
            case "fine": self = .fine
            case "keymap": self = .keyMap
            case "panel": self = .panel
            case "profile:next": self = .nextProfile
            case "presets": self = .presets
            case "preset:apply": self = .presetApply
            case "presets:fav": self = .presetsFavorites
            case "compose": self = .compose
            case "fullpanel": self = .fullPanel
            case "curve": self = .curve
            case "grade": self = .grade
            case "advance": self = .autoAdvance
            case "value": self = .value
            case "hsl-layout": self = .hslLayout
            case "none", "": self = .none
            default: return nil
            }
        }
    }

    /// Actions that act as long as the key is held.
    public var isHold: Bool {
        switch self {
        case .group, .fine, .keyMap, .wheelWhileHeld: true
        default: false
        }
    }

    /// Default label, in English.
    public var label: String {
        switch self {
        case .lightroom(let c): Self.lightroomLabel(c)
        case .shortcut(let s): s.display
        case .reset: "Reset slider"
        case .origin: "Value before adjustment"
        case .escape: "Cancel / close"
        case .group(let g): "\(g) · hold"
        case .fine: "Fine (hold)"
        case .keyMap: "Key Map (hold)"
        case .panel: "Panel: pin"
        case .nextProfile: "Next profile"
        case .presets: "Presets"
        case .presetApply: "Apply preset"
        case .presetsFavorites: "Favorite presets"
        case .compose: "Composition mode"
        case .fullPanel: "Full Develop Panel"
        case .curve: "Tone curve"
        case .grade: "Grading wheels"
        case .autoAdvance: "Auto-advance after rating"
        case .value: "Type a value"
        case .hslLayout: "HSL layout"
        case .none: ""
        case .wheel(let r): r.label
        case .wheelWhileHeld(let r): r.label + " (hold)"
        case .menu: "Quick Menu"
        case .macro(let m): "Macro \(m)"
        case .wait(let ms): "Wait \(ms) ms"
        case .text(let t): "Text \"\(t)\""
        case .open(let o): "Open \(o)"
        case .param(let id): "Slider: \(Catalog.param(id)?.name ?? id)"
        case .lrMenu(let path): path.split(separator: ">").last.map(String.init) ?? path
        case .applyPreset(let n): "Preset: \(n.components(separatedBy: " · ").last ?? n)"
        }
    }

    static func lightroomLabel(_ c: String) -> String {
        let p = c.split(separator: " ").map(String.init)
        let a = p.count > 1 ? p[1] : ""
        switch p.first ?? "" {
        case "rating": return a == "0" ? "No stars" : (a == "1" ? "1 star" : "\(a) stars")
        case "pick": return "Pick"
        case "reject": return "Reject"
        case "unflag": return "Unflag"
        case "label":
            let names = ["red": "red", "yellow": "yellow", "green": "green", "blue": "blue", "purple": "purple", "none": "none"]
            return "Label \(names[a] ?? a)"
        case "next": return "Next photo"
        case "previous": return "Previous photo"
        case "toggle-module": return "Library / Develop"
        case "module": return a == "develop" ? "Develop" : (a == "library" ? "Library" : a)
        case "autotone": return "Auto settings"
        case "tool":
            return ["crop": "Crop", "masking": "Masking", "loupe": "Loupe", "dust": "Spot removal", "redeye": "Red eye"][a] ?? a
        case "reset-all": return "Reset all"
        case "rotate": return a == "left" ? "Rotate left" : "Rotate right"
        case "crop-ratio": return a == "original" ? "Original ratio" : "Crop to \(a.replacingOccurrences(of: ":", with: " × "))"
        default: return c
        }
    }
}

/// Action and label as written in the configuration.
public struct ActionSpec: Equatable, Sendable, Codable {
    public let action: Action
    public let label: String

    public init?(_ text: String) {
        let parts = text.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let a = Action(parts.first ?? "") else { return nil }
        action = a
        label = parts.count > 1 && !parts[1].isEmpty ? parts[1] : a.label
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let spec = ActionSpec(s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown action: \(s)"))
        }
        self = spec
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(text)
    }

    /// Text form (to rewrite the configuration).
    public var text: String {
        let base: String = switch action {
        case .lightroom(let c): "lr:\(c)"
        case .shortcut(let s): "key:\(s.display)"
        case .reset: "reset"
        case .origin: "origin"
        case .escape: "escape"
        case .group(let g): "group:\(g)"
        case .fine: "fine"
        case .keyMap: "keymap"
        case .panel: "panel"
        case .nextProfile: "profile:next"
        case .presets: "presets"
        case .presetApply: "preset:apply"
        case .presetsFavorites: "presets:fav"
        case .compose: "compose"
        case .fullPanel: "fullpanel"
        case .curve: "curve"
        case .grade: "grade"
        case .autoAdvance: "advance"
        case .value: "value"
        case .hslLayout: "hsl-layout"
        case .none: "none"
        case .wheel(let r): "wheel:\(r.rawValue)"
        case .wheelWhileHeld(let r): "wheelhold:\(r.rawValue)"
        case .menu(let m): "menu:\(m)"
        case .macro(let m): "macro:\(m)"
        case .wait(let ms): "wait:\(ms)"
        case .text(let t): "text:\(t)"
        case .open(let o): "open:\(o)"
        case .param(let id): "param:\(id)"
        case .lrMenu(let p): "lrmenu:\(p)"
        case .applyPreset(let n): "applypreset:\(n)"
        }
        return label == action.label ? base : "\(base) | \(label)"
    }
}
