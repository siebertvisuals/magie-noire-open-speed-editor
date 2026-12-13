import Foundation
import Testing
import LightroomKit
import SpeedEditorKit
@testable import ToolboxCore

private final class Out {
    var sent: [PluginCommand] = []
    var shortcuts: [String] = []
    var scroll = 0
    var toasts: [String] = []
}

/// Moteur avec la configuration par défaut, Lightroom au premier plan, plugin en Développement.
private func lightroom() -> (Engine, Out) {
    let e = Engine()
    let o = Out()
    e.send = { o.sent.append($0) }
    e.postShortcut = { o.shortcuts.append($0.display) }
    e.postScroll = { o.scroll += $0 }
    e.toast = { o.toasts.append($0) }
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))
    o.sent.removeAll(); o.toasts.removeAll()
    return (e, o)
}

private func tap(_ e: Engine, _ k: Key, at t: TimeInterval) {
    e.keyDown(k, at: t)
    e.keyUp(k, at: t + 0.05)
}

// MARK: Actions et configuration

@Test func parsesActionsAndLabels() {
    #expect(ActionSpec("lr:rating 3")?.label == "3 étoiles")
    #expect(ActionSpec("key:⇧⌘C | Copier les réglages")?.label == "Copier les réglages")
    #expect(ActionSpec("key:⇧⌘C")?.action == .shortcut(Shortcut("⇧⌘C")!))
    #expect(Shortcut("⌥⇧⌘E")?.display == "⌥⇧⌘E")
    #expect(Shortcut("←")?.key == "←")
    #expect(ActionSpec("wheelhold:navigate")?.action.isHold == true)
    #expect(ActionSpec("n'importe quoi") == nil)
}

@Test func defaultConfigRoundTripsThroughJSON() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("st-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: url) }
    try Config.defaults.save(to: url)
    let back = try Config.load(from: url)
    #expect(back == Config.defaults)
    #expect(Config.defaults.problems().isEmpty)
}

@Test func reportsUnknownKeyNames() {
    var c = Config.defaults
    c.profiles[0].keys["CAM 10"] = KeyBinding(press: ActionSpec("panel"))
    #expect(c.problems() == ["Lightroom Classic : touche inconnue « CAM 10 »"])
}

// MARK: Types d'appui

@Test func tapWithoutDoubleFiresImmediately() {
    let (e, o) = lightroom()
    tap(e, .cam3, at: 0)
    #expect(o.sent == [.action("rating 3")])
}

@Test func doubleTapWaitsThenFiresDouble() {
    let (e, o) = lightroom()
    tap(e, .cam6, at: 0)
    #expect(o.sent.isEmpty) // CAM 6 a un double appui : on attend
    tap(e, .cam6, at: 0.15)
    #expect(o.sent == [.action("unflag")])
    e.tick(at: 1)
    #expect(o.sent == [.action("unflag")])
}

@Test func singleTapOfDoubleKeyFiresAfterDelay() {
    let (e, o) = lightroom()
    tap(e, .cam6, at: 0)
    e.tick(at: 0.2)
    #expect(o.sent.isEmpty)
    e.tick(at: 0.4)
    #expect(o.sent == [.action("pick")])
}

@Test func longPressFiresWhileHeld() {
    let (e, o) = lightroom()
    e.keyDown(.closeUp, at: 0)
    e.tick(at: 0.3)
    #expect(o.sent.isEmpty)
    e.tick(at: 0.5)
    #expect(o.sent == [.action("reset-all")])
    e.keyUp(.closeUp, at: 0.8)
    #expect(o.sent == [.action("reset-all")])
}

@Test func shortPressOfLongKeyIsATap() {
    let (e, o) = lightroom()
    tap(e, .closeUp, at: 0)
    #expect(o.sent == [.action("autotone")])
}

@Test func comboReplacesBothKeysOwnActions() {
    let (e, o) = lightroom()
    e.keyDown(.syncBin, at: 0)
    e.keyDown(.cam2, at: 0.1)
    e.keyUp(.cam2, at: 0.2)
    e.keyUp(.syncBin, at: 0.3)
    #expect(o.sent == [.action("label yellow")])
}

// MARK: Molette

@Test func wheelRolesFollowJogKeysAndHeldModifier() {
    let (e, o) = lightroom()
    #expect(e.wheelRole == .adjust)
    tap(e, .jog, at: 0)
    #expect(e.wheelRole == .navigate)
    e.wheel(16)
    #expect(o.sent == [.action("next"), .action("next")])
    tap(e, .scroll, at: 1)
    e.wheel(5)
    #expect(o.scroll == 5)
    tap(e, .shuttle, at: 2)
    o.sent.removeAll()

    // LIVE O/WR tenu : navigation le temps de l'appui seulement.
    e.keyDown(.liveOverwrite, at: 3)
    #expect(e.wheelRole == .navigate)
    e.wheel(-8)
    e.keyUp(.liveOverwrite, at: 3.5)
    #expect(e.wheelRole == .adjust)
    #expect(o.sent == [.action("previous")])
}

@Test func groupKeyPressedAgainCyclesThroughTheGroup() {
    let (e, _) = lightroom()
    var shown = false
    e.isPanelShown = { shown }
    tap(e, .trimIn, at: 0)               // panneau absent : ouvre le groupe sur son curseur
    let first = e.panel.paramIndex
    let n = e.panel.groups[e.panel.groupIndex].params.count
    shown = true
    for i in 1...n {                     // chaque appui : curseur suivant, puis on reboucle
        tap(e, .trimIn, at: Double(i))
        #expect(e.panel.paramIndex == (first + i) % n)
    }
}

@Test func groupKeysStillChooseThroughTheProfile() {
    let (e, o) = lightroom()
    e.keyDown(.trimOut, at: 0)
    e.wheel(8)
    e.keyUp(.trimOut, at: 0.5)
    #expect(e.panel.activeParam.id == "Vibrance")
    o.sent.removeAll()
    e.wheel(2)
    e.panel.flush()
    #expect(o.sent == [.add("Vibrance", 2)])
}

// MARK: Menu rapide

