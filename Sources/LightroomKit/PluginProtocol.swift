import Foundation

/// The Lightroom plugin's ports (see lightroom/SpeedToolbox.lrplugin/Init.lua).
public enum PluginPorts {
    /// The app writes commands here.
    public static let commands: UInt16 = 58761
    /// The app reads events here.
    public static let events: UInt16 = 58762
}

/// A tone curve point, from 0 to 255 on both axes.
public struct CurvePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    /// "0,0;128,140;255,255" (no spaces: a single token in the line).
    public static func encode(_ pts: [CurvePoint]) -> String {
        pts.map { "\(format($0.x)),\(format($0.y))" }.joined(separator: ";")
    }

    public static func decode(_ text: String) -> [CurvePoint] {
        text.split(separator: ";").compactMap { pair in
            let v = pair.split(separator: ",").compactMap { Double($0) }
            return v.count == 2 ? CurvePoint(v[0], v[1]) : nil
        }
    }
}

/// A command for the plugin.
public enum PluginCommand: Equatable, Sendable {
    case hello
    case ping
    case get(String)
    case add(String, Double)
    case set(String, Double)
    case reset(String)
    /// One-off plugin action: "rating 3", "pick", "next"…
    case action(String)
    /// Asks for the preset list and freezes the photo's original settings.
    case presetsList
    /// 0 = original settings, n = n-th preset of the list (live preview).
    case presetPreview(Int)
    /// Confirms the preview: the n-th preset is also applied to the other selected photos.
    case presetCommit(Int)
    /// Applies the n-th preset of the list (without a prior preview).
    case presetApply(Int)
    case presetCancel
    /// Applies the preset of this name ("Folder · Name") to the selected photos.
    case presetNamed(String)
    /// Asks for the preset names, without touching the photo.
    case presetNames
    /// Reads a channel's curve: "rgb", "red", "green" or "blue".
    case curveGet(String)
    /// Applies a channel's curve (the last send wins on the plugin side).
    case curveSet(String, [CurvePoint])
    /// Asks the plugin which of these settings exist in this Lightroom version.
    case check([String])

    public var line: String {
        switch self {
        case .hello: "hello"
        case .ping: "ping"
        case .get(let p): "get \(p)"
        case .add(let p, let d): "add \(p) \(format(d))"
        case .set(let p, let v): "set \(p) \(format(v))"
        case .reset(let p): "reset \(p)"
        case .action(let a): "do \(a)"
        case .presetsList: "presets"
        case .presetPreview(let n): "preset-preview \(n)"
        case .presetCommit(let n): "preset-commit \(n)"
        case .presetApply(let n): "preset-apply \(n)"
        case .presetCancel: "preset-cancel"
        case .presetNamed(let n): "preset-name \(n.replacingOccurrences(of: "\n", with: " "))"
        case .presetNames: "preset-names"
        case .curveGet(let c): "curve-get \(c)"
        case .curveSet(let c, let p): "curve-set \(c) \(CurvePoint.encode(p))"
        case .check(let ids): "check \(ids.joined(separator: ","))"
        }
    }
}

/// A message from the plugin.
public enum PluginMessage: Equatable, Sendable {
    case pong
    case module(String)
    case value(String, Double)
    case error(String)
    /// Preview of preset n is applied (a single undoable transaction).
    case previewDone(Int)
    /// Preset names, separated by tabs in the line.
    case presets([String])
    /// Names of all presets (answer to `presetNames`), separated by tabs.
    case presetNames([String])
    /// A channel's curve as read in Lightroom.
    case curve(String, [CurvePoint])
    /// Active develop tool: "loupe", "crop", "masking"…; "none" outside Develop.
    case tool(String)
    /// Real bounds of a setting, according to Lightroom.
    case range(String, Double, Double)
    /// Result of the check: settings found, local settings not testable, settings not found.
    case check(found: Int, untested: Int, missing: [String])
    case unknown(String)

    public init(line raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if line == "presetnames" || line.hasPrefix("presetnames\t") {
            self = .presetNames(line.split(separator: "\t", omittingEmptySubsequences: false).dropFirst().map(String.init))
            return
        }
        if line == "presets" || line.hasPrefix("presets\t") {
            self = .presets(line.split(separator: "\t", omittingEmptySubsequences: false).dropFirst().map(String.init))
            return
        }
        let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
        switch parts.first {
        case "pong":
            self = .pong
        case "module" where parts.count >= 2:
            self = .module(parts[1])
        case "value" where parts.count == 3:
            if let v = Double(parts[2]) { self = .value(parts[1], v) } else { self = .unknown(line) }
        case "tool" where parts.count >= 2:
            self = .tool(parts[1])
        case "check":
            let t = line.split(separator: " ").map(String.init)
            if t.count >= 4, let f = Int(t[1]), let u = Int(t[2]) {
                self = .check(found: f, untested: u, missing: t[3] == "-" ? [] : t[3].split(separator: ",").map(String.init))
            } else { self = .unknown(line) }
        case "range" where parts.count == 3:
            let b = parts[2].split(separator: " ").compactMap { Double($0) }
            if b.count == 2 { self = .range(parts[1], b[0], b[1]) } else { self = .unknown(line) }
        case "curve" where parts.count == 3:
            self = .curve(parts[1], CurvePoint.decode(parts[2]))
        case "preview-done" where parts.count >= 2:
            if let n = Int(parts[1]) { self = .previewDone(n) } else { self = .unknown(line) }
        case "error":
            self = .error(String(line.dropFirst("error".count)).trimmingCharacters(in: .whitespaces))
        default:
            self = .unknown(line)
        }
    }
}

/// Splits a byte stream into complete lines.
public struct LineSplitter: Sendable {
    private var buffer = Data()
    public init() {}

    public mutating func feed(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if !line.isEmpty { lines.append(line) }
        }
        return lines
    }
}

/// Short number, decimal point, no exotic notation.
func format(_ v: Double) -> String {
    let s = String(format: "%.6g", v)
    return s == "-0" ? "0" : s
}
