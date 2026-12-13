import Foundation
import Observation
import LightroomKit
import SpeedEditorKit

/// Floating Panel logic, without display or hardware (testable).
///
/// - Hold a group key: the panel opens on that group, the wheel
///   steps through the sliders; releasing picks the highlighted slider.
///   A short press reopens the group's last slider directly.
/// - Otherwise the wheel adjusts the active slider (ROLL held = fine, step ÷ 4).
/// - CUT resets the active slider; ESC puts it back to its value from before the
///   adjustment (or cancels the choice in progress).
/// - The values shown are those Lightroom returns.
@Observable
public final class ToolboxController {
    public enum Mode: Equatable {
        case adjusting
        case choosing(group: Int, highlight: Int)
    }

    public private(set) var groups: [ParamGroup]
    public private(set) var mode: Mode = .adjusting
    public private(set) var groupIndex = 0
    public private(set) var paramIndex = 0
    public private(set) var lastUsed: [Int]
    public private(set) var values: [String: Double] = [:]
    public private(set) var module = "unknown"
    public private(set) var tool = "none"
    public private(set) var ranges: [String: ClosedRange<Double>] = [:]
    /// Called when the develop tool changes ("loupe", "crop", "masking"…).
    /// Called when the Lightroom module changes.
    @ObservationIgnored public var onModuleChange: (String) -> Void = { _ in }
    @ObservationIgnored public var onToolChange: (String) -> Void = { _ in }
    /// Value of the active slider before the first notch of this adjustment session.
    public private(set) var origin: Double?
    public var fine = false
    /// HSL mixer sorted by color (Red: hue, saturation, luminance…) instead of by setting.
    public var hslByColor = false
    /// Last HSL color chosen, so that "Saturation" stays on the same color as "Hue".
    public private(set) var hslColor = 0
    public private(set) var connected = false

    /// Wheel notches to go down one row when choosing.
    public var stepsPerRow = 4
    public var fineFactor = 0.25

    /// Sending a command to the plugin.
    @ObservationIgnored public var send: (PluginCommand) -> Void = { _ in }
    /// User gesture on the device (the panel shows up).
    @ObservationIgnored public var onActivity: () -> Void = {}

    @ObservationIgnored private var pendingSteps = 0.0
    @ObservationIgnored private var chooseAccumulator = 0

    public init(groups: [ParamGroup] = Catalog.develop) {
        self.groups = groups
        self.lastUsed = Array(repeating: 0, count: groups.count)
    }

    /// Replaces the panels (configuration changed).
    public func setGroups(_ new: [ParamGroup]) {
        guard !new.isEmpty, new != groups else { return }
        flush()
        groups = new
        lastUsed = Array(repeating: 0, count: new.count)
        groupIndex = 0
        paramIndex = 0
        mode = .adjusting
        origin = nil
        pendingSteps = 0
        if connected { requestValues(of: 0) }
    }

    // MARK: Derived state

    public var activeGroup: ParamGroup { groups[groupIndex] }
    public var activeParam: Param { effective(activeGroup.params[paramIndex]) }

    /// Local settings (masks) take the bounds given by Lightroom: step and display follow.
    public func effective(_ p: Param) -> Param {
        guard p.id.hasPrefix("local_"), let r = ranges[p.id], r.upperBound > r.lowerBound, p.max > p.min else { return p }
        let scale = (r.upperBound - r.lowerBound) / (p.max - p.min)
        let span = r.upperBound - r.lowerBound
        return Param(p.id, p.name, r.lowerBound, r.upperBound, step: p.step * scale, decimals: span <= 20 ? 2 : (span <= 200 ? p.decimals : 0))
    }
    public var inDevelop: Bool { module == "develop" }
    public var isChoosing: Bool { if case .choosing = mode { true } else { false } }

    /// Group shown by the panel: the one being browsed, otherwise the active one.
    public var shownGroupIndex: Int {
        if case .choosing(let g, _) = mode { return g }
        return groupIndex
    }
    /// Highlighted row in the shown group.
    public var shownParamIndex: Int {
        if case .choosing(_, let h) = mode { return h }
        return paramIndex
    }

    // MARK: Actions (called by Engine according to the profile)

    /// Former French group names, still accepted so that older configuration files keep working.
    static let legacyGroupNames = ["Lumière": "Light", "Couleur": "Color", "Présence": "Presence", "Détail": "Detail",
                                   "Étalonnage": "Grading", "Courbe": "Curve", "Recadrage": "Crop", "Calibrage": "Calibration",
                                   "Teinte": "Hue", "Saturation": "Saturation", "Luminance": "Luminance", "Curseur": "Slider"]