@Test func quickMenuBrowsesSkipsSeparatorsAndRuns() {
    let (e, o) = lightroom()
    tap(e, .cam9, at: 0)
    #expect(e.menu?.highlight == 0)
    e.wheel(4 * 4) // 4 lignes : saute le séparateur après la 4e entrée
    #expect(e.menu?.highlight == 5)
    e.wheel(-4)
    #expect(e.menu?.highlight == 3)
    tap(e, .cam9, at: 1)                // rappuyer : ligne suivante (saute le séparateur)
    #expect(e.menu?.highlight == 5)
    e.keyDown(.cam9, at: 2)             // rappuyer et tenir : valide la ligne affichée
    e.keyUp(.cam9, at: 2.6)
    #expect(e.menu == nil)
    #expect(o.shortcuts == ["⌘'"])
    #expect(o.sent.isEmpty) // le panneau ne bouge pas pendant le menu
}

@Test func escapeClosesQuickMenuWithoutRunning() {
    let (e, o) = lightroom()
    tap(e, .cam9, at: 0)
    tap(e, .escape, at: 0.5)
    #expect(e.menu == nil)
    #expect(o.shortcuts.isEmpty && o.sent.isEmpty)
}

// MARK: Profils et carte

@Test func profileFollowsFrontApp() {
    let (e, o) = lightroom()
    #expect(e.profile.name == "Lightroom Classic")
    e.frontAppChanged("com.apple.Safari")
    #expect(e.profile.name == "Global")
    #expect(o.toasts == ["Profil : Global"])
    #expect(e.wheelRole == .scroll)
    tap(e, .timeline, at: 0)
    #expect(o.shortcuts == ["→"])
}

@Test func nextProfileCyclesWithinTheApp() {
    var c = Config.defaults
    var second = c.profiles[0]
    second.name = "Lightroom · tri"
    c.profiles[0].keys["TRANS DUR"] = KeyBinding(press: ActionSpec("profile:next"))
    second.keys["TRANS DUR"] = KeyBinding(press: ActionSpec("profile:next"))
    c.profiles.insert(second, at: 1)
    let e = Engine(config: c)
    var toasts: [String] = []
    e.toast = { toasts.append($0) }
    e.frontAppChanged(Config.lightroomBundleID)
    tap(e, .transitionDuration, at: 0)
    #expect(e.profile.name == "Lightroom · tri")
    tap(e, .transitionDuration, at: 1)
    #expect(e.profile.name == "Lightroom Classic")
}

@Test func keyMapShowsWhileHeld() {
    let (e, _) = lightroom()
    e.keyDown(.fullView, at: 0)
    #expect(e.keyMapVisible)
    e.keyUp(.fullView, at: 1)
    #expect(!e.keyMapVisible)
    #expect(e.describe(.cam6).main == "Retenir")
    #expect(e.describe(.cam6).extra == "×2 Sans marquage")
    #expect(e.describe(.syncBin).extra == "+ 7 combinaisons")
}

// MARK: Macros

@Test func macroPlaysStepsWithPausesAndCanBeCancelled() {
    var c = Config.defaults
    c.macros["copier-coller"] = ["key:⌘C", "wait:200", "text:ok", "lr:pick", "macro:fin"]
    c.macros["fin"] = ["key:⌘V"]
    c.profiles[0].keys["CAM 1"] = KeyBinding(press: ActionSpec("macro:copier-coller"))
    let e = Engine(config: c)
    var log: [String] = []
    var pending: [(TimeInterval, () -> Void)] = []
    e.postShortcut = { log.append("key \($0.display)") }
    e.typeText = { log.append("text \($0)") }
    e.send = { log.append("send \($0.line)") }
    e.schedule = { d, f in pending.append((d, f)) }
    e.frontAppChanged(Config.lightroomBundleID)

    e.keyDown(.cam1, at: 0); e.keyUp(.cam1, at: 0.05)
    #expect(log == ["key ⌘C"])
    func step() { let n = pending.removeFirst(); n.1() }
    step(); #expect(log == ["key ⌘C"]) // l'étape « wait » ne fait rien…
    #expect(pending[0].0 == 0.2)       // …mais l'étape suivante attend la pause demandée
    step(); #expect(log == ["key ⌘C", "text ok"])
    step(); step()
    #expect(log == ["key ⌘C", "text ok", "send do pick", "key ⌘V"])
    #expect(pending.isEmpty)

    // Une macro relancée abandonne la précédente.
    log.removeAll()
    e.runMacro("copier-coller")
    e.runMacro("fin")
    #expect(log == ["key ⌘C", "key ⌘V"])
    while !pending.isEmpty { step() }
    #expect(log == ["key ⌘C", "key ⌘V"])
}

@Test func configFlagsBrokenMacroSteps() {
    var c = Config.defaults
    c.macros["a"] = ["key:⌘C", "bidon", "macro:inconnue"]
    #expect(c.problems().sorted() == ["Macro a : macro inconnue « inconnue »", "Macro a : étape illisible « bidon »"].sorted())
}

@Test func oldConfigWithoutMacrosStillLoads() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("st-old-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: url) }
    var c = Config.defaults; c.macros = [:]
    try c.save(to: url)
    var json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    json["macros"] = nil
    try JSONSerialization.data(withJSONObject: json).write(to: url)
    #expect(try Config.load(from: url).macros.isEmpty)
}

@Test func suspendedEngineOnlyReportsKeys() {
    let (e, o) = lightroom()
    var seen: [Key] = []
    e.onSuspendedKey = { seen.append($0) }
    e.suspended = true
    tap(e, .cam3, at: 0)
    e.wheel(5)
    #expect(seen == [.cam3])
    #expect(o.sent.isEmpty && o.scroll == 0)
    e.suspended = false
    tap(e, .cam3, at: 1)
    #expect(o.sent == [.action("rating 3")])
}

// MARK: Préréglages

private func lightroomWithPresets(preview: Bool) -> (Engine, Out) {
    var c = Config.defaults
    c.presetPreview = preview
    let e = Engine(config: c)
    let o = Out()
    e.send = { o.sent.append($0) }
    e.toast = { o.toasts.append($0) }
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))
    o.sent.removeAll(); o.toasts.removeAll()
    tap(e, .dissolve, at: 0)
    e.receive(.presets(["Vif", "Noir et blanc", "Doux"]))
    o.sent.removeAll()
    return (e, o)
}

