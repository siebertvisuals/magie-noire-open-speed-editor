import SpeedEditorKit

/// A slider of Lightroom's Develop module.
public struct Param: Equatable, Sendable {
    /// Lightroom SDK identifier (LrDevelopController).
    public let id: String
    public let name: String
    /// Bounds for the display bar (Lightroom clamps the values itself).
    public let min: Double
    public let max: Double
    /// Step for one wheel notch (64 notches per turn).
    public let step: Double
    public let decimals: Int

    public init(_ id: String, _ name: String, _ min: Double, _ max: Double, step: Double, decimals: Int = 0) {
        self.id = id; self.name = name; self.min = min; self.max = max; self.step = step; self.decimals = decimals
    }

    public func format(_ v: Double) -> String {
        let s = String(format: "%.\(decimals)f", v)
        return (v > 0 && min < 0 ? "+" : "") + (s == "-0" || s == "-0.00" ? s.dropFirst().description : s)
    }

    /// Position of the value in the bar, between 0 and 1.
    public func fraction(_ v: Double) -> Double {
        guard max > min else { return 0 }
        return Swift.max(0, Swift.min(1, (v - min) / (max - min)))
    }
}

/// A group of sliders, opened by holding its key.
public struct ParamGroup: Equatable, Sendable {
    public let label: String
    public let key: Key
    public let params: [Param]
    public init(_ label: String, key: Key, _ params: [Param]) {
        self.label = label; self.key = key; self.params = params
    }
}

/// A slider as written in the configuration.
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

/// A panel composed by the user: a name and its sliders. `key` is the original
/// key (printed name), only useful without a profile.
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

/// Color mixer: one component (hue, saturation, luminance) for the 8 colors.
private func hslParams(_ kind: String, _ name: String) -> [Param] {
    HSLColor.all.map { Param("\(kind)Adjustment\($0.id)", "\(name) \($0.name.lowercased())", -100, 100, step: 1) }
}

/// The eight HSL mixer colors, with the hue of their chip (RGB 0…1).
public struct HSLColor: Equatable, Sendable {
    public let id: String
    public let name: String
    public let rgb: (r: Double, g: Double, b: Double)
    /// Hue angle in degrees, for gradient tracks.
    public let hue: Double
    public static func == (a: HSLColor, b: HSLColor) -> Bool { a.id == b.id }

    public static let all: [HSLColor] = [
        HSLColor(id: "Red", name: "Red", rgb: (1.00, 0.27, 0.23), hue: 0),
        HSLColor(id: "Orange", name: "Orange", rgb: (1.00, 0.62, 0.04), hue: 30),
        HSLColor(id: "Yellow", name: "Yellow", rgb: (1.00, 0.84, 0.04), hue: 55),
        HSLColor(id: "Green", name: "Green", rgb: (0.19, 0.82, 0.35), hue: 120),
        HSLColor(id: "Aqua", name: "Aqua", rgb: (0.25, 0.78, 0.88), hue: 180),
        HSLColor(id: "Blue", name: "Blue", rgb: (0.04, 0.52, 1.00), hue: 220),
        HSLColor(id: "Purple", name: "Purple", rgb: (0.75, 0.35, 0.95), hue: 275),
        HSLColor(id: "Magenta", name: "Magenta", rgb: (1.00, 0.22, 0.37), hue: 320),
    ]
}

