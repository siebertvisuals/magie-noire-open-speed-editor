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

public enum Catalog {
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
    ]
}