@Test func presetBrowserOnlyBrowsesUntilTheApplyKey() {
    let (e, o) = lightroomWithPresets(preview: false)
    #expect(e.presets?.rows == ["Réglages actuels", "Vif", "Noir et blanc", "Doux"])
    #expect(e.presets?.applyKey == .smoothCut)
    e.wheel(4)                          // 2 crans par ligne : deux lignes
    #expect(e.presets?.highlight == 2)
    e.wheel(-2); e.wheel(100)           // butée en bas
    #expect(e.presets?.highlight == 3)
    e.wheel(-2)
    #expect(o.sent.isEmpty)             // parcourir n'applique rien

    tap(e, .smoothCut, at: 1)
    #expect(e.presets == nil)
    #expect(o.sent == [.presetApply(2)])
    #expect(o.toasts.last == "Préréglage : Noir et blanc")
}

@Test func presetBrowserClosesWithoutApplying() {
    let (e, o) = lightroomWithPresets(preview: false)
    e.wheel(2)
    tap(e, .dissolve, at: 1)            // la touche d'ouverture passe à la ligne suivante
    #expect(e.presets != nil && o.sent.isEmpty)
    tap(e, .escape, at: 3)
    #expect(e.presets == nil && o.sent.isEmpty)
}

@Test func presetApplyOnCurrentSettingsDoesNothing() {
    let (e, o) = lightroomWithPresets(preview: false)
    tap(e, .smoothCut, at: 1)
    #expect(e.presets == nil && o.sent.isEmpty)
}

@Test func presetPreviewIsOneUndoableStepAtATime() {
    let (e, o) = lightroomWithPresets(preview: true)
    var undos = 0
    e.undoLightroomEdit = { undos += 1; $0() }
    e.wheel(4)
    #expect(o.sent == [.presetPreview(2)])
    e.wheel(-2)                          // plugin pas encore répondu : rien d'autre n'est envoyé
    #expect(o.sent == [.presetPreview(2)] && undos == 0)
    e.receive(.previewDone(2))           // l'aperçu 2 est en place : on le défait, puis le 1 s'applique
    #expect(undos == 1)
    #expect(o.sent.last == .presetPreview(1))
    e.receive(.previewDone(1))
    tap(e, .smoothCut, at: 1)            // appliquer = garder l'aperçu, étendu aux autres photos
    #expect(o.sent.last == .presetCommit(1) && undos == 1)
}

@Test func presetPreviewIsUndoneOnClose() {
    let (e, o) = lightroomWithPresets(preview: true)
    var undos = 0
    e.undoLightroomEdit = { undos += 1; $0() }
    e.wheel(2)
    e.receive(.previewDone(1))
    o.sent.removeAll()
    tap(e, .escape, at: 3)               // fermer = défaire l'aperçu, rien n'est validé
    #expect(undos == 1 && o.sent.isEmpty)
}

@Test func presetPreviewClosedBeforeTheAnswerIsUndoneWhenItArrives() {
    let (e, o) = lightroomWithPresets(preview: true)
    var undos = 0
    e.undoLightroomEdit = { undos += 1; $0() }
    e.wheel(2)
    tap(e, .escape, at: 3)
    #expect(undos == 0)
    e.receive(.previewDone(1))
    #expect(undos == 1 && o.sent == [.presetPreview(1)])
}

@Test func presetBrowserNeedsDevelopModule() {
    let (e, o) = lightroom()
    e.receive(.module("library"))
    tap(e, .dissolve, at: 0)
    #expect(e.presets == nil)
    #expect(o.sent.isEmpty)
    #expect(o.toasts.last == "Préréglages : passez en Développement")
}

@Test func presetsLineParsing() {
    #expect(PluginMessage(line: "presets\tA · Un\tB deux") == .presets(["A · Un", "B deux"]))
    #expect(PluginMessage(line: "presets") == .presets([]))
}

@Test func addingMissingDefaultsKeepsUserChoices() {
    var mine = Config.defaults
    mine.profiles[0].keys["DIS"] = nil
    mine.profiles[0].keys["CAM 3"] = KeyBinding(press: ActionSpec("lr:reject"))
    mine.profiles[0].combos.removeAll()
    let (merged, added) = mine.addingMissingDefaults()
    #expect(added == 1 + Config.defaults.profiles[0].combos.count)
    #expect(merged.profiles[0].keys["DIS"]?.press?.action == .presets)
    #expect(merged.profiles[0].keys["CAM 3"]?.press?.action == .lightroom("reject"))
    #expect(merged.addingMissingDefaults().added == 0)
}

@Test func everyCatalogGroupOpensFromItsDefaultKey() {
    let (e, o) = lightroom()
    for g in Catalog.develop {
        o.sent.removeAll()
        e.keyDown(g.key, at: 0)
        #expect(e.panel.isChoosing, "\(g.label) : \(g.key.label) n'ouvre pas le groupe")
        #expect(o.sent == g.params.map { .get($0.id) })
        e.keyUp(g.key, at: 0.2)
        #expect(!e.panel.isChoosing)
        #expect(e.panel.activeGroup.label == g.label)
    }
}

@Test func customPanelsReplaceTheDefaultGroups() throws {
    var config = Config.defaults
    #expect(config.panels == nil)
    #expect(config.groups == Catalog.develop)
    var panels = config.effectivePanels
    panels.append(PanelDef(label: "Mon panneau", params: [ParamDef(Param("Exposure2012", "Exposition", -5, 5, step: 0.05, decimals: 2))]))
    config.panels = panels
    let data = try JSONEncoder().encode(config)
    let back = try JSONDecoder().decode(Config.self, from: data)
    #expect(back.panels?.count == Catalog.develop.count + 1)
    let engine = Engine(config: back)
    #expect(engine.panel.groups.last?.label == "Mon panneau")
    #expect(engine.panel.groupIndex(named: "Mon panneau") == Catalog.develop.count)
}

@Test func hoveringAPresetRowHighlightsItAndPreviewsOnlyWhenEnabled() {
    let (e, o) = lightroomWithPresets(preview: false)
    e.hoverPreset(2)
    #expect(e.presets?.highlight == 2)
    #expect(o.sent.isEmpty)
    e.hoverPreset(99)
    #expect(e.presets?.highlight == 2)

    let (p, op) = lightroomWithPresets(preview: true)
    p.hoverPreset(3)
    #expect(p.presets?.highlight == 3)
    #expect(op.sent == [.presetPreview(3)])
}

