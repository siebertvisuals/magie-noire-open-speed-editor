import Foundation
import Observation
import LightroomKit
import SpeedEditorKit

/// The app's brain: active profile, press types, combinations, wheel roles,
/// Quick Menu, Key Map. The Floating Panel is delegated
/// to `ToolboxController`. No display or hardware here (testable).
@Observable
public final class Engine {
    public struct MenuItem: Equatable, Sendable {
        public let spec: ActionSpec?   // nil = separator
        public var isSeparator: Bool { spec == nil }
    }

    /// Lightroom preset browser: the wheel changes the live preview.
    public struct PresetBrowser: Equatable, Sendable {
        public var names: [String]
        /// 0 = current settings (no preset), n = n-th preset.
        public var highlight: Int
        public var loading: Bool
        public let opener: Key?
        /// Key that applies the highlighted preset (depending on the profile).
        public let applyKey: Key?
        /// Live preview: the wheel applies each preset (undoable).
        public let preview: Bool
        /// Favorites ("folder · name"), and only those in the list if `onlyFavorites`.
        public var favorites: Set<String> = []
        public var onlyFavorites = false
        /// Numbers (in Lightroom's list) of the presets shown.
        public var shown: [Int] { onlyFavorites ? names.indices.filter { favorites.contains(names[$0]) } : Array(names.indices) }
        public var count: Int { shown.count }
        public var rows: [String] { ["Current settings"] + shown.map { names[$0] } }
        /// Number to send to the plugin for a row: 0 = original settings, n = n-th of Lightroom's list.
        public func listIndex(_ row: Int) -> Int { row <= 0 || row > shown.count ? 0 : shown[row - 1] + 1 }
        /// Name of the highlighted preset (nil for "Current settings").
        public var highlightedName: String? { highlight > 0 && highlight <= shown.count ? names[shown[highlight - 1]] : nil }
    }

    /// Composition mode: the wheel adjusts the frame (angle, move, zoom); the CAM keys
    /// choose the row, and three rows are actions (original frame, previous photo, next).
    public struct Compose: Equatable, Sendable {
        public static let rows = ["Angle", "Vertical move", "Horizontal move", "Zoom and crop",
                                  "Reset frame", "Previous photo", "Next photo"]
        public static let ids = ["CropAngle", "CropLeft", "CropRight", "CropTop", "CropBottom"]
        public var selected = 0
        public let opener: Key?
        /// Original frame, for ESC.
        public var originals: [String: Double] = [:]
    }

    /// Tone curve being edited: the wheel moves the chosen point.
    public struct CurveEditor: Equatable, Sendable {
        public static let channels = ["rgb", "red", "green", "blue"]
        public var channel = "rgb"
        public var points: [CurvePoint] = CurveMath.linear
        public var selected = 0
        public var loading = true
        public let opener: Key?
        /// Curves read at opening, to go back (ESC).
        public var originals: [String: [CurvePoint]] = [:]
        /// Channels modified since opening.
        public var edited: Set<String> = []

        public var channelLabel: String {
            switch channel {
            case "red": "Red"
            case "green": "Green"
            case "blue": "Blue"
            default: "RGB"
            }
        }
    }

    /// Grading wheels: one wheel chosen, the wheel adjusts its hue, saturation or luminance.
    public struct GradeEditor: Equatable, Sendable {
        public struct Wheel: Equatable, Sendable {
            public let name: String
            public let hue: String
            public let sat: String
            public let lum: String
        }
        public static let wheels = [
            Wheel(name: "Shadows", hue: "SplitToningShadowHue", sat: "SplitToningShadowSaturation", lum: "ColorGradeShadowLum"),
            Wheel(name: "Midtones", hue: "ColorGradeMidtoneHue", sat: "ColorGradeMidtoneSat", lum: "ColorGradeMidtoneLum"),
            Wheel(name: "Highlights", hue: "SplitToningHighlightHue", sat: "SplitToningHighlightSaturation", lum: "ColorGradeHighlightLum"),
            Wheel(name: "Global", hue: "ColorGradeGlobalHue", sat: "ColorGradeGlobalSat", lum: "ColorGradeGlobalLum"),
        ]
        /// Hue (0…360°) and saturation (0…100) of a point on the wheel: `dx`, `dy` from the center, `radius` in points.
        /// Hue starts at the right and turns clockwise (y pointing down).
        public static func hueSat(dx: Double, dy: Double, radius: Double) -> (hue: Double, sat: Double) {
            var deg = atan2(dy, dx) * 180 / .pi
            if deg < 0 { deg += 360 }
            let sat = min(100, (dx * dx + dy * dy).squareRoot() / max(radius, 1) * 100)
            return (deg.rounded(), sat.rounded())
        }
        public var selected = 1
        public let opener: Key?
        /// Values at opening, to cancel (ESC).
        public var originals: [String: Double] = [:]
    }

    public struct QuickMenu: Equatable, Sendable {
        public let id: String
        public let opener: Key
        public let items: [MenuItem]
        public var highlight: Int
    }

    public let panel: ToolboxController
    public private(set) var config: Config
    public private(set) var frontApp: String?
    public private(set) var profileIndex: Int
    public private(set) var baseWheel: WheelRole
    public private(set) var menu: QuickMenu?
    public private(set) var presets: PresetBrowser?
    public private(set) var curve: CurveEditor?
    public private(set) var grade: GradeEditor?
    public private(set) var compose: Compose?
    /// Full Develop Panel shown: all sliders, hover with the mouse and adjust with the wheel.
    public private(set) var fullPanel = false
    /// Tone curve of the full panel: edited with the mouse (click, drag, double-click)
    /// and with the wheel when the mouse hovers a point.
    public private(set) var fullCurve = CurveEditor(opener: nil)
    public private(set) var fullCurveHover: Int?
    @ObservationIgnored private var fullCurveDirty = false
    @ObservationIgnored private var fullCurveLastSend: TimeInterval = 0
    @ObservationIgnored private var gradePending: [String: Double] = [:]
    @ObservationIgnored private var curveDirty = false
    @ObservationIgnored private var curveLastSend: TimeInterval = 0
    @ObservationIgnored private var curveAccumulator = 0
    public var curveSendInterval: TimeInterval = 0.08
    public private(set) var keyMapVisible = false
    private var repress: (key: Key, at: TimeInterval, prev: Int)?
    public private(set) var panelPinned = false
    /// Suspended (settings window open): the device triggers nothing and
    /// each key pressed is reported to `onSuspendedKey`.
    public var suspended = false {
        didSet { if suspended && !oldValue { releaseAll(); cancelMacro() } }
    }
    /// Open apps (nil until the app has listed them) and apps that keep the device awake
    /// without having a profile (DaVinci Resolve).
    public private(set) var runningApps: Set<String>?
    public var keepAwakeApps: Set<String> = []
    /// Asleep: the option is on and no open app has a profile of its own.
    /// It does not matter which one is in front. Global profiles (no app) do not count:
    /// they apply everywhere, sleep exists precisely to silence them.
    public var asleep: Bool {
        guard config.sleepWhenIdle, let running = runningApps else { return false }
        let known = Set(config.profiles.flatMap(\.apps)).union(keepAwakeApps)
        return running.isDisjoint(with: known)
    }
    public func setRunningApps(_ apps: Set<String>) {
        let was = asleep
        runningApps = apps
        if asleep && !was { releaseAll(); cancelMacro(); onOverlayChange() }
    }
    @ObservationIgnored public var onSuspendedKey: (Key) -> Void = { _ in }

