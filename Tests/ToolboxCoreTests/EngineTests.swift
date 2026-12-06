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
    e.keyDown(.cam9, at: 1)
    e.keyUp(.cam9, at: 1.05)
    #expect(e.menu == nil)
    #expect(o.shortcuts == ["⇧⌘S"])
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