@Test func cropComboWhileHoldingTheCropPanel() {
    let (e, o) = lightroom()
    e.keyDown(.transition, at: 0)
    e.keyDown(.cam1, at: 0.1)
    e.keyUp(.cam1, at: 0.2)
    e.keyUp(.transition, at: 0.3)
    #expect(o.sent.contains(.action("rotate left")))
    #expect(e.comboHints(forGroup: "Recadrage").map(\.key) == ["CAM 1", "CAM 2", "CAM 3", "CAM 4", "CAM 5", "CAM 6", "CAM 7"])
    #expect(e.config.macros["crop-swap"]?.last == "key:X")
}

@Test func cropFormatMenuAndHslGroupsExist() {
    let (e, _) = lightroom()
    #expect(e.profile.menus["crop"]?.first == "lr:crop-ratio original | Format d'origine")
    #expect(e.panel.groups.map(\.label).suffix(3) == ["Teinte", "Saturation", "Luminance"])
    #expect(e.panel.groups.last?.params.count == 8)
    #expect(ActionSpec("lr:crop-ratio 4:5")?.action.label == "Recadrer en 4 × 5")
}


// MARK: Courbe des tonalités

@Test func curveEditorMovesSelectsAddsAndCancels() {
    let (e, o) = lightroom()
    e.openCurve(opener: .transitionDuration)
    #expect(e.curve?.loading == true)
    #expect(o.sent == [.curveGet("rgb")])
    e.receive(.curve("rgb", [CurvePoint(0, 0), CurvePoint(255, 255)]))
    #expect(e.curve?.loading == false)

    // Ajouter un point au milieu : il devient le point choisi.
    tap(e, .cam7, at: 1)
    #expect(e.curve?.points.count == 3)
    #expect(e.curve?.selected == 1)
    #expect(e.curve?.points[1].x == 128)

    // SHTL = hauteur du point.
    e.wheel(10)
    #expect(e.curve?.points[1].y == 138)
    o.sent.removeAll()
    e.tick(at: 10)
    #expect(o.sent.last == .curveSet("rgb", e.curve!.points))

    // ESC rétablit la courbe d'origine et ferme.
    o.sent.removeAll()
    tap(e, .escape, at: 11)
    #expect(e.curve == nil)
    #expect(o.sent == [.curveSet("rgb", [CurvePoint(0, 0), CurvePoint(255, 255)])])
}

@Test func curveKeysDoNotRateWhileOpenAndEndpointsStay() {
    let (e, o) = lightroom()
    e.openCurve(opener: .transitionDuration)
    e.receive(.curve("rgb", [CurvePoint(0, 0), CurvePoint(255, 255)]))
    o.sent.removeAll()
    tap(e, .cam5, at: 1)             // pas de note pendant la courbe
    tap(e, .cam8, at: 2)             // on ne retire pas une extrémité
    #expect(e.curve?.points.count == 2)
    #expect(o.sent.isEmpty)
    tap(e, .cam2, at: 3)             // canal rouge
    #expect(o.sent == [.curveGet("red")])
    tap(e, .transitionDuration, at: 4)
    #expect(e.curve == nil)
}

@Test func curveMessagesRoundTrip() {
    #expect(PluginMessage(line: "curve rgb 0,0;64,50;255,255") == .curve("rgb", [CurvePoint(0, 0), CurvePoint(64, 50), CurvePoint(255, 255)]))
    #expect(PluginCommand.curveSet("red", [CurvePoint(0, 0), CurvePoint(128.5, 140)]).line == "curve-set red 0,0;128.5,140")
    let mid = CurveMath.value([CurvePoint(0, 0), CurvePoint(255, 255)], at: 128)
    #expect(abs(mid - 128) < 0.5)
}

// MARK: Roues d'étalonnage

@Test func gradeWheelsRouteTheWheelToHueSaturationAndLuminance() {
    let (e, o) = lightroom()
    e.keyDown(.snap, at: 0)
    e.keyDown(.cam1, at: 0.1)
    e.keyUp(.cam1, at: 0.2)
    e.keyUp(.snap, at: 0.3)
    #expect(e.grade != nil)
    #expect(o.sent.contains(.get("ColorGradeGlobalLum")) && o.sent.contains(.get("ColorGradeShadowLum")))

    tap(e, .cam3, at: 1)                         // roue des hautes lumières
    #expect(e.grade?.selected == 2)
    o.sent.removeAll()
    e.wheel(3)                                   // SHTL : teinte, 2° par cran
    e.tick(at: 2)
    #expect(o.sent == [.add("SplitToningHighlightHue", 6)])

    o.sent.removeAll()
    tap(e, .cut, at: 3)                          // réinitialise la roue
    #expect(o.sent == [.reset("SplitToningHighlightHue"), .reset("SplitToningHighlightSaturation"), .reset("ColorGradeHighlightLum")])

    tap(e, .cam5, at: 4)                         // aucune note pendant l'étalonnage
    #expect(!o.sent.contains(.action("rating 5")))
    tap(e, .stopPlay, at: 5)
    #expect(e.grade == nil)
}

@Test func clickingAGradeWheelPlacesTheDotAndSelectsTheWheel() {
    let (e, o) = lightroom()
    e.keyDown(.snap, at: 0)
    e.keyDown(.cam1, at: 0.1)
    e.keyUp(.cam1, at: 0.2)
    e.keyUp(.snap, at: 0.3)
    o.sent.removeAll()
    e.placeWheel(0, dx: 0, dy: 28, radius: 56)   // en bas, à mi-rayon : teinte 90°, saturation 50
    #expect(e.grade?.selected == 0)
    #expect(o.sent == [.set("SplitToningShadowHue", 90), .set("SplitToningShadowSaturation", 50)])
    #expect(e.panel.values["SplitToningShadowHue"] == 90)
}

// MARK: Panneau selon l'outil

@Test func panelFollowsTheLightroomTool() {
    let (e, o) = lightroom()
    var shown = 0
    e.onPanelActivity = { shown += 1 }
    e.receive(.tool("masking"))
    #expect(e.panel.groups.first?.params.first?.id == "local_Exposure")
    #expect(e.panelPinned)
    #expect(shown >= 1)
    // Les mêmes touches de groupe ouvrent les réglages locaux.
    e.keyDown(.trimIn, at: 0)
    #expect(o.sent.contains(.get("local_Exposure")))
    e.keyUp(.trimIn, at: 0.5)

    e.receive(.tool("crop"))
    #expect(e.panel.groups.map(\.label) == ["Recadrage"])

    e.receive(.tool("loupe"))
    #expect(e.panel.groups == Catalog.develop)
    #expect(!e.panelPinned)
}

