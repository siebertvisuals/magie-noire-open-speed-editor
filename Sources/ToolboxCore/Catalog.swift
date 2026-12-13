import SpeedEditorKit

/// Un curseur du module Développement de Lightroom.
public struct Param: Equatable, Sendable {
    /// Identifiant du SDK Lightroom (LrDevelopController).
    public let id: String
    public let name: String
    /// Bornes pour la barre d'affichage (Lightroom borne lui-même les valeurs).
    public let min: Double
    public let max: Double
    /// Pas pour un cran de molette (64 crans par tour).
    public let step: Double
    public let decimals: Int

    public init(_ id: String, _ name: String, _ min: Double, _ max: Double, step: Double, decimals: Int = 0) {
        self.id = id; self.name = name; self.min = min; self.max = max; self.step = step; self.decimals = decimals
    }

    public func format(_ v: Double) -> String {
        let s = String(format: "%.\(decimals)f", v)
        return (v > 0 && min < 0 ? "+" : "") + (s == "-0" || s == "-0.00" ? s.dropFirst().description : s)
    }

    /// Position de la valeur dans la barre, entre 0 et 1.
    public func fraction(_ v: Double) -> Double {
        guard max > min else { return 0 }
        return Swift.max(0, Swift.min(1, (v - min) / (max - min)))
    }
}

/// Un groupe de curseurs, ouvert en tenant sa touche.
public struct ParamGroup: Equatable, Sendable {
    public let label: String
    public let key: Key
    public let params: [Param]
    public init(_ label: String, key: Key, _ params: [Param]) {
        self.label = label; self.key = key; self.params = params
    }
}

/// Curseur tel qu'écrit dans la configuration.
public struct ParamDef: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var min: Double
    public var max: Double
    public var step: Double
    public var decimals: Int

    public init(_ p: Param) {
        id = p.id; name = p.name; min = p.min; max = p.max; step = p.step; decimals = p.decimals
    }

    public var param: Param { Param(id, name, min, max, step: step, decimals: decimals) }
}

/// Panneau composé par l'utilisateur : un nom et ses curseurs. `key` est la touche
/// d'origine (nom imprimé), utile seulement sans profil.
public struct PanelDef: Codable, Equatable, Sendable {
    public var label: String
    public var key: String?
    public var params: [ParamDef]

    public init(label: String, key: String? = nil, params: [ParamDef]) {
        self.label = label; self.key = key; self.params = params
    }

    public init(_ g: ParamGroup) {
        self.init(label: g.label, key: g.key.label, params: g.params.map(ParamDef.init))
    }

    public var group: ParamGroup {
        ParamGroup(label, key: Key.allCases.first { $0.label == key } ?? .stopPlay, params.map(\.param))
    }
}

/// Mixage couleur : une composante (teinte, saturation, luminance) pour les 8 couleurs.
private func hslParams(_ kind: String, _ name: String) -> [Param] {
    HSLColor.all.map { Param("\(kind)Adjustment\($0.id)", "\(name) \($0.name.lowercased())", -100, 100, step: 1) }
}

/// Les huit couleurs du mixage HSL, avec la teinte de leur pastille (RGB 0…1).
public struct HSLColor: Equatable, Sendable {
    public let id: String
    public let name: String
    public let rgb: (r: Double, g: Double, b: Double)
    /// Angle de teinte en degrés, pour les pistes dégradées.
    public let hue: Double
    public static func == (a: HSLColor, b: HSLColor) -> Bool { a.id == b.id }

    public static let all: [HSLColor] = [
        HSLColor(id: "Red", name: "Rouge", rgb: (1.00, 0.27, 0.23), hue: 0),
        HSLColor(id: "Orange", name: "Orange", rgb: (1.00, 0.62, 0.04), hue: 30),
        HSLColor(id: "Yellow", name: "Jaune", rgb: (1.00, 0.84, 0.04), hue: 55),
        HSLColor(id: "Green", name: "Vert", rgb: (0.19, 0.82, 0.35), hue: 120),
        HSLColor(id: "Aqua", name: "Cyan", rgb: (0.25, 0.78, 0.88), hue: 180),
        HSLColor(id: "Blue", name: "Bleu", rgb: (0.04, 0.52, 1.00), hue: 220),
        HSLColor(id: "Purple", name: "Violet", rgb: (0.75, 0.35, 0.95), hue: 275),
        HSLColor(id: "Magenta", name: "Magenta", rgb: (1.00, 0.22, 0.37), hue: 320),
    ]
}