public extension Catalog {
    /// Masking tool panels: same names and same keys as the develop groups,
    /// on the local settings of the selected mask.
    static let masking: [ParamGroup] = [
        ParamGroup("Light", key: .trimIn, [
            Param("local_Exposure", "Exposure", -5, 5, step: 0.05, decimals: 2),
            Param("local_Contrast", "Contrast", -100, 100, step: 1),
            Param("local_Highlights", "Highlights", -100, 100, step: 1),
            Param("local_Shadows", "Shadows", -100, 100, step: 1),
            Param("local_Whites", "Whites", -100, 100, step: 1),
            Param("local_Blacks", "Blacks", -100, 100, step: 1),
        ]),
        ParamGroup("Color", key: .trimOut, [
            Param("local_Temperature", "Temperature", -100, 100, step: 1),
            Param("local_Tint", "Tint", -100, 100, step: 1),
            Param("local_Saturation", "Saturation", -100, 100, step: 1),
        ]),
        ParamGroup("Presence", key: .slipSource, [
            Param("local_Texture", "Texture", -100, 100, step: 1),
            Param("local_Clarity", "Clarity", -100, 100, step: 1),
            Param("local_Dehaze", "Dehaze", -100, 100, step: 1),
        ]),
        ParamGroup("Detail", key: .slipDestination, [
            Param("local_Sharpness", "Sharpness", -100, 100, step: 1),
            Param("local_LuminanceNoise", "Noise", -100, 100, step: 1),
        ]),
    ]
}

public enum Catalog {
    /// All sliders offered to compose a panel, by section.
    public static var known: [(String, [Param])] {
        var out = develop.map { ($0.label, $0.params) }
        out.append(("Detail and effects", [
            Param("SharpenRadius", "Sharpening: radius", 0.5, 3, step: 0.05, decimals: 2),
            Param("SharpenDetail", "Sharpening: detail", 0, 100, step: 1),
            Param("SharpenEdgeMasking", "Sharpening: masking", 0, 100, step: 1),
            Param("ColorNoiseReduction", "Color noise", 0, 100, step: 1),
            Param("GrainAmount", "Grain: amount", 0, 100, step: 1),
            Param("GrainSize", "Grain: size", 0, 100, step: 1),
            Param("GrainFrequency", "Grain: roughness", 0, 100, step: 1),
            Param("PostCropVignetteMidpoint", "Vignette: midpoint", 0, 100, step: 1),
            Param("PostCropVignetteFeather", "Vignette: feather", 0, 100, step: 1),
            Param("PostCropVignetteRoundness", "Vignette: roundness", -100, 100, step: 1),
            Param("ShadowTint", "Shadow tint", -100, 100, step: 1),
            Param("LuminanceNoiseReductionDetail", "Noise: detail", 0, 100, step: 1),
            Param("LuminanceNoiseReductionContrast", "Noise: contrast", 0, 100, step: 1),
            Param("ColorNoiseReductionDetail", "Color noise: detail", 0, 100, step: 1),
            Param("ColorNoiseReductionSmoothness", "Color noise: smoothness", 0, 100, step: 1),
            Param("PostCropVignetteHighlightContrast", "Vignette: highlights", 0, 100, step: 1),
        ]))
        out.append(("Lens and geometry", [
            Param("LensProfileDistortionScale", "Profile: distortion", 0, 200, step: 1),
            Param("LensProfileVignettingScale", "Profile: vignetting", 0, 200, step: 1),
            Param("LensManualDistortionAmount", "Manual distortion", -100, 100, step: 1),
            Param("DefringePurpleAmount", "Purple fringe: amount", 0, 20, step: 1),
            Param("DefringeGreenAmount", "Green fringe: amount", 0, 20, step: 1),
            Param("PerspectiveVertical", "Vertical perspective", -100, 100, step: 1),
            Param("PerspectiveHorizontal", "Horizontal perspective", -100, 100, step: 1),
            Param("PerspectiveRotate", "Perspective: rotate", -10, 10, step: 0.1, decimals: 1),
            Param("PerspectiveScale", "Perspective: scale", 50, 150, step: 1),
            Param("PerspectiveAspect", "Perspective: aspect", -100, 100, step: 1),
            Param("PerspectiveX", "Perspective: offset X", -100, 100, step: 1),
            Param("PerspectiveY", "Perspective: offset Y", -100, 100, step: 1),
        ]))
        out.append(("Curve: split points", [
            Param("ParametricShadowSplit", "Shadow split", 10, 70, step: 1),
            Param("ParametricMidtoneSplit", "Midtone split", 20, 80, step: 1),
            Param("ParametricHighlightSplit", "Highlight split", 30, 90, step: 1),
        ]))
        out.append(("Grading: luminance", [
            Param("ColorGradeShadowLum", "Shadows: luminance", -100, 100, step: 1),
            Param("ColorGradeMidtoneLum", "Midtones: luminance", -100, 100, step: 1),
            Param("ColorGradeHighlightLum", "Highlights: luminance", -100, 100, step: 1),
            Param("ColorGradeGlobalHue", "Global: hue", 0, 360, step: 2),
            Param("ColorGradeGlobalSat", "Global: saturation", 0, 100, step: 1),
            Param("ColorGradeGlobalLum", "Global: luminance", -100, 100, step: 1),
        ]))
        return out
    }