@Test func localRangesScaleStepsAndDisplay() {
    let c = ToolboxController(groups: Catalog.masking)
    c.receive(.range("local_Exposure", -4, 4))
    let p = c.effective(Catalog.masking[0].params[0])
    #expect(p.min == -4 && p.max == 4)
    #expect(abs(p.step - 0.04) < 1e-9)
    #expect(PluginMessage(line: "range local_Contrast -100 100") == .range("local_Contrast", -100, 100))
    #expect(PluginMessage(line: "tool masking") == .tool("masking"))
}

// MARK: Dispositions et couches par module

@Test func sortAndEditLayersFollowTheLightroomModule() throws {
    let c = Config.defaults.applying(.sortAndEdit)
    #expect(c.problems().isEmpty)
    #expect(c.profiles.map(\.name).contains("Global"))
    let e = Engine(config: c)
    let o = Out()
    e.send = { o.sent.append($0) }
    e.postShortcut = { o.shortcuts.append($0.display) }
    e.toast = { o.toasts.append($0) }
    e.panel.connectionChanged(true)
    e.frontAppChanged(Config.lightroomBundleID)

    e.panel.receive(.module("library"))
    #expect(e.profile.name == "Tri et retouche · Bibliothèque")
    #expect(e.wheelRole == .navigate)
    tap(e, .cam2, at: 0)
    #expect(o.sent.last == .action("rating 2"))
    tap(e, .videoOnly, at: 1)
    #expect(o.sent.last == .action("rating 5"))
    tap(e, .cam4, at: 2)
    #expect(o.sent.last == .action("reject"))
    tap(e, .transition, at: 3)
    #expect(o.shortcuts.last == "E")
    tap(e, .stopPlay, at: 4)
    #expect(o.sent.last == .action("next"))

    // Pouce tenu : les couleurs, aux places des étoiles.
    e.keyDown(.stopPlay, at: 5)
    e.keyDown(.cam1, at: 5.1); e.keyUp(.cam1, at: 5.15)
    #expect(o.sent.last == .action("label red"))
    e.keyUp(.stopPlay, at: 5.2)
    #expect(o.sent.last == .action("label red"))   // le pouce seul ne passe pas à la suivante après une combinaison

    e.panel.receive(.module("develop"))
    #expect(e.profile.name == "Tri et retouche · Développement")
    #expect(e.wheelRole == .adjust)
    o.sent.removeAll(); o.shortcuts.removeAll()
    tap(e, .cam1, at: 10)
    e.tick(at: 11)
    #expect(o.shortcuts.last == "⌘Z")           // la même touche, une autre fonction
    e.keyDown(.cam4, at: 12)                     // CAM 4 = panneau Lumière
    #expect(e.panel.isChoosing)
    e.keyUp(.cam4, at: 12.5)

    // Hors des modules prévus, on garde une disposition de Lightroom.
    e.panel.receive(.module("map"))
    #expect(e.profile.apps.contains(Config.lightroomBundleID))
}

@Test func layoutRoundTripAndClassicRestore() throws {
    var c = Config.defaults.applying(.sortAndEdit)
    let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
    #expect(back.profiles.first?.modules == ["library"])
    c = c.applying(.classic)
    #expect(c.profiles.filter { $0.apps.contains(Config.lightroomBundleID) }.map(\.name) == ["Lightroom Classic"])
    #expect(c.profiles.last?.name == "Global")
    // Une ancienne configuration (sans « modules ») se lit toujours.
    let old = #"{"name":"X","apps":[],"panel":false,"wheel":"scroll","keys":{},"combos":[],"menus":{}}"#
    #expect(try JSONDecoder().decode(Profile.self, from: Data(old.utf8)).modules.isEmpty)
}

@Test func everyLayoutBindingIsReadable() {
    for layout in LightroomLayout.allCases {
        for p in layout.profiles {
            let names = Set(Key.allCases.map(\.label))
            #expect(p.keys.keys.allSatisfy(names.contains))
        }
    }
}

@Test func developLayerSortsWithTheThumbHeld() {
    let c = Config.defaults.applying(.sortAndEdit)
    let e = Engine(config: c)
    let o = Out()
    e.send = { o.sent.append($0) }
    e.postShortcut = { o.shortcuts.append($0.display) }
    e.toast = { o.toasts.append($0) }
    e.panel.connectionChanged(true)
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.receive(.module("develop"))
    o.sent.removeAll()

    e.keyDown(.stopPlay, at: 0)
    e.keyDown(.cam3, at: 0.1); e.keyUp(.cam3, at: 0.15)
    #expect(o.sent.last == .action("rating 3"))
    e.keyDown(.cam6, at: 0.2); e.keyUp(.cam6, at: 0.25)
    #expect(o.sent.last == .action("pick"))
    e.keyUp(.stopPlay, at: 0.3)
    e.tick(at: 1)
    #expect(!o.sent.contains(.action("next")))    // tenir le pouce seul, sans toucher : rien d'autre

    tap(e, .closeUp, at: 2)
    #expect(o.sent.last == .action("tool loupe"))
    tap(e, .stopPlay, at: 3)
    #expect(o.sent.last == .action("next"))
    tap(e, .liveOverwrite, at: 4)                // LIVE O/WR = précision (tenir) en Développement
    #expect(e.panel.fine == false)
}

@Test func autoAdvanceMovesOnAfterRatingAndFlag() {
    var c = Config.defaults.applying(.sortAndEdit)
    c.autoAdvance = true
    let e = Engine(config: c)
    let o = Out()
    e.send = { o.sent.append($0) }
    e.postShortcut = { o.shortcuts.append($0.display) }
    e.toast = { o.toasts.append($0) }
    e.panel.connectionChanged(true)
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.receive(.module("library"))
    o.sent.removeAll()
    tap(e, .cam6, at: 0)
    #expect(o.sent == [.action("pick"), .action("next")])
    o.sent.removeAll()
    tap(e, .slipSource, at: 1)                   // une couleur n'avance pas
    #expect(o.sent.isEmpty)                      // (SLIP SRC est libre en Bibliothèque)
    tap(e, .cut, at: 2)                          // CUT coupe l'avance auto
    #expect(e.config.autoAdvance == false)
    o.sent.removeAll()
    tap(e, .cam6, at: 3)
    #expect(o.sent == [.action("pick")])
}

