import Foundation
import Testing
@testable import ToolboxCore

@Test func englishIsLeftUntouched() {
    #expect(Loc.translate("Profile: Global", to: .en) == "Profile: Global")
    #expect(Loc.translate("Anything at all", to: .en) == "Anything at all")
}

@Test func frenchTranslatesExactAndPatternedTexts() {
    #expect(Loc.translate("Light", to: .fr) == "Lumière")
    #expect(Loc.translate("Profile: Global", to: .fr) == "Profil : Global")
    #expect(Loc.translate("Wheel or CAM 1: next row · CAM 1 held: confirm · ESC: close", to: .fr)
            == "Molette ou CAM 1 : ligne suivante · CAM 1 tenue : valider · ESC : fermer")
    #expect(Loc.translate("Hue red", to: .fr) == "Teinte rouge")
    // Text typed by the user is never touched.
    #expect(Loc.translate("My own label", to: .fr) == "My own label")
}

@Test func languageFromConfig() throws {
    #expect(Config.defaults.language == "en")
    var c = Config.defaults
    c.language = "fr"
    let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
    #expect(back.language == "fr")
}