    public func groupIndex(named label: String) -> Int? {
        groups.firstIndex { $0.label == label }
            ?? Self.legacyGroupNames[label].flatMap { name in groups.firstIndex { $0.label == name } }
    }

    /// Makes a specific slider active, whatever its group; outside the panel's groups,
    /// it goes into a temporary "Slider" group.
    public func pinParam(_ p: Param) {
        flush()
        if let g = groups.firstIndex(where: { $0.params.contains { $0.id == p.id } }),
           let i = groups[g].params.firstIndex(where: { $0.id == p.id }) {
            groupIndex = g; paramIndex = i; lastUsed[g] = i
        } else if let t = groups.firstIndex(where: { $0.label == "Slider" && $0.params.count == 1 }) {
            groups[t] = ParamGroup("Slider", key: .stopPlay, [p])
            groupIndex = t; paramIndex = 0
        } else {
            groups.append(ParamGroup("Slider", key: .stopPlay, [p]))
            lastUsed.append(0)
            groupIndex = groups.count - 1; paramIndex = 0
        }
        mode = .adjusting
        origin = nil
        pendingSteps = 0
        send(.get(p.id))
        onActivity()
    }

    /// Group key pressed: this group is browsed with the wheel.
    /// `cycle`: the panel is already shown on this group, so pressing again moves to the next slider
    /// (and loops back to the first after the last).
    public func beginChoosing(_ g: Int, cycle: Bool = false) {
        flush()
        var start = hslByColor && hslKinds?.contains(g) == true ? hslColor : lastUsed[g]
        if cycle, inDevelop, g == groupIndex, mode == .adjusting, let n = groups[g].params.count as Int?, n > 0 {
            start = (paramIndex + 1) % n
        }
        mode = .choosing(group: g, highlight: start)
        chooseAccumulator = 0
        requestValues(of: g)
        onActivity()
    }

    /// Group key released: the highlighted slider becomes active.
    public func endChoosing(_ g: Int) {
        guard case .choosing(let cg, let h) = mode, cg == g else { return }
        let changed = g != groupIndex || h != paramIndex
        groupIndex = g
        paramIndex = h
        lastUsed[g] = h
        if hslKinds?.contains(g) == true { hslColor = h }
        mode = .adjusting
        if changed { origin = nil }
        pendingSteps = 0
        send(.get(activeParam.id))
        onActivity()
    }

    /// Mouse hover (like TourBox's "HoverAdjust"): the row under the cursor
    /// becomes the slider adjusted by the wheel.
    public func hover(group g: Int, param i: Int) {
        guard inDevelop, !isChoosing, groups.indices.contains(g), groups[g].params.indices.contains(i) else { return }
        guard g != groupIndex || i != paramIndex else { return }
        flush()
        groupIndex = g
        paramIndex = i
        lastUsed[g] = i
        if hslKinds?.contains(g) == true { hslColor = i }
        origin = nil
        pendingSteps = 0
        send(.get(activeParam.id))
        onActivity()
    }

    public func setFine(_ on: Bool) {
        fine = on
        if on { onActivity() }
    }

    public func resetActive() {
        guard inDevelop, !isChoosing else { onActivity(); return }
        flush()
        if origin == nil { origin = values[activeParam.id] }
        send(.reset(activeParam.id))
        onActivity()
    }

    public func restoreOrigin() {
        guard inDevelop, !isChoosing, let o = origin else { onActivity(); return }
        pendingSteps = 0
        send(.set(activeParam.id, o))
        onActivity()
    }

    /// ESC: cancels a choice in progress, otherwise goes back to the previous value.
    public func escape() {
        if isChoosing {
            mode = .adjusting
            onActivity()
        } else {
            restoreOrigin()
        }
    }

    // MARK: Default keys (without a profile: tests and demo)

    @discardableResult
    public func keyDown(_ key: Key) -> Bool {
        if let g = groups.firstIndex(where: { $0.key == key }) { beginChoosing(g); return true }
        switch key {
        case .roll: setFine(true)
        case .cut: resetActive()
        case .escape: escape()
        default: return false
        }
        return true
    }

    @discardableResult
    public func keyUp(_ key: Key) -> Bool {
        if key == .roll { setFine(false); return true }
        if let g = groups.firstIndex(where: { $0.key == key }) { endChoosing(g); return true }
        return false
    }

    /// Whole wheel notches (see WheelStepper).
    public func wheel(_ steps: Int) {
        guard steps != 0 else { return }
        switch mode {
        case .choosing(let g, let h):
            chooseAccumulator += steps
            let rows = chooseAccumulator / stepsPerRow
            chooseAccumulator -= rows * stepsPerRow
            let count = groups[g].params.count
            let next = Swift.max(0, Swift.min(count - 1, h + rows))
            mode = .choosing(group: g, highlight: next)
        case .adjusting:
            guard inDevelop else { onActivity(); return }
            if origin == nil { origin = values[activeParam.id] }
            pendingSteps += Double(steps) * (fine ? fineFactor : 1)
        }
        onActivity()
    }