// MARK: Saisie numérique, LED, mini-HUD, vérification

private func developEngine() -> (Engine, Out) {
    let e = Engine(config: Config.defaults.applying(.sortAndEdit))
    let o = Out()
    e.send = { o.sent.append($0) }
    e.postShortcut = { o.shortcuts.append($0.display) }
    e.toast = { o.toasts.append($0) }
    e.panel.connectionChanged(true)
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.receive(.module("develop"))
    return (e, o)
}

@Test func typedValueIsClampedAndSent() {
    let (e, o) = developEngine()
    e.panel.receive(.value("Exposure2012", 0.5))
    tap(e, .dissolve, at: 0)                       // DIS = saisir une valeur
    #expect(e.valueEntry?.id == "Exposure2012")
    #expect(e.valueEntry?.current == 0.5)
    #expect(!e.submitValue("abc"))
    #expect(e.valueEntry != nil)                   // texte invalide : la saisie reste ouverte
    #expect(e.submitValue("1,5"))
    #expect(o.sent.last == .set("Exposure2012", 1.5))
    #expect(e.valueEntry == nil)

    tap(e, .dissolve, at: 1)
    #expect(e.submitValue("9"))
    #expect(o.sent.last == .set("Exposure2012", 5))   // borné à la plage
    tap(e, .dissolve, at: 2)
    tap(e, .escape, at: 3)                         // ESC ferme sans rien envoyer
    #expect(e.valueEntry == nil)
    #expect(o.sent.last == .set("Exposure2012", 5))
}

@Test func ledsFollowHeldKeysShiftAndAutoAdvance() {
    let (e, _) = developEngine()
    #expect(e.activeLEDs().isEmpty)
    e.keyDown(.cam4, at: 0)                        // panneau tenu
    #expect(e.activeLEDs() == [.cam4])
    e.keyUp(.cam4, at: 0.5)
    e.keyDown(.stopPlay, at: 1)                    // pouce tenu : la couche tri s'allume
    let leds = e.activeLEDs()
    #expect(leds.contains(.cam1) && leds.contains(.videoOnly) && leds.contains(.liveOverwrite))
    #expect(!leds.contains(.stopPlay))             // STOP/PLAY n'a pas de LED
    e.keyUp(.stopPlay, at: 1.2)
    #expect(e.activeLEDs().isEmpty)
    tap(e, .cut, at: 2)                            // CUT allume l'avance auto
    #expect(e.activeLEDs() == [.cut])
}

@Test func miniHudShowsTheShiftedLayer() {
    let (e, _) = developEngine()
    #expect(e.hudLabel(.cam1).text == "Annuler")
    #expect(!e.shiftIsLayer)
    e.keyDown(.stopPlay, at: 0)
    #expect(e.shiftIsLayer)
    #expect(e.hudLabel(.cam1).text == "1 étoile")
    #expect(e.hudLabel(.cam1).dimmed == false)
    #expect(e.hudLabel(.rippleDelete).dimmed)       // sans rôle dans la couche tri
    e.keyUp(.stopPlay, at: 0.2)
    #expect(e.hudLabel(.cam1).text == "Annuler")
    e.keyDown(.transition, at: 1)                   // TRANS est un groupe : pas une couche
    #expect(!e.shiftIsLayer)
}

@Test func checkMessageRoundTrip() {
    #expect(PluginMessage(line: "check 58 6 Foo,Bar") == .check(found: 58, untested: 6, missing: ["Foo", "Bar"]))
    #expect(PluginMessage(line: "check 64 0 -") == .check(found: 64, untested: 0, missing: []))
    #expect(PluginCommand.check(["A", "B"]).line == "check A,B")
}

@Test func keyMapIsInertAndShowsTheShiftedLayer() {
    let (e, o) = developEngine()
    o.sent.removeAll(); o.shortcuts.removeAll()
    e.keyDown(.fullView, at: 0)                     // la carte s'affiche
    #expect(e.keyMapVisible)
    e.keyDown(.cam1, at: 0.1); e.keyUp(.cam1, at: 0.15)
    e.keyDown(.cam4, at: 0.2); e.keyUp(.cam4, at: 0.4)
    #expect(o.shortcuts.isEmpty && !e.panel.isChoosing)   // rien n'agit
    e.wheel(5)
    #expect(o.sent.isEmpty)

    e.keyDown(.stopPlay, at: 1)                     // le pouce change la carte, sans rien envoyer
    #expect(e.shiftKey == .stopPlay)
    #expect(e.hudLabel(.cam1).text == "1 étoile")
    e.keyDown(.cam3, at: 1.1); e.keyUp(.cam3, at: 1.15)
    e.keyUp(.stopPlay, at: 1.3)
    #expect(o.sent.isEmpty)
    #expect(e.shiftKey == nil)

    e.keyUp(.fullView, at: 2)                       // la carte se ferme
    #expect(!e.keyMapVisible)
    tap(e, .cam1, at: 3)
    e.tick(at: 4)
    #expect(o.shortcuts.last == "⌘Z")               // les touches agissent de nouveau
}

@Suite struct ProfileBundleTests {
    @Test func exportImportRoundTripRenamesAndKeepsMacros() throws {
        let cfg = Config.defaults.applying(.sortAndEdit)
        let dev = try #require(cfg.profiles.firstIndex { $0.name.hasSuffix("Développement") })
        let data = try cfg.exportBundle(profiles: [dev]).encoded()
        let bundle = try ProfileBundle.decode(data)
        #expect(bundle.profiles.count == 1)
        #expect(bundle.macros["crop-swap"] != nil)
        var other = cfg
        other.macros = [:]
        let merged = other.importing(bundle)
        #expect(merged.profiles.count == cfg.profiles.count + 1)
        #expect(merged.profiles.last?.name.hasSuffix("(2)") == true)
        #expect(merged.macros["crop-swap"] != nil)
    }

    @Test func rejectsForeignFiles() {
        #expect(throws: ProfileBundle.ImportError.notABundle) { try ProfileBundle.decode(Data("{}".utf8)) }
    }
}

