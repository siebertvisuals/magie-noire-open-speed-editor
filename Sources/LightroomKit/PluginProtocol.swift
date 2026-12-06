import Foundation

/// Les ports du plugin Lightroom (voir lightroom/SpeedToolbox.lrplugin/Init.lua).
public enum PluginPorts {
    /// L'app écrit les commandes ici.
    public static let commands: UInt16 = 58761
    /// L'app lit les événements ici.
    public static let events: UInt16 = 58762
}

/// Une commande pour le plugin.
public enum PluginCommand: Equatable, Sendable {
    case hello
    case ping
    case get(String)
    case add(String, Double)
    case set(String, Double)
    case reset(String)
    /// Action ponctuelle du plugin : « rating 3 », « pick », « next »…
    case action(String)
    /// Demande la liste des préréglages et fige les réglages d'origine de la photo.
    case presetsList
    /// 0 = réglages d'origine, n = n-ième préréglage de la liste (aperçu en direct).
    case presetPreview(Int)
    case presetCommit
    /// Applique le n-ième préréglage de la liste (sans aperçu préalable).
    case presetApply(Int)
    case presetCancel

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
        case .presetCommit: "preset-commit"
        case .presetApply(let n): "preset-apply \(n)"
        case .presetCancel: "preset-cancel"
        }
    }
}

/// Un message du plugin.
public enum PluginMessage: Equatable, Sendable {
    case pong
    case module(String)
    case value(String, Double)
    case error(String)
    /// Noms des préréglages, séparés par des tabulations dans la ligne.
    case presets([String])
    case unknown(String)

    public init(line raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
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
        case "error":
            self = .error(String(line.dropFirst("error".count)).trimmingCharacters(in: .whitespaces))
        default:
            self = .unknown(line)
        }
    }
}

/// Coupe un flux d'octets en lignes complètes.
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

/// Nombre court, point décimal, sans notation exotique.
func format(_ v: Double) -> String {
    let s = String(format: "%.6g", v)
    return s == "-0" ? "0" : s
}