    /// Immediately shows a value that was just sent (Lightroom will confirm it).
    public func preview(_ id: String, _ v: Double) { values[id] = v }

    /// Value typed on the keyboard for the active slider (clamped to its range).
    public func setActive(_ v: Double) {
        guard inDevelop, !isChoosing, connected else { onActivity(); return }
        flush()
        let p = activeParam
        if origin == nil { origin = values[p.id] }
        let clamped = min(max(v, p.min), p.max)
        values[p.id] = clamped
        send(.set(p.id, clamped))
        onActivity()
    }

    /// Sends the accumulated notches (called every ~16 ms by the app).
    public func flush() {
        guard pendingSteps != 0, connected, case .adjusting = mode else { return }
        let delta = pendingSteps * activeParam.step
        pendingSteps = 0
        send(.add(activeParam.id, delta))
    }

    // MARK: Lightroom

    public func connectionChanged(_ up: Bool) {
        connected = up
        if !up { pendingSteps = 0 }
        if up { requestValues(of: groupIndex) }
    }

    public func receive(_ message: PluginMessage) {
        switch message {
        case .range(let id, let lo, let hi):
            if hi > lo { ranges[id] = lo...hi }
        case .tool(let t):
            guard t != tool else { return }
            tool = t
            onToolChange(t)
        case .value(let id, let v):
            values[id] = v
        case .module(let m):
            guard m != module else { return }
            module = m
            pendingSteps = 0
            if inDevelop { requestValues(of: shownGroupIndex) }
            onModuleChange(m)
        case .pong, .error, .unknown, .presets, .presetNames, .curve, .check, .previewDone:
            break
        }
    }

    private func requestValues(of g: Int) {
        guard connected else { return }
        for p in groups[g].params { send(.get(p.id)) }
        if hslByColor, let kinds = hslKinds, kinds.contains(g) {
            for k in kinds where k != g { for p in groups[k].params { send(.get(p.id)) } }
        }
    }

    // MARK: Panel display

    /// Indices of the Hue, Saturation, Luminance groups (in that order), if all are there with eight colors.
    public var hslKinds: [Int]? {
        let k = ["Hue", "Saturation", "Luminance"].compactMap { l in groups.firstIndex { $0.label == l } }
        guard k.count == 3, k.allSatisfy({ groups[$0].params.count == HSLColor.all.count }) else { return nil }
        return k
    }

    /// True when the shown group is sorted by color.
    public var showsByColor: Bool { hslByColor && hslKinds?.contains(shownGroupIndex) == true }

    public struct DisplayTab: Equatable {
        public let label: String
        public let color: HSLColor?
        public let group: Int
        public let param: Int?
    }

    public struct DisplayRow: Equatable {
        public let param: Param
        public let group: Int
        public let index: Int
        public let color: HSLColor?
    }

    /// Panel tabs: the groups, or the eight colors in by-color sorting.
    public var tabs: [DisplayTab] {
        if showsByColor {
            return HSLColor.all.enumerated().map { DisplayTab(label: $1.name, color: $1, group: shownGroupIndex, param: $0) }
        }
        return groups.enumerated().map { DisplayTab(label: $1.label, color: nil, group: $0, param: nil) }
    }

    /// True if one of this color's three settings is not at zero.
    public func colorIsEdited(_ i: Int) -> Bool {
        guard let kinds = hslKinds else { return false }
        return kinds.contains { k in groups[k].params.indices.contains(i) && (values[groups[k].params[i].id] ?? 0) != 0 }
    }

    public var activeTab: Int { showsByColor ? shownParamIndex : shownGroupIndex }

    /// Panel rows: the group's sliders, or the three settings of the chosen color.
    public var rows: [DisplayRow] {
        if showsByColor, let kinds = hslKinds {
            let c = shownParamIndex
            return kinds.map { DisplayRow(param: effective(groups[$0].params[c]), group: $0, index: c, color: HSLColor.all[c]) }
        }
        let g = shownGroupIndex
        let hsl = hslKinds?.contains(g) == true
        return groups[g].params.enumerated().map {
            DisplayRow(param: effective($1), group: g, index: $0, color: hsl ? HSLColor.all[$0] : nil)
        }
    }

    public var activeRow: Int {
        if showsByColor, let kinds = hslKinds { return kinds.firstIndex(of: shownGroupIndex) ?? 0 }
        return shownParamIndex
    }
}