@Suite struct GradeMouseTests {
    @Test func hueSatFollowsThePointAroundTheWheel() {
        let r = 56.0
        #expect(Engine.GradeEditor.hueSat(dx: 28, dy: 0, radius: r) == (0, 50))
        #expect(Engine.GradeEditor.hueSat(dx: 0, dy: 56, radius: r) == (90, 100))
        #expect(Engine.GradeEditor.hueSat(dx: -200, dy: 0, radius: r) == (180, 100))
        #expect(Engine.GradeEditor.hueSat(dx: 0, dy: -28, radius: r) == (270, 50))
        #expect(Engine.GradeEditor.hueSat(dx: 0, dy: 0, radius: r).sat == 0)
    }
}

// MARK: Veille

@Test func sleepsOnlyWhenNoAppWithAProfileIsOpen() {
    var c = Config.defaults.applying(.sortAndEdit)
    c.sleepWhenIdle = true
    let e = Engine(config: c)
    let o = Out()
    e.send = { o.sent.append($0) }
    e.postShortcut = { o.shortcuts.append($0.display) }
    e.toast = { o.toasts.append($0) }
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))

    // Lightroom ouvert mais derrière une autre app : on reste éveillé.
    e.setRunningApps([Config.lightroomBundleID, "com.apple.Safari"])
    e.frontAppChanged("com.apple.Safari")
    #expect(!e.asleep)

    // Plus aucune app à profil : veille complète.
    e.setRunningApps(["com.apple.Safari"])
    #expect(e.asleep)
    o.sent.removeAll(); o.toasts.removeAll()
    tap(e, .cam1, at: 0)
    e.wheel(3)
    #expect(o.sent.isEmpty && o.shortcuts.isEmpty && o.toasts.isEmpty)
    #expect(e.activeLEDs().isEmpty)

    e.setRunningApps(["com.apple.Safari", Config.lightroomBundleID])
    #expect(!e.asleep)

    // Une app qui garde l'appareil éveillé sans profil (Resolve).
    e.keepAwakeApps = ["com.blackmagic-design.DaVinciResolve"]
    e.setRunningApps(["com.blackmagic-design.DaVinciResolve"])
    #expect(!e.asleep)
}

@Test func neverSleepsWhenTheOptionIsOff() {
    let e = Engine(config: .defaults)
    e.setRunningApps(["com.apple.Safari"])
    #expect(!e.asleep)
}

// MARK: Favoris, composition, calibrage

@Test func favoritesCanBeToggledAndBrowsedAlone() {
    var c = Config.defaults.applying(.sortAndEdit)
    c.presetPreview = true
    let e = Engine(config: c)
    let o = Out()
    e.send = { o.sent.append($0) }
    e.toast = { o.toasts.append($0) }
    var saved: [String] = []
    e.onFavoritesChange = { saved = $0 }
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))

    e.openPresets(opener: .markIn)
    e.receive(.presets(["A · Vif", "A · Doux", "B · Noir"]))
    e.wheel(4)                                  // 2e préréglage
    e.receive(.previewDone(2))
    tap(e, .dissolve, at: 0)                     // DIS : favori
    #expect(saved == ["A · Doux"])
    e.closePresets(keep: false)

    e.openPresets(opener: .markIn, onlyFavorites: true)
    e.receive(.presets(["A · Vif", "A · Doux", "B · Noir"]))
    #expect(e.presets?.rows == ["Réglages actuels", "A · Doux"])
    o.sent.removeAll()
    e.wheel(2)
    #expect(o.sent == [.presetPreview(2)])      // numéro dans la liste de Lightroom, pas dans les favoris
}

@Test func composeModeMovesTheCropFrame() {
    let e = Engine(config: Config.defaults.applying(.sortAndEdit))
    let o = Out()
    e.send = { o.sent.append($0) }
    e.toast = { o.toasts.append($0) }
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))
    for (id, v) in [("CropLeft", 0.1), ("CropRight", 0.9), ("CropTop", 0.1), ("CropBottom", 0.9), ("CropAngle", 0.0)] {
        e.panel.receive(.value(id, v))
    }
    e.openCompose(opener: .cam8)
    #expect(e.compose != nil)
    #expect(o.sent.contains(.action("tool crop")))

    // Zoom : la molette vers la droite resserre le cadre autour de son centre.
    tap(e, .cam4, at: 0)
    e.wheel(5)
    let f = e.composeFrame
    #expect(f.r - f.l < 0.8 && abs((f.l + f.r) / 2 - 0.5) < 0.001)

    // Déplacement : le cadre glisse sans sortir de la photo.
    tap(e, .cam3, at: 1)
    e.wheel(500)
    #expect(e.composeFrame.r <= 1.0 + 1e-9)

    // ESC : le cadre d'origine revient.
    tap(e, .escape, at: 2)
    #expect(e.compose == nil)
    #expect(o.sent.contains(.set("CropLeft", 0.1)))
}

@Test func calibrationGroupAndNewActionsExist() {
    #expect(Catalog.develop.contains { $0.label == "Calibrage" && $0.params.count == 7 })
    #expect(ActionSpec("compose")?.action == .compose)
    #expect(ActionSpec("presets:fav")?.action == .presetsFavorites)
}

// MARK: Bibliothèque d'actions

@Test func newActionsParseAndRoundTrip() {
    for t in ["param:Exposure2012", "lrmenu:Photo>Rotation>Pivoter à gauche", "applypreset:Mes presets · Vif"] {
        let spec = ActionSpec(t)
        #expect(spec != nil && spec?.text == t, "\(t)")
    }
    #expect(ActionSpec("param:Exposure2012")?.label == "Curseur : Exposition")
    #expect(ActionSpec("lrmenu:Photo>Rotation>Pivoter à gauche")?.label == "Pivoter à gauche")
    #expect(PluginCommand.presetNamed("A · B").line == "preset-name A · B")
    #expect(PluginMessage(line: "presetnames\tA · B\tC · D") == .presetNames(["A · B", "C · D"]))
}

