import Foundation
import Testing
import LightroomKit
import SpeedEditorKit
@testable import ToolboxCore

/// Contrôleur prêt : plugin connecté, module Développement, commandes notées.
private func makeController() -> (ToolboxController, Box) {
    let c = ToolboxController()
    let box = Box()
    c.send = { box.sent.append($0) }
    c.onActivity = { box.activity += 1 }
    c.connectionChanged(true)
    c.receive(.module("develop"))
    box.sent.removeAll()
    return (c, box)
}

private final class Box {
    var sent: [PluginCommand] = []
    var activity = 0
}

@Test func wheelAdjustsActiveParamInSteps() {
    let (c, box) = makeController()
    c.wheel(3)
    c.flush()
    #expect(box.sent == [.add("Exposure2012", 0.15000000000000002)] || box.sent == [.add("Exposure2012", 3 * 0.05)])
    #expect(box.activity == 1)
}

@Test func fineModeQuartersTheStep() {
    let (c, box) = makeController()
    c.keyDown(.roll)
    c.wheel(4)
    c.flush()
    #expect(box.sent == [.add("Exposure2012", 0.05)])
    c.keyUp(.roll)
    #expect(c.fine == false)
}

@Test func holdingGroupKeyChoosesThenReleaseActivates() {
    let (c, box) = makeController()
    c.keyDown(.trimOut)
    #expect(c.mode == .choosing(group: 1, highlight: 0))
    // Le groupe ouvert demande ses valeurs à Lightroom.
    #expect(box.sent == Catalog.develop[1].params.map { .get($0.id) })
    box.sent.removeAll()

    c.wheel(4)   // une ligne
    c.wheel(4)   // deux lignes
    #expect(c.mode == .choosing(group: 1, highlight: 2))
    c.flush()
    #expect(box.sent.isEmpty) // pas de réglage pendant le choix

    c.keyUp(.trimOut)
    #expect(c.mode == .adjusting)
    #expect(c.activeParam.id == "Vibrance")
    #expect(box.sent == [.get("Vibrance")])
}

@Test func choosingStopsAtTheEnds() {
    let (c, _) = makeController()
    c.keyDown(.slipSource)
    c.wheel(-40)
    #expect(c.mode == .choosing(group: 2, highlight: 0))
    c.wheel(400)
    #expect(c.mode == .choosing(group: 2, highlight: 2))
}

@Test func shortPressReopensLastParamOfGroup() {
    let (c, _) = makeController()
    c.keyDown(.trimIn); c.wheel(12); c.keyUp(.trimIn)
    #expect(c.activeParam.id == "Shadows2012")
    c.keyDown(.trimOut); c.keyUp(.trimOut)
    #expect(c.activeParam.id == "Temperature")
    c.keyDown(.trimIn); c.keyUp(.trimIn)
    #expect(c.activeParam.id == "Shadows2012")
}

@Test func escapeRestoresValueFromBeforeAdjusting() {
    let (c, box) = makeController()
    c.receive(.value("Exposure2012", 0.4))
    c.wheel(10); c.flush()
    c.receive(.value("Exposure2012", 0.9))
    #expect(c.origin == 0.4)
    box.sent.removeAll()
    c.keyDown(.escape)
    #expect(box.sent == [.set("Exposure2012", 0.4)])
}

@Test func escapeWhileChoosingCancels() {
    let (c, box) = makeController()
    c.keyDown(.trimOut); c.wheel(8)
    box.sent.removeAll()
    c.keyDown(.escape)
    #expect(c.mode == .adjusting)
    c.keyUp(.trimOut)
    #expect(c.activeParam.id == "Exposure2012")
    #expect(box.sent.isEmpty)
}

@Test func cutResetsActiveParam() {
    let (c, box) = makeController()
    c.receive(.value("Exposure2012", 1.2))
    c.keyDown(.cut)
    #expect(box.sent == [.reset("Exposure2012")])
    #expect(c.origin == 1.2)
}

@Test func outsideDevelopTheWheelDoesNothing() {
    let (c, box) = makeController()
    c.receive(.module("library"))
    c.wheel(5); c.flush()
    c.keyDown(.cut)
    #expect(box.sent.isEmpty)
    #expect(box.activity == 2) // le panneau s'affiche quand même pour le dire
}

@Test func choosingAnotherParamClearsOrigin() {
    let (c, _) = makeController()
    c.receive(.value("Exposure2012", 0.4))
    c.wheel(2)
    #expect(c.origin == 0.4)
    c.keyDown(.trimIn); c.wheel(4); c.keyUp(.trimIn)
    #expect(c.origin == nil)
}

@Test func formatting() {
    let exp = Catalog.develop[0].params[0]
    #expect(exp.format(0.35) == "+0.35")
    #expect(exp.format(-0.001) == "0.00")
    #expect(exp.format(0) == "0.00")
    let sharp = Catalog.develop[3].params[0]
    #expect(sharp.format(40) == "40")
    #expect(exp.fraction(0) == 0.5)
}

@Suite struct HSLLayoutTests {
    @Test func byColorShowsThreeKindsOfTheChosenColor() {
        let (c, _) = makeController()
        c.hslByColor = true
        let teinte = c.groupIndex(named: "Teinte")!
        let sat = c.groupIndex(named: "Saturation")!
        c.beginChoosing(teinte)
        c.wheel(4 * 3)
        #expect(c.showsByColor)
        #expect(c.tabs.count == 8 && c.tabs[3].label == "Vert")
        #expect(c.activeTab == 3)
        #expect(c.rows.map(\.param.id) == ["HueAdjustmentGreen", "SaturationAdjustmentGreen", "LuminanceAdjustmentGreen"])
        #expect(c.activeRow == 0)
        c.endChoosing(teinte)
        // Saturation reste sur la même couleur.
        c.beginChoosing(sat)
        #expect(c.activeTab == 3 && c.activeRow == 1)
        c.endChoosing(sat)
        #expect(c.activeParam.id == "SaturationAdjustmentGreen")
    }

    @Test func byKindKeepsGroupsAndAddsColorDots() {
        let (c, _) = makeController()
        let teinte = c.groupIndex(named: "Teinte")!
        c.beginChoosing(teinte)
        #expect(!c.showsByColor)
        #expect(c.tabs.count == c.groups.count)
        #expect(c.rows.count == 8 && c.rows[0].color?.name == "Rouge")
    }

    @Test func layoutDefaultsAndRoundTrips() throws {
        #expect(Config.defaults.hslLayout == "kind")
        var cfg = Config.defaults
        cfg.hslLayout = "color"
        let data = try JSONEncoder().encode(cfg)
        #expect(try JSONDecoder().decode(Config.self, from: data).hslLayout == "color")
    }

    @Test func editedColorsAreFlaggedFromKnownValues() {
        let (c, _) = makeController()
        c.hslByColor = true
        #expect(!c.colorIsEdited(3))
        c.receive(.value("SaturationAdjustmentGreen", 12))
        #expect(c.colorIsEdited(3) && !c.colorIsEdited(0))
    }
}