public extension Catalog {
    /// Panneaux de l'outil Masques : mêmes noms et mêmes touches que les groupes de
    /// développement, sur les réglages locaux du masque sélectionné.
    static let masking: [ParamGroup] = [
        ParamGroup("Lumière", key: .trimIn, [
            Param("local_Exposure", "Exposition", -5, 5, step: 0.05, decimals: 2),
            Param("local_Contrast", "Contraste", -100, 100, step: 1),
            Param("local_Highlights", "Hautes lumières", -100, 100, step: 1),
            Param("local_Shadows", "Ombres", -100, 100, step: 1),
            Param("local_Whites", "Blancs", -100, 100, step: 1),
            Param("local_Blacks", "Noirs", -100, 100, step: 1),
        ]),
        ParamGroup("Couleur", key: .trimOut, [
            Param("local_Temperature", "Température", -100, 100, step: 1),
            Param("local_Tint", "Teinte", -100, 100, step: 1),
            Param("local_Saturation", "Saturation", -100, 100, step: 1),
        ]),
        ParamGroup("Présence", key: .slipSource, [
            Param("local_Texture", "Texture", -100, 100, step: 1),
            Param("local_Clarity", "Clarté", -100, 100, step: 1),
            Param("local_Dehaze", "Voile", -100, 100, step: 1),
        ]),
        ParamGroup("Détail", key: .slipDestination, [
            Param("local_Sharpness", "Netteté", -100, 100, step: 1),
            Param("local_LuminanceNoise", "Bruit", -100, 100, step: 1),
        ]),
    ]
}

public enum Catalog {
    /// Tous les curseurs proposés pour composer un panneau, par rubrique.
    public static var known: [(String, [Param])] {
        var out = develop.map { ($0.label, $0.params) }
        out.append(("Détail et effets", [
            Param("SharpenRadius", "Netteté : rayon", 0.5, 3, step: 0.05, decimals: 2),
            Param("SharpenDetail", "Netteté : détail", 0, 100, step: 1),
            Param("SharpenEdgeMasking", "Netteté : masque", 0, 100, step: 1),
            Param("ColorNoiseReduction", "Bruit de couleur", 0, 100, step: 1),
            Param("GrainAmount", "Grain : quantité", 0, 100, step: 1),
            Param("GrainSize", "Grain : taille", 0, 100, step: 1),
            Param("GrainFrequency", "Grain : rugosité", 0, 100, step: 1),
            Param("PostCropVignetteMidpoint", "Vignetage : point médian", 0, 100, step: 1),
            Param("PostCropVignetteFeather", "Vignetage : contour progressif", 0, 100, step: 1),
            Param("PostCropVignetteRoundness", "Vignetage : arrondi", -100, 100, step: 1),
            Param("ShadowTint", "Teinte des ombres", -100, 100, step: 1),
            Param("LuminanceNoiseReductionDetail", "Bruit : détail", 0, 100, step: 1),
            Param("LuminanceNoiseReductionContrast", "Bruit : contraste", 0, 100, step: 1),
            Param("ColorNoiseReductionDetail", "Bruit de couleur : détail", 0, 100, step: 1),
            Param("ColorNoiseReductionSmoothness", "Bruit de couleur : lissage", 0, 100, step: 1),
            Param("PostCropVignetteHighlightContrast", "Vignetage : hautes lumières", 0, 100, step: 1),
        ]))
        out.append(("Objectif et géométrie", [
            Param("LensProfileDistortionScale", "Profil : distorsion", 0, 200, step: 1),
            Param("LensProfileVignettingScale", "Profil : vignetage", 0, 200, step: 1),
            Param("LensManualDistortionAmount", "Distorsion manuelle", -100, 100, step: 1),
            Param("DefringePurpleAmount", "Frange violette : quantité", 0, 20, step: 1),
            Param("DefringeGreenAmount", "Frange verte : quantité", 0, 20, step: 1),
            Param("PerspectiveVertical", "Perspective verticale", -100, 100, step: 1),
            Param("PerspectiveHorizontal", "Perspective horizontale", -100, 100, step: 1),
            Param("PerspectiveRotate", "Perspective : rotation", -10, 10, step: 0.1, decimals: 1),
            Param("PerspectiveScale", "Perspective : échelle", 50, 150, step: 1),
            Param("PerspectiveAspect", "Perspective : proportions", -100, 100, step: 1),
            Param("PerspectiveX", "Perspective : décalage X", -100, 100, step: 1),
            Param("PerspectiveY", "Perspective : décalage Y", -100, 100, step: 1),
        ]))
        out.append(("Courbe : points de coupure", [
            Param("ParametricShadowSplit", "Coupure ombres", 10, 70, step: 1),
            Param("ParametricMidtoneSplit", "Coupure tons moyens", 20, 80, step: 1),
            Param("ParametricHighlightSplit", "Coupure hautes lumières", 30, 90, step: 1),
        ]))
        out.append(("Étalonnage : luminance", [
            Param("ColorGradeShadowLum", "Ombres : luminance", -100, 100, step: 1),
            Param("ColorGradeMidtoneLum", "Tons moyens : luminance", -100, 100, step: 1),
            Param("ColorGradeHighlightLum", "Hautes lumières : luminance", -100, 100, step: 1),
            Param("ColorGradeGlobalHue", "Global : teinte", 0, 360, step: 2),
            Param("ColorGradeGlobalSat", "Global : saturation", 0, 100, step: 1),
            Param("ColorGradeGlobalLum", "Global : luminance", -100, 100, step: 1),
        ]))
        return out
    }