@Test func paramActionPinsAnySliderEvenOutsideTheGroups() {
    let e = Engine(config: Config.defaults.applying(.sortAndEdit))
    let o = Out()
    e.send = { o.sent.append($0) }
    e.toast = { o.toasts.append($0) }
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))
    o.sent.removeAll()

    // Dans un groupe existant : on s'y place.
    e.run(ActionSpec("param:Contrast2012")!, key: .cam1)
    #expect(e.panel.activeParam.id == "Contrast2012")
    #expect(o.sent.last == .get("Contrast2012"))

    // Hors des groupes : groupe provisoire « Curseur ».
    e.run(ActionSpec("param:GrainSize")!, key: .cam1)
    #expect(e.panel.activeParam.id == "GrainSize" && e.panel.activeGroup.label == "Curseur")
    e.run(ActionSpec("param:PerspectiveRotate")!, key: .cam1)
    #expect(e.panel.activeParam.id == "PerspectiveRotate")
    #expect(e.panel.groups.filter { $0.label == "Curseur" }.count == 1)
}

@Test func menuAndPresetActionsGoThroughTheirHooks() {
    let e = Engine(config: Config.defaults)
    let o = Out()
    e.send = { o.sent.append($0) }
    e.toast = { o.toasts.append($0) }
    var clicked: [String] = []
    e.runLightroomMenu = { clicked.append($0); return $0.hasPrefix("Photo") }
    e.run(ActionSpec("lrmenu:Photo>Rotation>Pivoter à gauche")!, key: .cam1)
    #expect(clicked == ["Photo>Rotation>Pivoter à gauche"] && o.toasts.isEmpty)
    e.run(ActionSpec("lrmenu:Fichier>Nope")!, key: .cam1)
    #expect(o.toasts.last == "Commande introuvable : Nope")
    e.run(ActionSpec("applypreset:Dossier · Vif")!, key: .cam1)
    #expect(o.sent.last == .presetNamed("Dossier · Vif"))
}

// MARK: Panneau de développement complet

@Test func fullPanelListsEveryDevelopSliderInLightroomOrder() {
    let sections = Catalog.lightroomOrder
    #expect(sections.map(\.0).first == "Base" && sections.map(\.0).last == "Calibrage")
    #expect(sections.flatMap(\.1).count >= 90)
    #expect(Set(sections.flatMap(\.1).map(\.id)).count == sections.flatMap(\.1).count, "doublon")
    #expect(sections.first { $0.0 == "Mixage : teinte" }?.1.count == 8)
}

@Test func fullPanelHoverPinsTheSliderAndMouseSetsIt() {
    let e = Engine(config: Config.defaults.applying(.sortAndEdit))
    let o = Out()
    e.send = { o.sent.append($0) }
    e.toast = { o.toasts.append($0) }
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))
    o.sent.removeAll()
    e.run(ActionSpec("fullpanel")!, key: .cam9)
    #expect(e.fullPanel)
    #expect(o.sent.contains(.get("Exposure2012")) && o.sent.contains(.get("BlueSaturation")))

    e.hoverFull("GrainSize")
    #expect(e.panel.activeParam.id == "GrainSize")
    e.wheel(3)
    e.panel.flush()
    #expect(o.sent.contains { if case .add("GrainSize", _) = $0 { true } else { false } })

    e.setFull("Contrast2012", 40)
    #expect(o.sent.last == .set("Contrast2012", 40))
    e.resetFull("Contrast2012")
    #expect(o.sent.last == .reset("Contrast2012"))

    e.run(ActionSpec("fullpanel")!, key: .cam9)
    #expect(!e.fullPanel)
}

@Test func fullPanelCurveEditsWithMouseAndWheel() {
    let e = Engine(config: Config.defaults.applying(.sortAndEdit))
    let o = Out()
    e.send = { o.sent.append($0) }
    e.toast = { o.toasts.append($0) }
    e.frontAppChanged(Config.lightroomBundleID)
    e.panel.connectionChanged(true)
    e.panel.receive(.module("develop"))
    o.sent.removeAll()
    e.run(ActionSpec("fullpanel")!, key: .cam9)
    #expect(o.sent.contains(.curveGet("rgb")))
    #expect(e.fullCurve.loading)
    e.receive(.curve("rgb", CurveMath.linear))
    #expect(!e.fullCurve.loading)

    // Un clic sur la courbe ajoute un point ; un glissé le déplace.
    e.fullCurveGrab(x: 128, y: 128, radius: 10)
    #expect(e.fullCurve.points.count == 3 && e.fullCurve.selected == 1)
    e.fullCurveDrag(x: 130, y: 150)
    #expect(e.fullCurve.points[1] == CurvePoint(130, 150))
    // Il ne dépasse pas ses voisins ; les extrémités gardent leur abscisse.
    e.fullCurveDrag(x: 400, y: 300)
    #expect(e.fullCurve.points[1] == CurvePoint(254, 255))
    e.fullCurveGrab(x: 0, y: 0, radius: 10)
    e.fullCurveDrag(x: 50, y: 20)
    #expect(e.fullCurve.points[0] == CurvePoint(0, 20))

    // Envoi limité dans le temps, au dernier état.
    e.tick(at: 100)
    #expect(o.sent.last == .curveSet("rgb", e.fullCurve.points))

    // La molette règle le point survolé.
    e.fullCurveDrag(x: 0, y: 0)
    e.fullCurveGrab(x: 254, y: 255, radius: 10)
    e.fullCurveDrag(x: 128, y: 128)
    let before = e.fullCurve.points[1].y
    e.hoverFullCurvePoint(1)
    e.wheel(5)
    #expect(e.fullCurve.points[1].y != before)
    e.hoverFullCurvePoint(nil)

    // Double-clic : retire le point ; les extrémités restent.
    e.fullCurveRemove(x: e.fullCurve.points[1].x, y: e.fullCurve.points[1].y, radius: 10)
    #expect(e.fullCurve.points.count == 2)
    e.fullCurveRemove(x: 0, y: e.fullCurve.points[0].y, radius: 10)
    #expect(e.fullCurve.points.count == 2)

    // Changer de canal envoie la courbe en cours puis lit l'autre.
    e.fullCurveGrab(x: 100, y: 100, radius: 5)
    let rgbPoints = e.fullCurve.points
    e.selectFullCurveChannel("red")
    #expect(o.sent.contains(.curveSet("rgb", rgbPoints)))
    #expect(o.sent.last == .curveGet("red"))
    #expect(e.fullCurve.loading && e.fullCurve.channel == "red")
    e.receive(.curve("red", CurveMath.linear))
    e.fullCurveReset()
    #expect(e.fullCurve.points == CurveMath.linear)
}