    // Outputs, wired by the app.
    @ObservationIgnored public var send: (PluginCommand) -> Void = { _ in } {
        didSet { panel.send = send }
    }
    @ObservationIgnored public var postShortcut: (Shortcut) -> Void = { _ in }
    @ObservationIgnored public var postScroll: (Int) -> Void = { _ in }
    @ObservationIgnored public var typeText: (String) -> Void = { _ in }
    @ObservationIgnored public var openTarget: (String) -> Void = { _ in }
    /// Runs `f` after `delay` seconds (tests plug in their own clock).
    @ObservationIgnored public var schedule: (TimeInterval, @escaping () -> Void) -> Void = { d, f in
        DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: f)
    }
    /// Brief on-screen message (profile change, action run).
    @ObservationIgnored public var toast: (String) -> Void = { _ in }
    /// The Floating Panel must show (gesture in a profile that uses it).
    @ObservationIgnored public var onPanelActivity: () -> Void = {}
    /// Is the small panel on screen? (pressing a group key again then moves to the next slider)
    @ObservationIgnored public var isPanelShown: () -> Bool = { false }
    /// An overlay changed (menu, map, pinning, wheel role).
    @ObservationIgnored public var onOverlayChange: () -> Void = {}

    @ObservationIgnored private var detector: PressDetector
    /// Keys held with a "hold" action, and their action.
    @ObservationIgnored private var holding: [Key: Action] = [:]
    /// Keys whose release must do nothing (combination already played).
    @ObservationIgnored private var consumed: Set<Key> = []
    /// Keys down, in order.
    @ObservationIgnored private var down: [Key] = []
    @ObservationIgnored private var menuAccumulator = 0
    @ObservationIgnored private var navAccumulator = 0

    /// Numeric entry open for the active slider.
    public struct ValueEntry: Equatable, Sendable {
        public var name: String
        public var id: String
        public var current: Double?
        public var min: Double
        public var max: Double
        public var decimals: Int
    }
    public private(set) var valueEntry: ValueEntry?
    /// Held key that acts as Shift (it has combinations): the mini-HUD and LEDs follow it.
    public private(set) var shiftKey: Key?

    public var stepsPerMenuRow = 4
    public var stepsPerPhoto = 8
    public var stepsPerPresetRow = 2
    @ObservationIgnored private var presetAccumulator = 0

    public init(config: Config = .defaults, panel: ToolboxController = ToolboxController()) {
        self.config = config
        self.panel = panel
        self.detector = PressDetector(doubleDelay: config.doubleDelay, longDelay: config.longDelay)
        panel.hslByColor = config.hslLayout == "color"
        if config.panels != nil { panel.setGroups(config.groups) }
        let first = config.profiles.firstIndex { $0.apps.isEmpty } ?? 0
        self.profileIndex = first
        self.baseWheel = config.profiles.indices.contains(first) ? config.profiles[first].wheel : .scroll
        panel.onToolChange = { [weak self] t in self?.toolChanged(t) }
        panel.onModuleChange = { [weak self] _ in
            guard let self else { return }
            self.selectProfile(for: self.frontApp, announce: true, force: false)
        }
        panel.onActivity = { [weak self] in
            guard let self, self.profile.panel else { return }
            self.onPanelActivity()
        }
    }

    public var profile: Profile { config.profiles[profileIndex] }

    /// Effective role: a held "wheel:…" key overrides the base role.
    public var wheelRole: WheelRole {
        for k in down.reversed() { if case .wheelWhileHeld(let r) = holding[k] { return r } }
        return baseWheel
    }

    // MARK: Configuration and profiles

    public func apply(_ newConfig: Config) {
        config = newConfig
        Loc.language = Language(rawValue: newConfig.language) ?? .en
        panel.hslByColor = newConfig.hslLayout == "color"
        panel.setGroups(contextGroups())
        detector = PressDetector(doubleDelay: newConfig.doubleDelay, longDelay: newConfig.longDelay)
        releaseAll()
        selectProfile(for: frontApp, announce: false, force: true)
    }

    /// Candidate profiles for an app: its own, otherwise the global ones.
    public func candidates(for app: String?) -> [Int] {
        let own = config.profiles.indices.filter { i in app.map { config.profiles[i].apps.contains($0) } ?? false }
        guard !own.isEmpty else { return config.profiles.indices.filter { config.profiles[$0].apps.isEmpty } }
        // Automatic layers: the current module's profiles, otherwise those that apply to all.
        let forModule = own.filter { config.profiles[$0].modules.contains(panel.module) }
        if !forModule.isEmpty { return forModule }
        let anyModule = own.filter { config.profiles[$0].modules.isEmpty }
        return anyModule.isEmpty ? own : anyModule
    }

    public func frontAppChanged(_ bundleID: String?) {
        frontApp = bundleID
        if asleep { releaseAll(); cancelMacro(); onOverlayChange() }
        selectProfile(for: bundleID, announce: !asleep, force: false)
    }

    private func selectProfile(for app: String?, announce: Bool, force: Bool) {
        let c = candidates(for: app)
        guard let first = c.first else { return }
        if !force && c.contains(profileIndex) { return }
        setProfile(first, announce: announce)
    }

    private func setProfile(_ i: Int, announce: Bool) {
        guard config.profiles.indices.contains(i) else { return }
        let changed = i != profileIndex
        releaseAll()
        cancelMacro()
        profileIndex = i
        baseWheel = config.profiles[i].wheel
        if changed && announce { toast("Profile: \(config.profiles[i].name)") }
        onOverlayChange()
    }

    private func releaseAll() {
        for (k, a) in holding { endHold(a, key: k) }
        holding = [:]; consumed = []; down = []
        detector.reset()
        menu = nil
        valueEntry = nil
        if presets != nil { closePresets(keep: false) }
        if curve != nil { closeCurve(keep: true) }
        if grade != nil { closeGrade(keep: true) }
        if compose != nil { closeCompose(keep: true) }
        fullPanel = false
        keyMapVisible = false
    }

    // MARK: Device

    public func keyDown(_ key: Key, at t: TimeInterval) {
        if suspended { onSuspendedKey(key); return }
        if asleep { return }
        // Key Map shown: nothing acts in the software. The Shift keys (the thumb)
        // only change what the map shows.
        if keyMapVisible, profile.binding(key)?.press?.action != .keyMap {
            if !down.contains(key) { down.append(key) }
            consumed.insert(key)
            updateShift()
            return
        }
        defer { if !down.contains(key) { down.append(key) }; updateShift() }

        if curve != nil, curveKey(key) { consumed.insert(key); return }
        if grade != nil, gradeKey(key) { consumed.insert(key); return }
        if compose != nil, composeKey(key) { consumed.insert(key); return }

        if let p = presets {
            if profile.binding(key)?.press?.action == .presetApply {
                closePresets(keep: true)
                consumed.insert(key)
                return
            }
            if key == .dissolve, key != p.opener {   // DIS: adds or removes the highlighted preset from the favorites
                toggleFavorite()
                consumed.insert(key)
                return
            }
            if key == p.opener, !p.loading {
                // Pressing the opener key again: next row (long press: confirms).
                var q = p
                q.highlight = p.highlight >= p.count ? 0 : p.highlight + 1
                presets = q
                if q.preview { requestPreview(q.listIndex(q.highlight)) }
                repress = (key, t, p.highlight)
                consumed.insert(key)
                onOverlayChange()
                return
            }
            closePresets(keep: false)
            if key == p.opener { consumed.insert(key); return }
            if profile.binding(key)?.press?.action == .escape { consumed.insert(key); return }
        }

        if let m = menu {
            if key == m.opener {
                // Pressing the opener key again: next row (long press: confirms).
                var q = m
                q.highlight = nextWrapping(in: m.items, from: m.highlight)
                menu = q
                repress = (key, t, m.highlight)
                consumed.insert(key)
                onOverlayChange()
                return
            }
            menu = nil
            onOverlayChange()
            if profile.binding(key)?.press?.action == .escape { consumed.insert(key); return }
        }

        // Combination: a key already held + this one.
        for h in down.reversed() where h != key {
            if let spec = profile.combo(held: h, key: key) {
                detector.markUsed(h)
                consumed.insert(key)
                run(spec, key: key)
                return
            }
        }

        let binding = profile.binding(key)
        if let a = binding?.press?.action, a.isHold {
            holding[key] = a
            beginHold(a, key: key)
            return
        }
        guard let binding else { return }
        let needs = PressDetector.Needs(double: binding.double != nil, long: binding.long != nil)
        handle(detector.down(key, at: t, needs: needs))
    }

    public func keyUp(_ key: Key, at t: TimeInterval) {
        if suspended || asleep { return }
        down.removeAll { $0 == key }
        defer { updateShift() }
        if consumed.remove(key) != nil {
            if let r = repress, r.key == key {
                repress = nil
                if t - r.at >= config.longDelay { validateOpenOverlay(key: key, prev: r.prev) }
            }
            _ = detector.up(key, at: t)
            return
        }
        if let a = holding.removeValue(forKey: key) {
            endHold(a, key: key)
            return
        }
        handle(detector.up(key, at: t))
    }

    public func tick(at t: TimeInterval) {
        if suspended || asleep { return }
        if curveDirty, t - curveLastSend >= curveSendInterval { flushCurve(at: t) }
        if fullCurveDirty, t - fullCurveLastSend >= curveSendInterval { flushFullCurve(at: t) }
        flushGrade()
        handle(detector.tick(at: t))
    }

    /// Mouse hover on a row of the preset browser: it becomes highlighted
    /// (and is applied as a preview if live preview is on).
    public func hoverPreset(_ row: Int) {
        guard var p = presets, !p.loading, row >= 0, row <= p.count, row != p.highlight else { return }
        p.highlight = row
        presets = p
        if p.preview { requestPreview(p.listIndex(row)) }
        onOverlayChange()
    }

    public func wheel(_ steps: Int) {
        guard steps != 0, !suspended, !asleep, !keyMapVisible else { return }
        if curve != nil { curveWheel(steps); return }
        if fullPanel, fullCurveHover != nil { fullCurveWheel(steps); return }
        if grade != nil { gradeWheel(steps); return }
        if compose != nil { composeWheel(steps); return }
        if var p = presets {
            guard !p.loading else { return }
            presetAccumulator += steps
            let rows = presetAccumulator / stepsPerPresetRow
            presetAccumulator -= rows * stepsPerPresetRow
            let next = Swift.max(0, Swift.min(p.count, p.highlight + rows))
            if next != p.highlight {
                p.highlight = next
                presets = p
                if p.preview { requestPreview(p.listIndex(next)) }
                onOverlayChange()
            }
            return
        }
        if var m = menu {
            menuAccumulator += steps
            let rows = menuAccumulator / stepsPerMenuRow
            menuAccumulator -= rows * stepsPerMenuRow
            if rows != 0 {
                m.highlight = moveHighlight(in: m.items, from: m.highlight, by: rows)
                menu = m
                onOverlayChange()
            }
            return
        }
        // A held key with a single/double/long press was used as a modifier.
        for k in down where holding[k] == nil { detector.markUsed(k) }

        if panel.isChoosing { panel.wheel(steps); return }
        switch wheelRole {
        case .adjust:
            if profile.panel { panel.wheel(steps) } else { postScroll(steps) }
        case .navigate:
            navAccumulator += steps
            let photos = navAccumulator / stepsPerPhoto
            navAccumulator -= photos * stepsPerPhoto
            for _ in 0..<abs(photos) { navigate(forward: photos > 0) }
        case .scroll:
            postScroll(steps)
        }
    }

    // MARK: Actions

    private func handle(_ gestures: [PressDetector.Gesture]) {
        for g in gestures {
            switch g {
            case .tap(let k): if let s = profile.binding(k)?.press { run(s, key: k) }
            case .double(let k): if let s = profile.binding(k)?.double { run(s, key: k) }
            case .long(let k): if let s = profile.binding(k)?.long { run(s, key: k) }
            }
        }
    }

    private func beginHold(_ a: Action, key: Key) {
        switch a {
        case .group(let label):
            if profile.panel, let g = panel.groupIndex(named: label) { panel.beginChoosing(g, cycle: isPanelShown()) }
        case .fine:
            panel.setFine(true)
        case .keyMap:
            keyMapVisible = true
            onOverlayChange()
        case .wheelWhileHeld:
            onOverlayChange()
        default:
            break
        }
    }

    private func endHold(_ a: Action, key: Key) {
        switch a {
        case .group(let label):
            if let g = panel.groupIndex(named: label) { panel.endChoosing(g) }
        case .fine:
            panel.setFine(false)
        case .keyMap:
            keyMapVisible = false
            onOverlayChange()
        case .wheelWhileHeld:
            onOverlayChange()
        default:
            break
        }
    }

    public func run(_ spec: ActionSpec, key: Key? = nil) {
        switch spec.action {
        case .lightroom(let c):
            send(.action(c))
            if !profile.panel || !isSilentInPanel(c) { toast(spec.label) }
            if config.autoAdvance, ["rating", "pick", "reject", "unflag"].contains(where: { c.hasPrefix($0) }) {
                send(.action("next"))
            }
        case .shortcut(let s):
            postShortcut(s)
        case .reset:
            panel.resetActive()
        case .origin:
            panel.restoreOrigin()
        case .escape:
            if valueEntry != nil { closeValueEntry() }
            else if keyMapVisible { keyMapVisible = false; onOverlayChange() }
            else if profile.panel { panel.escape() }
        case .group(let label):
            // Outside "hold" (menu, combination): opens and confirms the last slider.
            if profile.panel, let g = panel.groupIndex(named: label) { panel.beginChoosing(g); panel.endChoosing(g) }
        case .fine:
            panel.setFine(!panel.fine)
        case .keyMap:
            keyMapVisible.toggle()
            onOverlayChange()
        case .panel:
            panelPinned.toggle()
            toast(panelPinned ? "Panel pinned" : "Panel released")
            if panelPinned && profile.panel { onPanelActivity() }
            onOverlayChange()
        case .nextProfile:
            let c = candidates(for: frontApp)
            if let i = c.firstIndex(of: profileIndex) {
                setProfile(c[(i + 1) % c.count], announce: true)
                if c.count == 1 { toast("Profile: \(profile.name) (the only one for this app)") }
            }
        case .wheel(let r):
            baseWheel = r
            onOverlayChange()
        case .wheelWhileHeld(let r):
            toast(r.label + " (hold)")
        case .menu(let id):
            openMenu(id, opener: key)
        case .presets:
            openPresets(opener: key)
        case .presetsFavorites:
            openPresets(opener: key, onlyFavorites: true)
        case .compose:
            openCompose(opener: key)
        case .fullPanel:
            toggleFullPanel()
        case .value:
            openValueEntry()
        case .hslLayout:
            config.hslLayout = config.hslLayout == "color" ? "kind" : "color"
            panel.hslByColor = config.hslLayout == "color"
            toast(config.hslLayout == "color" ? "HSL: by color" : "HSL: by setting")
            onPanelActivity()
        case .autoAdvance:
            config.autoAdvance.toggle()
            toast(config.autoAdvance ? "Auto-advance: on" : "Auto-advance: off")
        case .curve:
            openCurve(opener: key)
        case .grade:
            openGrade(opener: key)
        case .macro(let name):
            runMacro(name)
        case .text(let t):
            typeText(t)
        case .open(let target):
            openTarget(target)
        case .param(let id):
            guard panel.inDevelop, panel.connected else { toast("Switch to Develop to adjust a slider"); return }
            guard let p = Catalog.param(id) ?? panel.groups.flatMap(\.params).first(where: { $0.id == id }) else {
                toast("Unknown slider: \(id)"); return
            }
            panel.pinParam(p)
        case .lrMenu(let path):
            if !runLightroomMenu(path) { toast("Command not found: \(path.split(separator: ">").last.map(String.init) ?? path)") }
        case .applyPreset(let name):
            send(.presetNamed(name))
            toast("Preset: \(name.components(separatedBy: " · ").last ?? name)")
        case .presetApply, .wait, .none:
            break   // "preset:apply" is only used while browsing presets
        }
    }

    // MARK: Numeric entry, LEDs, Shift

    public func openValueEntry() {
        guard profile.panel, panel.inDevelop, panel.connected, !panel.isChoosing else { toast("Entry: switch to Develop"); return }
        let p = panel.activeParam
        valueEntry = ValueEntry(name: p.name, id: p.id, current: panel.values[p.id], min: p.min, max: p.max, decimals: p.decimals)
        onOverlayChange()
    }

    /// Confirms the typed value (comma or point); false if the text is not a number.
    @discardableResult
    public func submitValue(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard valueEntry != nil, let v = Double(t) else { return false }
        valueEntry = nil
        panel.setActive(v)
        onOverlayChange()
        return true
    }

    public func closeValueEntry() {
        guard valueEntry != nil else { return }
        valueEntry = nil
        onOverlayChange()
    }

    private func updateShift() {
        let new = down.last { k in profile.combos.contains { $0.held == k.label } }
        if new != shiftKey { shiftKey = new; onOverlayChange() }
    }

    /// Keys whose LED must be on: held keys, keys of the Shift layer, auto-advance.
    public func activeLEDs() -> Set<Key> {
        guard !asleep else { return [] }
        var s = Set<Key>()
        for (k, a) in holding where a.isHold { s.insert(k) }
        if let sh = shiftKey {
            s.insert(sh)
            for c in profile.combos where c.held == sh.label {
                if let k = Key.allCases.first(where: { $0.label == c.key }) { s.insert(k) }
            }
        }
        if config.autoAdvance, profile.panel { s.insert(.cut) }
        return s.filter { $0.led != nil }
    }

    /// A key's label for the mini-HUD: the Shift layer when a Shift key is held.
    public func hudLabel(_ key: Key) -> (text: String, dimmed: Bool) {
        if let sh = shiftKey {
            if let c = profile.combo(held: sh, key: key) { return (c.label, false) }
            return (key == sh ? profile.binding(key)?.press?.label ?? "" : "", true)
        }
        return (profile.binding(key)?.press?.label ?? "", false)
    }

    /// The held Shift is a real layer key (not a slider group): the mini-HUD shows by itself.
    public var shiftIsLayer: Bool {
        guard let sh = shiftKey else { return false }
        return !(profile.binding(sh)?.press?.action.isHold ?? false)
    }

    // MARK: Presets

    public func openPresets(opener: Key?, onlyFavorites: Bool = false) {
        guard profile.panel, panel.inDevelop, panel.connected else { toast("Presets: switch to Develop"); return }
        if onlyFavorites && config.favoritePresets.isEmpty {
            toast("No favorites: open the presets and press DIS to add some"); return
        }
        presetAccumulator = 0
        let applyKey = Key.allCases.first { profile.binding($0)?.press?.action == .presetApply }
        presets = PresetBrowser(names: [], highlight: 0, loading: true, opener: opener,
                                applyKey: applyKey, preview: config.presetPreview)
        presets?.favorites = Set(config.favoritePresets)
        presets?.onlyFavorites = onlyFavorites
        send(.presetsList)
        onOverlayChange()
    }

    /// Applying keeps the highlighted preset; closing without applying changes nothing
    /// (with live preview, restores the original settings).
    public func closePresets(keep: Bool) {
        guard let p = presets else { return }
        presets = nil
        if keep, let name = p.highlightedName {
            if p.preview {
                previewCommit = true
                requestPreview(p.listIndex(p.highlight))
            } else {
                send(.presetApply(p.listIndex(p.highlight)))
            }
            toast("Preset: \(name.components(separatedBy: " · ").last ?? name)")
        } else if p.preview {
            previewCommit = false
            requestPreview(0)   // undoes the preview: back to the original settings
        }
        onOverlayChange()
    }

    /// Requests the preview of preset n (0 = original settings). The last one requested wins.
    private func requestPreview(_ n: Int) {
        previewWanted = n
        pumpPreview()
    }

    /// One preview at a time: undo the current one (a single transaction), apply the wanted one,
    /// and on confirmation extend the preset to the other selected photos.
    private func pumpPreview() {
        guard !previewBusy else { return }
        if let a = previewApplied, a != previewWanted {
            previewBusy = true
            undoLightroomEdit { [weak self] in
                guard let self else { return }
                self.previewApplied = nil
                self.previewBusy = false
                self.pumpPreview()
            }
            return
        }
        if previewApplied == nil, previewWanted > 0 {
            previewBusy = true
            send(.presetPreview(previewWanted))
            return
        }
        if previewCommit, let a = previewApplied {
            previewCommit = false
            previewApplied = nil
            previewWanted = 0
            send(.presetCommit(a))
        }
    }

    /// Adds or removes the highlighted preset from the favorites (DIS while browsing).
    public func toggleFavorite() {
        guard var p = presets, let name = p.highlightedName else { toast("Choose a preset"); return }
        if let i = config.favoritePresets.firstIndex(of: name) {
            config.favoritePresets.remove(at: i)
            p.favorites.remove(name)
            toast("Removed from favorites")
        } else {
            config.favoritePresets.append(name)
            p.favorites.insert(name)
            toast("Added to favorites")
        }
        p.highlight = Swift.min(p.highlight, p.count)
        presets = p
        onFavoritesChange(config.favoritePresets)
        onOverlayChange()
    }
    /// Clicks a command in Lightroom's menus; false if not found. Wired by the app.
    @ObservationIgnored public var runLightroomMenu: (String) -> Bool = { _ in false }
    @ObservationIgnored public var onFavoritesChange: ([String]) -> Void = { _ in }
    /// Undoes Lightroom's last edit (Edit > Undo) then calls `done`.
    /// Wired by the app; without it (tests), nothing to wait for.
    @ObservationIgnored public var undoLightroomEdit: (@escaping () -> Void) -> Void = { $0() }
    // Preset preview: one preview = one undoable transaction, undone before the next.
    @ObservationIgnored private var previewApplied: Int?
    @ObservationIgnored private var previewWanted = 0
    @ObservationIgnored private var previewBusy = false
    @ObservationIgnored private var previewCommit = false

    /// Plugin messages: the panel first, then what concerns the engine.
    public func receive(_ message: PluginMessage) {
        panel.receive(message)
        if case .previewDone(let n) = message { previewBusy = false; previewApplied = n; pumpPreview() }
        if case .error(let e) = message, e.hasPrefix("preview") { previewBusy = false; previewApplied = nil; previewCommit = false }
        if case .curve(let ch, let pts) = message, fullPanel, ch == fullCurve.channel, !fullCurveDirty {
            let pts = pts.count >= 2 ? pts : CurveMath.linear
            fullCurve.points = pts
            fullCurve.selected = Swift.min(fullCurve.selected, pts.count - 1)
            fullCurve.loading = false
            onOverlayChange()
        }
        if case .curve(let ch, let pts) = message, var c = curve, ch == c.channel {
            let pts = pts.count >= 2 ? pts : CurveMath.linear
            if c.originals[ch] == nil { c.originals[ch] = pts }
            c.points = pts
            c.selected = Swift.min(c.selected, pts.count - 1)
            c.loading = false
            curve = c
            onOverlayChange()
        }
        if case .presets(let names) = message, var p = presets {
            p.names = names
            p.loading = false
            presets = p
            if names.isEmpty { toast("No preset found"); closePresets(keep: false) }
            onOverlayChange()
        }
    }

    // MARK: Tone curve

    public func openCurve(opener: Key?) {
        guard profile.panel, panel.inDevelop, panel.connected else { toast("Curve: switch to Develop"); return }
        if curve != nil { closeCurve(keep: true); return }
        curveAccumulator = 0
        curveDirty = false
        curve = CurveEditor(opener: opener)
        send(.curveGet("rgb"))
        onOverlayChange()
    }

    /// Confirming keeps the curve; cancelling restores the initial ones.
    public func closeCurve(keep: Bool) {
        guard let c = curve else { return }
        if keep {
            if curveDirty { flushCurve(at: curveLastSend + curveSendInterval) }
        } else {
            for ch in c.edited { if let o = c.originals[ch] { send(.curveSet(ch, o)) } }
            curveDirty = false
        }
        curve = nil
        onOverlayChange()
    }

    private func flushCurve(at t: TimeInterval) {
        guard let c = curve else { curveDirty = false; return }
        curveDirty = false
        curveLastSend = t
        send(.curveSet(c.channel, c.points))
    }

    /// Keys specific to the curve: true if the key is taken.
    private func curveKey(_ key: Key) -> Bool {
        guard var c = curve else { return false }
        if key == c.opener || profile.binding(key)?.press?.action == .curve {
            closeCurve(keep: true); toast("Curve applied"); return true
        }
        if profile.binding(key)?.press?.action == .escape {
            closeCurve(keep: false); toast("Curve cancelled"); return true
        }
        switch key {
        case .cam1, .cam2, .cam3, .cam4:
            let ch = CurveEditor.channels[[Key.cam1, .cam2, .cam3, .cam4].firstIndex(of: key)!]
            if ch != c.channel {
                if curveDirty { flushCurve(at: curveLastSend + curveSendInterval) }
                c.channel = ch; c.loading = true; c.selected = 0
                curve = c
                send(.curveGet(ch))
                onOverlayChange()
            }
        case .cam7:
            guard c.points.count < 16 else { toast("Curve: 16 points at most"); return true }
            let i = c.selected < c.points.count - 1 ? c.selected : c.selected - 1
            guard i >= 0 else { return true }
            let x = ((c.points[i].x + c.points[i + 1].x) / 2).rounded()
            guard x > c.points[i].x, x < c.points[i + 1].x else { toast("Curve: no room here"); return true }
            c.points.insert(CurvePoint(x, CurveMath.value(c.points, at: x).rounded()), at: i + 1)
            c.selected = i + 1
            changeCurve(&c)
        case .cam8:
            guard c.selected > 0, c.selected < c.points.count - 1 else { toast("Curve: the endpoints stay"); return true }
            c.points.remove(at: c.selected)
            c.selected -= 1
            changeCurve(&c)
        case .cam5, .cam6, .cam9:
            break   // no effect: avoids giving a rating by mistake
        default:
            if profile.binding(key)?.press?.action == .reset {
                c.points = CurveMath.linear; c.selected = 0
                changeCurve(&c)
            } else {
                return false
            }
        }
        return true
    }

    private func changeCurve(_ c: inout CurveEditor) {
        c.edited.insert(c.channel)
        curve = c
        curveDirty = true
        onOverlayChange()
    }

    /// Wheel: point height (adjust), point choice (navigate), position (scroll).
    private func curveWheel(_ steps: Int) {
        guard var c = curve, !c.loading else { return }
        let fine = panel.fine ? 0.25 : 1.0
        let i = c.selected
        switch wheelRole {
        case .adjust:
            c.points[i].y = Swift.max(0, Swift.min(255, c.points[i].y + Double(steps) * fine))
            changeCurve(&c)
        case .scroll:
            let lo = i > 0 ? c.points[i - 1].x + 1 : 0
            let hi = i < c.points.count - 1 ? c.points[i + 1].x - 1 : 255
            c.points[i].x = Swift.max(lo, Swift.min(hi, c.points[i].x + Double(steps) * fine))
            changeCurve(&c)
        case .navigate:
            curveAccumulator += steps
            let rows = curveAccumulator / stepsPerMenuRow
            curveAccumulator -= rows * stepsPerMenuRow
            if rows != 0 {
                c.selected = Swift.max(0, Swift.min(c.points.count - 1, i + rows))
                curve = c
                onOverlayChange()
            }
        }
    }

    // MARK: Panel following the tool

    @ObservationIgnored private var autoPinned = false

    private static let maskTools: Set<String> = ["masking", "gradient", "circularGradient", "localized"]

    /// Groups shown by the Floating Panel: those of the active tool, otherwise those of the configuration.
    func contextGroups() -> [ParamGroup] {
        guard config.autoToolPanels, profile.panel else { return config.groups }
        if Self.maskTools.contains(panel.tool) { return Catalog.masking }
        if panel.tool == "crop", let g = Catalog.develop.first(where: { $0.label == "Crop" }) { return [g] }
        return config.groups
    }

    private func toolChanged(_ tool: String) {
        let g = contextGroups()
        let special = g != config.groups
        panel.setGroups(g)
        // The Masking tool swaps the groups (keys open the mask sliders) but does not pop the panel up by itself.
        if special && tool != "masking" {
            if !panelPinned { panelPinned = true; autoPinned = true }
            onPanelActivity()
        } else if autoPinned {
            panelPinned = false
            autoPinned = false
        }
        onOverlayChange()
    }

    // MARK: Grading wheels

    public func openGrade(opener: Key?) {
        guard profile.panel, panel.inDevelop, panel.connected else { toast("Grading: switch to Develop"); return }
        if grade != nil { closeGrade(keep: true); return }
        gradePending = [:]
        var g = GradeEditor(opener: opener)
        for w in GradeEditor.wheels {
            for id in [w.hue, w.sat, w.lum] {
                if let v = panel.values[id] { g.originals[id] = v }
                send(.get(id))
            }
        }
        grade = g
        onOverlayChange()
    }

    public func closeGrade(keep: Bool) {
        guard let g = grade else { return }
        flushGrade()
        if !keep { for (id, v) in g.originals { send(.set(id, v)) } }
        grade = nil
        onOverlayChange()
    }

    /// Chooses a wheel (mouse hover or CAM 1 to 4 keys).
    public func selectWheel(_ i: Int) {
        guard var g = grade, GradeEditor.wheels.indices.contains(i), g.selected != i else { return }
        flushGrade()
        g.selected = i
        grade = g
        onOverlayChange()
    }

    /// Mouse: a click or drag on wheel `i` places the point (hue and saturation).
    public func placeWheel(_ i: Int, dx: Double, dy: Double, radius: Double) {
        guard grade != nil, GradeEditor.wheels.indices.contains(i) else { return }
        flushGrade()
        selectWheel(i)
        let w = GradeEditor.wheels[i]
        let p = GradeEditor.hueSat(dx: dx, dy: dy, radius: radius)
        panel.preview(w.hue, p.hue); panel.preview(w.sat, p.sat)
        send(.set(w.hue, p.hue)); send(.set(w.sat, p.sat))
        onOverlayChange()
    }

    /// True during a mouse drag: hover no longer changes the chosen wheel.
    public var gradeDragging = false

    private func flushGrade() {
        guard !gradePending.isEmpty else { return }
        let p = gradePending
        gradePending = [:]
        for (id, d) in p { send(.add(id, d)) }
    }

    private func gradeKey(_ key: Key) -> Bool {
        guard var g = grade else { return false }
        if profile.binding(key)?.press?.action == .grade || profile.binding(key)?.press?.action == .panel {
            closeGrade(keep: true); toast("Grading applied"); return true
        }
        if profile.binding(key)?.press?.action == .escape {
            closeGrade(keep: false); toast("Grading cancelled"); return true
        }
        switch key {
        case .cam1, .cam2, .cam3, .cam4:
            selectWheel([Key.cam1, .cam2, .cam3, .cam4].firstIndex(of: key)!)
        case .cam5, .cam6, .cam7, .cam8, .cam9:
            break   // no rating by mistake
        default:
            if profile.binding(key)?.press?.action == .reset {
                flushGrade()
                let w = GradeEditor.wheels[g.selected]
                for id in [w.hue, w.sat, w.lum] { send(.reset(id)) }
                g = grade ?? g
            } else {
                return false
            }
        }
        return true
    }

    /// SHTL: hue, SCRL: saturation, JOG: luminance. ROLL held = fine.
    private func gradeWheel(_ steps: Int) {
        guard let g = grade else { return }
        let w = GradeEditor.wheels[g.selected]
        let fine = panel.fine ? 0.25 : 1.0
        let (id, step): (String, Double) = switch wheelRole {
        case .adjust: (w.hue, 2)
        case .scroll: (w.sat, 1)
        case .navigate: (w.lum, 1)
        }
        gradePending[id, default: 0] += Double(steps) * step * fine
    }

    // MARK: Full Develop Panel

    public func toggleFullPanel() {
        if fullPanel { closeFullPanel(); return }
        guard profile.panel, panel.inDevelop, panel.connected else { toast("Full panel: switch to Develop"); return }
        fullPanel = true
        fullCurve = CurveEditor(opener: nil)
        fullCurveHover = nil
        fullCurveDirty = false
        send(.curveGet("rgb"))
        for (_, params) in Catalog.lightroomOrder { for p in params { send(.get(p.id)) } }
        onOverlayChange()
    }

    public func closeFullPanel() {
        guard fullPanel else { return }
        if fullCurveDirty { flushFullCurve(at: fullCurveLastSend + curveSendInterval) }
        fullCurveHover = nil
        fullPanel = false
        onOverlayChange()
    }

    /// The mouse hovers a slider of the full panel: the wheel adjusts it.
    public func hoverFull(_ id: String) {
        guard fullPanel, panel.activeParam.id != id, let p = Catalog.param(id) else { return }
        panel.pinParam(p)
    }

    /// Mouse: a click or drag on a slider's bar gives it that value.
    public func setFull(_ id: String, _ value: Double) {
        guard fullPanel, let p = Catalog.param(id) else { return }
        if panel.activeParam.id != id { panel.pinParam(p) }
        panel.setActive(value)
    }

    /// Double-click: resets the slider to zero.
    public func resetFull(_ id: String) {
        guard fullPanel, let p = Catalog.param(id) else { return }
        if panel.activeParam.id != id { panel.pinParam(p) }
        panel.resetActive()
    }

    // MARK: Full panel curve

    private func flushFullCurve(at t: TimeInterval) {
        fullCurveDirty = false
        fullCurveLastSend = t
        send(.curveSet(fullCurve.channel, fullCurve.points))
    }

    private func fullCurveChanged() {
        fullCurve.edited.insert(fullCurve.channel)
        fullCurveDirty = true
        onOverlayChange()
    }

    /// Switches channel (RGB, red, green, blue): the current curve is sent first.
    public func selectFullCurveChannel(_ ch: String) {
        guard fullPanel, CurveEditor.channels.contains(ch), ch != fullCurve.channel else { return }
        if fullCurveDirty { flushFullCurve(at: fullCurveLastSend + curveSendInterval) }
        fullCurve.channel = ch
        fullCurve.loading = true
        fullCurve.selected = 0
        fullCurveHover = nil
        send(.curveGet(ch))
        onOverlayChange()
    }

    /// Point under the mouse (index), or nil: the wheel adjusts it while hovered.
    public func hoverFullCurvePoint(_ i: Int?) {
        guard fullPanel, fullCurveHover != i else { return }
        fullCurveHover = i
        if let i, i < fullCurve.points.count { fullCurve.selected = i }
        onOverlayChange()
    }

    /// Index of the nearest point (radius in curve units), or nil.
    public func fullCurveNearest(x: Double, y: Double, radius: Double) -> Int? {
        var best: (Int, Double)?
        for (i, p) in fullCurve.points.enumerated() {
            let d = ((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)).squareRoot()
            if d <= radius, best == nil || d < best!.1 { best = (i, d) }
        }
        return best?.0
    }

    /// Mouse down: grabs the nearby point, otherwise adds one on the curve at the clicked spot.
    public func fullCurveGrab(x: Double, y: Double, radius: Double) {
        guard fullPanel, !fullCurve.loading else { return }
        let x = Swift.max(0, Swift.min(255, x.rounded())), y = Swift.max(0, Swift.min(255, y.rounded()))
        if let i = fullCurveNearest(x: x, y: y, radius: radius) {
            fullCurve.selected = i
            onOverlayChange()
            return
        }
        guard fullCurve.points.count < 16 else { toast("Curve: 16 points at most"); return }
        guard let i = fullCurve.points.firstIndex(where: { $0.x >= x }), i > 0,
              fullCurve.points[i].x > x, fullCurve.points[i - 1].x < x else { return }
        fullCurve.points.insert(CurvePoint(x, y), at: i)
        fullCurve.selected = i
        fullCurveChanged()
    }

    /// Drag: moves the grabbed point (the endpoints only move vertically).
    public func fullCurveDrag(x: Double, y: Double) {
        guard fullPanel, !fullCurve.loading, fullCurve.selected < fullCurve.points.count else { return }
        let i = fullCurve.selected, last = fullCurve.points.count - 1
        var p = fullCurve.points[i]
        p.y = Swift.max(0, Swift.min(255, y.rounded()))
        if i > 0, i < last {
            p.x = Swift.max(fullCurve.points[i - 1].x + 1, Swift.min(fullCurve.points[i + 1].x - 1, x.rounded()))
        }
        guard p != fullCurve.points[i] else { return }
        fullCurve.points[i] = p
        fullCurveChanged()
    }

    /// Double-click on a point: removes it (except the endpoints).
    public func fullCurveRemove(x: Double, y: Double, radius: Double) {
        guard fullPanel, !fullCurve.loading, let i = fullCurveNearest(x: x, y: y, radius: radius),
              i > 0, i < fullCurve.points.count - 1 else { return }
        fullCurve.points.remove(at: i)
        fullCurve.selected = Swift.max(0, i - 1)
        fullCurveHover = nil
        fullCurveChanged()
    }

    public func fullCurveReset() {
        guard fullPanel, !fullCurve.loading else { return }
        fullCurve.points = CurveMath.linear
        fullCurve.selected = 0
        fullCurveHover = nil
        fullCurveChanged()
    }

    /// Wheel on a hovered point: height (adjust) or position (scroll).
    private func fullCurveWheel(_ steps: Int) {
        guard !fullCurve.loading, let i = fullCurveHover, i < fullCurve.points.count else { return }
        let fine = panel.fine ? 0.25 : 1.0
        var p = fullCurve.points[i]
        if wheelRole == .scroll, i > 0, i < fullCurve.points.count - 1 {
            p.x = Swift.max(fullCurve.points[i - 1].x + 1, Swift.min(fullCurve.points[i + 1].x - 1, p.x + Double(steps) * fine))
        } else {
            p.y = Swift.max(0, Swift.min(255, p.y + Double(steps) * fine))
        }
        fullCurve.points[i] = p
        fullCurve.selected = i
        fullCurveChanged()
    }

    // MARK: Mode composition

    public func openCompose(opener: Key?) {
        guard profile.panel, panel.inDevelop, panel.connected else { toast("Composition: switch to Develop"); return }
        if compose != nil { closeCompose(keep: true); return }
        var c = Compose(opener: opener)
        send(.action("tool crop"))
        for id in Compose.ids {
            if let v = panel.values[id] { c.originals[id] = v }
            send(.get(id))
        }
        compose = c
        onOverlayChange()
    }

    public func closeCompose(keep: Bool) {
        guard let c = compose else { return }
        if !keep { for (id, v) in c.originals { panel.preview(id, v); send(.set(id, v)) } }
        compose = nil
        send(.action("tool loupe"))
        onOverlayChange()
    }

    public func selectComposeRow(_ i: Int) {
        guard var c = compose, Compose.rows.indices.contains(i) else { return }
        switch i {
        case 4:
            for (id, v) in [("CropLeft", 0.0), ("CropRight", 1), ("CropTop", 0), ("CropBottom", 1), ("CropAngle", 0)] {
                panel.preview(id, v); send(.set(id, v))
            }
            toast("Frame reset")
        case 5: send(.action("previous")); c.originals = [:]
        case 6: send(.action("next")); c.originals = [:]
        default: c.selected = i
        }
        if i >= 5 { for id in Compose.ids { send(.get(id)) } }
        compose = c
        onOverlayChange()
    }

    private func composeKey(_ key: Key) -> Bool {
        guard let c = compose else { return false }
        if key == c.opener || profile.binding(key)?.press?.action == .compose {
            closeCompose(keep: true); toast("Frame confirmed"); return true
        }
        if profile.binding(key)?.press?.action == .escape {
            closeCompose(keep: false); toast("Frame cancelled"); return true
        }
        let rows: [Key] = [.cam1, .cam2, .cam3, .cam4, .cam5, .cam6, .cam7]
        if let i = rows.firstIndex(of: key) { selectComposeRow(i); return true }
        return false
    }

    /// Current frame (normalized values, 0…1), with fallbacks if Lightroom has not answered yet.
    public var composeFrame: (l: Double, r: Double, t: Double, b: Double, angle: Double) {
        let v = panel.values
        return (v["CropLeft"] ?? 0, v["CropRight"] ?? 1, v["CropTop"] ?? 0, v["CropBottom"] ?? 1, v["CropAngle"] ?? 0)
    }

    private func composeWheel(_ steps: Int) {
        guard let c = compose else { return }
        let f = composeFrame
        let fine = panel.fine ? 0.25 : 1.0
        let n = Double(steps) * fine
        func put(_ id: String, _ v: Double) { panel.preview(id, v); send(.set(id, v)) }
        switch c.selected {
        case 0:
            put("CropAngle", Swift.max(-45, Swift.min(45, ((f.angle + n * 0.2) * 10).rounded() / 10)))
        case 1:
            let d = Swift.max(-f.t, Swift.min(1 - f.b, n * 0.004))
            put("CropTop", f.t + d); put("CropBottom", f.b + d)
        case 2:
            let d = Swift.max(-f.l, Swift.min(1 - f.r, n * 0.004))
            put("CropLeft", f.l + d); put("CropRight", f.r + d)
        case 3:
            // Wheel to the right: tighten the frame around its center, without changing its ratio.
            let w = f.r - f.l, h = f.b - f.t
            let k = Swift.max(0.05 / Swift.min(w, h), Swift.min(1 / Swift.max(w, h), 1 - n * 0.01))
            let cx = (f.l + f.r) / 2, cy = (f.t + f.b) / 2
            let nw = w * k, nh = h * k
            let l = Swift.max(0, Swift.min(1 - nw, cx - nw / 2)), t = Swift.max(0, Swift.min(1 - nh, cy - nh / 2))
            put("CropLeft", l); put("CropRight", l + nw); put("CropTop", t); put("CropBottom", t + nh)
        default: break
        }
        onOverlayChange()
    }

    // MARK: Macros

    @ObservationIgnored private var macroToken = 0

    /// Steps of a macro, nested macros expanded (4 levels at most).
    func expand(_ name: String, depth: Int = 0) -> [ActionSpec]? {
        guard depth < 4, let lines = config.macros[name] else { return nil }
        var out: [ActionSpec] = []
        for line in lines {
            guard let spec = ActionSpec(line) else { continue }
            if case .macro(let inner) = spec.action { out += expand(inner, depth: depth + 1) ?? [] } else { out.append(spec) }
        }
        return out
    }

    public func runMacro(_ name: String) {
        guard let steps = expand(name) else { toast("Macro \"\(name)\" not found"); return }
        macroToken += 1
        playMacro(steps, at: 0, token: macroToken)
    }

    /// A running macro is abandoned as soon as another starts or the profile changes.
    public func cancelMacro() { macroToken += 1 }

    private func playMacro(_ steps: [ActionSpec], at i: Int, token: Int) {
        guard token == macroToken, i < steps.count else { return }
        var delay = 0.03   // small interval between two shortcuts, so the app picks them all up
        if case .wait(let ms) = steps[i].action { delay = Double(ms) / 1000 } else { run(steps[i]) }
        guard i + 1 < steps.count else { return }
        schedule(delay) { [weak self] in self?.playMacro(steps, at: i + 1, token: token) }
    }

    /// The panel already shows the result of these commands: no message.
    private func isSilentInPanel(_ c: String) -> Bool { c.hasPrefix("next") || c.hasPrefix("previous") }

    private func navigate(forward: Bool) {
        if profile.panel {
            send(.action(forward ? "next" : "previous"))
        } else if let s = Shortcut(forward ? "→" : "←") {
            postShortcut(s)
        }
    }

    // MARK: Menu rapide

    public func openMenu(_ id: String, opener: Key?) {
        guard let lines = profile.menus[id], let opener else { toast("Menu \"\(id)\" not found"); return }
        let items = lines.map { $0 == "-" ? MenuItem(spec: nil) : MenuItem(spec: ActionSpec($0)) }
            .filter { $0.isSeparator || $0.spec != nil }
        guard let first = items.firstIndex(where: { !$0.isSeparator }) else { return }
        menuAccumulator = 0
        menu = QuickMenu(id: id, opener: opener, items: items, highlight: first)
        onOverlayChange()
    }

    public func closeMenu() {
        menu = nil
        onOverlayChange()
    }

    /// Opener key pressed again: when the press is long, confirms the highlighted row.
    private func validateOpenOverlay(key: Key, prev: Int) {
        // The press already moved on by one row: we confirm the one that was displayed before.
        if presets != nil { presets?.highlight = prev; closePresets(keep: true); return }
        if var m = menu {
            m.highlight = prev
            let spec = m.items[m.highlight].spec
            menu = nil
            onOverlayChange()
            if let spec { run(spec, key: key) }
        }
    }

    private func nextWrapping(in items: [MenuItem], from i: Int) -> Int {
        let n = items.count
        for d in 1...n {
            let j = (i + d) % n
            if !items[j].isSeparator { return j }
        }
        return i
    }

    private func moveHighlight(in items: [MenuItem], from i: Int, by rows: Int) -> Int {
        var at = i
        var left = abs(rows)
        let dir = rows > 0 ? 1 : -1
        while left > 0 {
            var j = at + dir
            while items.indices.contains(j) && items[j].isSeparator { j += dir }
            guard items.indices.contains(j) else { break }
            at = j
            left -= 1
        }
        return at
    }

    /// Combinations available while holding the key that opens this panel: (key, label).
    public func comboHints(forGroup label: String) -> [(key: String, label: String)] {
        guard let opener = Key.allCases.first(where: { profile.binding($0)?.press?.action == .group(label) }) else { return [] }
        return profile.combos.filter { $0.held == opener.label }.map { ($0.key, $0.action.label) }
    }

    // MARK: Key Map

    /// A key's labels in the active profile: press, then double / long / combinations.
    public func describe(_ key: Key) -> (main: String, extra: String?) {
        let b = profile.binding(key)
        var extra: [String] = []
        if let d = b?.double { extra.append("×2 \(d.label)") }
        if let l = b?.long { extra.append("long \(l.label)") }
        let asHeld = profile.combos.filter { $0.held == key.label }
        if !asHeld.isEmpty { extra.append("+ \(asHeld.count) combination\(asHeld.count > 1 ? "s" : "")") }
        return (b?.press?.label ?? "", extra.isEmpty ? nil : extra.joined(separator: " · "))
    }
}