    /// Les rubriques du panneau de Développement de Lightroom, dans l'ordre où elles s'y suivent.
    public static var lightroomOrder: [(String, [Param])] {
        func list(_ title: String, _ ids: [String]) -> (String, [Param]) { (title, ids.compactMap { param($0) }) }
        let colors = HSLColor.all.map(\.id)
        return [
            list("Base", ["Temperature", "Tint", "Exposure2012", "Contrast2012", "Highlights2012", "Shadows2012", "Whites2012", "Blacks2012", "Texture", "Clarity2012", "Dehaze", "Vibrance", "Saturation"]),
            list("Courbe des tonalités", ["ParametricHighlights", "ParametricLights", "ParametricDarks", "ParametricShadows", "ParametricHighlightSplit", "ParametricMidtoneSplit", "ParametricShadowSplit"]),
            list("Mixage : teinte", colors.map { "HueAdjustment" + $0 }),
            list("Mixage : saturation", colors.map { "SaturationAdjustment" + $0 }),
            list("Mixage : luminance", colors.map { "LuminanceAdjustment" + $0 }),
            list("Étalonnage des couleurs", ["SplitToningShadowHue", "SplitToningShadowSaturation", "ColorGradeShadowLum", "ColorGradeMidtoneHue", "ColorGradeMidtoneSat", "ColorGradeMidtoneLum", "SplitToningHighlightHue", "SplitToningHighlightSaturation", "ColorGradeHighlightLum", "ColorGradeGlobalHue", "ColorGradeGlobalSat", "ColorGradeGlobalLum", "ColorGradeBlending", "SplitToningBalance"]),
            list("Détail", ["Sharpness", "SharpenRadius", "SharpenDetail", "SharpenEdgeMasking", "LuminanceSmoothing", "LuminanceNoiseReductionDetail", "LuminanceNoiseReductionContrast", "ColorNoiseReduction", "ColorNoiseReductionDetail", "ColorNoiseReductionSmoothness"]),
            list("Corrections de l'objectif", ["LensProfileDistortionScale", "LensProfileVignettingScale", "LensManualDistortionAmount", "DefringePurpleAmount", "DefringeGreenAmount"]),
            list("Transformation", ["PerspectiveVertical", "PerspectiveHorizontal", "PerspectiveRotate", "PerspectiveAspect", "PerspectiveScale", "PerspectiveX", "PerspectiveY", "CropAngle"]),
            list("Effets", ["PostCropVignetteAmount", "PostCropVignetteMidpoint", "PostCropVignetteRoundness", "PostCropVignetteFeather", "PostCropVignetteHighlightContrast", "GrainAmount", "GrainSize", "GrainFrequency"]),
            list("Calibrage", ["ShadowTint", "RedHue", "RedSaturation", "GreenHue", "GreenSaturation", "BlueHue", "BlueSaturation"]),
        ]
    }

    /// Tous les curseurs connus, sans doublon.
    public static var allParams: [Param] {
        var seen = Set<String>()
        return known.flatMap(\.1).filter { seen.insert($0.id).inserted }
    }
    public static func param(_ id: String) -> Param? { allParams.first { $0.id == id } }