    /// The sections of Lightroom's Develop panel, in the order they follow each other there.
    public static var lightroomOrder: [(String, [Param])] {
        func list(_ title: String, _ ids: [String]) -> (String, [Param]) { (title, ids.compactMap { param($0) }) }
        let colors = HSLColor.all.map(\.id)
        return [
            list("Base", ["Temperature", "Tint", "Exposure2012", "Contrast2012", "Highlights2012", "Shadows2012", "Whites2012", "Blacks2012", "Texture", "Clarity2012", "Dehaze", "Vibrance", "Saturation"]),
            list("Tone curve", ["ParametricHighlights", "ParametricLights", "ParametricDarks", "ParametricShadows", "ParametricHighlightSplit", "ParametricMidtoneSplit", "ParametricShadowSplit"]),
            list("Mixer: hue", colors.map { "HueAdjustment" + $0 }),
            list("Mixer: saturation", colors.map { "SaturationAdjustment" + $0 }),
            list("Mixer: luminance", colors.map { "LuminanceAdjustment" + $0 }),
            list("Color grading", ["SplitToningShadowHue", "SplitToningShadowSaturation", "ColorGradeShadowLum", "ColorGradeMidtoneHue", "ColorGradeMidtoneSat", "ColorGradeMidtoneLum", "SplitToningHighlightHue", "SplitToningHighlightSaturation", "ColorGradeHighlightLum", "ColorGradeGlobalHue", "ColorGradeGlobalSat", "ColorGradeGlobalLum", "ColorGradeBlending", "SplitToningBalance"]),
            list("Detail", ["Sharpness", "SharpenRadius", "SharpenDetail", "SharpenEdgeMasking", "LuminanceSmoothing", "LuminanceNoiseReductionDetail", "LuminanceNoiseReductionContrast", "ColorNoiseReduction", "ColorNoiseReductionDetail", "ColorNoiseReductionSmoothness"]),
            list("Lens corrections", ["LensProfileDistortionScale", "LensProfileVignettingScale", "LensManualDistortionAmount", "DefringePurpleAmount", "DefringeGreenAmount"]),
            list("Transformation", ["PerspectiveVertical", "PerspectiveHorizontal", "PerspectiveRotate", "PerspectiveAspect", "PerspectiveScale", "PerspectiveX", "PerspectiveY", "CropAngle"]),
            list("Effects", ["PostCropVignetteAmount", "PostCropVignetteMidpoint", "PostCropVignetteRoundness", "PostCropVignetteFeather", "PostCropVignetteHighlightContrast", "GrainAmount", "GrainSize", "GrainFrequency"]),
            list("Calibration", ["ShadowTint", "RedHue", "RedSaturation", "GreenHue", "GreenSaturation", "BlueHue", "BlueSaturation"]),
        ]
    }

    /// All known sliders, without duplicates.
    public static var allParams: [Param] {
        var seen = Set<String>()
        return known.flatMap(\.1).filter { seen.insert($0.id).inserted }
    }
    public static func param(_ id: String) -> Param? { allParams.first { $0.id == id } }

