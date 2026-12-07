import Foundation
import Observation
import LightroomKit
import SpeedEditorKit

/// Logique du Panneau flottant, sans affichage ni matériel (testable).
///
/// - Tenir une touche de groupe : le panneau s'ouvre sur ce groupe, la molette
///   parcourt les curseurs ; relâcher choisit le curseur en surbrillance.
///   Un appui court rouvre directement le dernier curseur du groupe.
/// - Sinon la molette règle le curseur actif (ROLL tenu = précis, pas ÷ 4).
/// - CUT réinitialise le curseur actif ; ESC le remet à sa valeur d'avant le
///   réglage (ou annule le choix en cours).
/// - Les valeurs affichées sont celles que renvoie Lightroom.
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
    /// Appelé quand l'outil de développement change (« loupe », « crop », « masking »…).
    /// Appelé quand le module Lightroom change.
    @ObservationIgnored public var onModuleChange: (String) -> Void = { _ in }
    @ObservationIgnored public var onToolChange: (String) -> Void = { _ in }
    /// Valeur du curseur actif avant le premier cran de cette session de réglage.
    public private(set) var origin: Double?
    public var fine = false
    public private(set) var connected = false

    /// Crans de molette pour descendre d'une ligne quand on choisit.
    public var stepsPerRow = 4
    public var fineFactor = 0.25

    /// Envoi d'une commande au plugin.
    @ObservationIgnored public var send: (PluginCommand) -> Void = { _ in }
    /// Geste de l'utilisateur sur l'appareil (le panneau s'affiche).
    @ObservationIgnored public var onActivity: () -> Void = {}

    @ObservationIgnored private var pendingSteps = 0.0
    @ObservationIgnored private var chooseAccumulator = 0

    public init(groups: [ParamGroup] = Catalog.develop) {
        self.groups = groups
        self.lastUsed = Array(repeating: 0, count: groups.count)
    }

    /// Remplace les panneaux (configuration modifiée).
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

    // MARK: État dérivé

    public var activeGroup: ParamGroup { groups[groupIndex] }
    public var activeParam: Param { effective(activeGroup.params[paramIndex]) }

    /// Les réglages locaux (masques) prennent les bornes données par Lightroom : pas et affichage suivent.
    public func effective(_ p: Param) -> Param {
        guard p.id.hasPrefix("local_"), let r = ranges[p.id], r.upperBound > r.lowerBound, p.max > p.min else { return p }
        let scale = (r.upperBound - r.lowerBound) / (p.max - p.min)
        let span = r.upperBound - r.lowerBound
        return Param(p.id, p.name, r.lowerBound, r.upperBound, step: p.step * scale, decimals: span <= 20 ? 2 : (span <= 200 ? p.decimals : 0))
    }
    public var inDevelop: Bool { module == "develop" }
    public var isChoosing: Bool { if case .choosing = mode { true } else { false } }

    /// Groupe montré par le panneau : celui qu'on parcourt, sinon l'actif.
    public var shownGroupIndex: Int {
        if case .choosing(let g, _) = mode { return g }
        return groupIndex
    }
    /// Ligne en surbrillance dans le groupe montré.
    public var shownParamIndex: Int {
        if case .choosing(_, let h) = mode { return h }
        return paramIndex
    }

    // MARK: Actions (appelées par Engine selon le profil)

    public func groupIndex(named label: String) -> Int? {
        groups.firstIndex { $0.label == label }
    }

    /// Touche de groupe enfoncée : on parcourt ce groupe à la molette.
    public func beginChoosing(_ g: Int) {
        flush()
        mode = .choosing(group: g, highlight: lastUsed[g])
        chooseAccumulator = 0
        requestValues(of: g)
        onActivity()
    }

    /// Touche de groupe relâchée : le curseur en surbrillance devient actif.
    public func endChoosing(_ g: Int) {
        guard case .choosing(let cg, let h) = mode, cg == g else { return }
        let changed = g != groupIndex || h != paramIndex
        groupIndex = g
        paramIndex = h
        lastUsed[g] = h
        mode = .adjusting
        if changed { origin = nil }
        pendingSteps = 0
        send(.get(activeParam.id))
        onActivity()
    }

    /// Survol à la souris (comme le « HoverAdjust » de TourBox) : la ligne sous le curseur
    /// devient le curseur réglé par la molette.
    public func hover(group g: Int, param i: Int) {
        guard inDevelop, !isChoosing, groups.indices.contains(g), groups[g].params.indices.contains(i) else { return }
        guard g != groupIndex || i != paramIndex else { return }
        flush()
        groupIndex = g
        paramIndex = i
        lastUsed[g] = i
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

    /// ESC : annule un choix en cours, sinon revient à la valeur d'avant.
    public func escape() {
        if isChoosing {
            mode = .adjusting
            onActivity()
        } else {
            restoreOrigin()
        }
    }

    // MARK: Touches par défaut (sans profil : tests et démo)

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

    /// Crans entiers de molette (voir WheelStepper).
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

    /// Valeur tapée au clavier pour le curseur actif (bornée à sa plage).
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

    /// Envoie les crans accumulés (appelé toutes les ~16 ms par l'app).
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
        case .pong, .error, .unknown, .presets, .curve, .check:
            break
        }
    }

    private func requestValues(of g: Int) {
        guard connected else { return }
        for p in groups[g].params { send(.get(p.id)) }
    }
}