    /// Groupes par défaut (maquette du 2026-12-06).
    /// Température : en kelvins pour un fichier RAW ; pour un JPEG Lightroom
    /// utilise -100…100 et borne lui-même la valeur.
    public static let develop: [ParamGroup] = [
        ParamGroup("Lumière", key: .trimIn, [
            Param("Exposure2012", "Exposition", -5, 5, step: 0.05, decimals: 2),
            Param("Contrast2012", "Contraste", -100, 100, step: 1),
            Param("Highlights2012", "Hautes lumières", -100, 100, step: 1),
            Param("Shadows2012", "Ombres", -100, 100, step: 1),
            Param("Whites2012", "Blancs", -100, 100, step: 1),
            Param("Blacks2012", "Noirs", -100, 100, step: 1),
        ]),
        ParamGroup("Couleur", key: .trimOut, [
            Param("Temperature", "Température", 2000, 50000, step: 50),
            Param("Tint", "Teinte", -150, 150, step: 1),
            Param("Vibrance", "Vibrance", -100, 100, step: 1),
            Param("Saturation", "Saturation", -100, 100, step: 1),
        ]),
        ParamGroup("Présence", key: .slipSource, [
            Param("Texture", "Texture", -100, 100, step: 1),
            Param("Clarity2012", "Clarté", -100, 100, step: 1),
            Param("Dehaze", "Voile", -100, 100, step: 1),
        ]),
        ParamGroup("Détail", key: .slipDestination, [
            Param("Sharpness", "Netteté", 0, 150, step: 1),
            Param("LuminanceSmoothing", "Bruit", 0, 100, step: 1),
            Param("PostCropVignetteAmount", "Vignetage", -100, 100, step: 1),
        ]),
        // Étalonnage des couleurs : teinte 0…360, saturation 0…100 par zone.
        ParamGroup("Étalonnage", key: .snap, [
            Param("SplitToningShadowHue", "Ombres : teinte", 0, 360, step: 2),
            Param("SplitToningShadowSaturation", "Ombres : saturation", 0, 100, step: 1),
            Param("ColorGradeMidtoneHue", "Moyens : teinte", 0, 360, step: 2),
            Param("ColorGradeMidtoneSat", "Moyens : saturation", 0, 100, step: 1),
            Param("SplitToningHighlightHue", "Lumières : teinte", 0, 360, step: 2),
            Param("SplitToningHighlightSaturation", "Lumières : saturation", 0, 100, step: 1),
            Param("SplitToningBalance", "Balance", -100, 100, step: 1),
            Param("ColorGradeBlending", "Fusion", 0, 100, step: 1),
        ]),
        // Courbe des tonalités : la courbe par zones. Les points de la courbe
        // ne sont pas exposés par le SDK de Lightroom.
        ParamGroup("Courbe", key: .split, [
            Param("ParametricHighlights", "Hautes lumières", -100, 100, step: 1),
            Param("ParametricLights", "Lumières", -100, 100, step: 1),
            Param("ParametricDarks", "Tons sombres", -100, 100, step: 1),
            Param("ParametricShadows", "Ombres", -100, 100, step: 1),
        ]),
        ParamGroup("Recadrage", key: .transition, [
            Param("CropAngle", "Angle", -45, 45, step: 0.1, decimals: 1),
        ]),
        // Calibrage de l'appareil : teinte des ombres, puis teinte et saturation des trois primaires.
        ParamGroup("Calibrage", key: .transitionDuration, [
            Param("ShadowTint", "Ombres : teinte", -100, 100, step: 1),
            Param("RedHue", "Rouge : teinte", -100, 100, step: 1),
            Param("RedSaturation", "Rouge : saturation", -100, 100, step: 1),
            Param("GreenHue", "Vert : teinte", -100, 100, step: 1),
            Param("GreenSaturation", "Vert : saturation", -100, 100, step: 1),
            Param("BlueHue", "Bleu : teinte", -100, 100, step: 1),
            Param("BlueSaturation", "Bleu : saturation", -100, 100, step: 1),
        ]),
        ParamGroup("Teinte", key: .rippleDelete, hslParams("Hue", "Teinte")),
        ParamGroup("Saturation", key: .audioLevel, hslParams("Saturation", "Saturation")),
        ParamGroup("Luminance", key: .audioOnly, hslParams("Luminance", "Luminance")),
    ]
}