    /// Default groups (mockup of 2026-12-06).
    /// Temperature: in kelvins for a RAW file; for a JPEG Lightroom
    /// uses -100…100 and clamps the value itself.
    public static let develop: [ParamGroup] = [
        ParamGroup("Light", key: .trimIn, [
            Param("Exposure2012", "Exposure", -5, 5, step: 0.05, decimals: 2),
            Param("Contrast2012", "Contrast", -100, 100, step: 1),
            Param("Highlights2012", "Highlights", -100, 100, step: 1),
            Param("Shadows2012", "Shadows", -100, 100, step: 1),
            Param("Whites2012", "Whites", -100, 100, step: 1),
            Param("Blacks2012", "Blacks", -100, 100, step: 1),
        ]),
        ParamGroup("Color", key: .trimOut, [
            Param("Temperature", "Temperature", 2000, 50000, step: 50),
            Param("Tint", "Tint", -150, 150, step: 1),
            Param("Vibrance", "Vibrance", -100, 100, step: 1),
            Param("Saturation", "Saturation", -100, 100, step: 1),
        ]),
        ParamGroup("Presence", key: .slipSource, [
            Param("Texture", "Texture", -100, 100, step: 1),
            Param("Clarity2012", "Clarity", -100, 100, step: 1),
            Param("Dehaze", "Dehaze", -100, 100, step: 1),
        ]),
        ParamGroup("Detail", key: .slipDestination, [
            Param("Sharpness", "Sharpness", 0, 150, step: 1),
            Param("LuminanceSmoothing", "Noise", 0, 100, step: 1),
            Param("PostCropVignetteAmount", "Vignette", -100, 100, step: 1),
        ]),
        // Color grading: hue 0…360, saturation 0…100 per zone.
        ParamGroup("Grading", key: .snap, [
            Param("SplitToningShadowHue", "Shadows: hue", 0, 360, step: 2),
            Param("SplitToningShadowSaturation", "Shadows: saturation", 0, 100, step: 1),
            Param("ColorGradeMidtoneHue", "Midtones: hue", 0, 360, step: 2),
            Param("ColorGradeMidtoneSat", "Midtones: saturation", 0, 100, step: 1),
            Param("SplitToningHighlightHue", "Highlights: hue", 0, 360, step: 2),
            Param("SplitToningHighlightSaturation", "Highlights: saturation", 0, 100, step: 1),
            Param("SplitToningBalance", "Balance", -100, 100, step: 1),
            Param("ColorGradeBlending", "Blending", 0, 100, step: 1),
        ]),
        // Tone curve: the parametric (per-region) curve. The curve points are
        // edited through the plugin's curve commands.
        ParamGroup("Curve", key: .split, [
            Param("ParametricHighlights", "Highlights", -100, 100, step: 1),
            Param("ParametricLights", "Lights", -100, 100, step: 1),
            Param("ParametricDarks", "Darks", -100, 100, step: 1),
            Param("ParametricShadows", "Shadows", -100, 100, step: 1),
        ]),
        ParamGroup("Crop", key: .transition, [
            Param("CropAngle", "Angle", -45, 45, step: 0.1, decimals: 1),
        ]),
        // Camera calibration: shadow tint, then hue and saturation of the three primaries.
        ParamGroup("Calibration", key: .transitionDuration, [
            Param("ShadowTint", "Shadows: hue", -100, 100, step: 1),
            Param("RedHue", "Red: hue", -100, 100, step: 1),
            Param("RedSaturation", "Red: saturation", -100, 100, step: 1),
            Param("GreenHue", "Green: hue", -100, 100, step: 1),
            Param("GreenSaturation", "Green: saturation", -100, 100, step: 1),
            Param("BlueHue", "Blue: hue", -100, 100, step: 1),
            Param("BlueSaturation", "Blue: saturation", -100, 100, step: 1),
        ]),
        ParamGroup("Hue", key: .rippleDelete, hslParams("Hue", "Hue")),
        ParamGroup("Saturation", key: .audioLevel, hslParams("Saturation", "Saturation")),
        ParamGroup("Luminance", key: .audioOnly, hslParams("Luminance", "Luminance")),
    ]
}
