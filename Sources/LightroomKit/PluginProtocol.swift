import Foundation

/// Les ports du plugin Lightroom (voir lightroom/SpeedToolbox.lrplugin/Init.lua).
public enum PluginPorts {
    /// L'app écrit les commandes ici.
    public static let commands: UInt16 = 58761
    /// L'app lit les événements ici.
    public static let events: UInt16 = 58762
}

/// Point d'une courbe des tonalités, de 0 à 255 sur les deux axes.
public struct CurvePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    /// « 0,0;128,140;255,255 » (sans espace : une seule étiquette dans la ligne).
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
    /// Valide l'aperçu : le n-ième préréglage est appliqué aussi aux autres photos sélectionnées.
    case presetCommit(Int)
    /// Applique le n-ième préréglage de la liste (sans aperçu préalable).
    case presetApply(Int)
    case presetCancel
    /// Applique aux photos sélectionnées le préréglage de ce nom (« Dossier · Nom »).
    case presetNamed(String)
    /// Demande les noms des préréglages, sans toucher à la photo.
    case presetNames
    /// Lit la courbe d'un canal : « rgb », « red », « green » ou « blue ».
    case curveGet(String)
    /// Applique la courbe d'un canal (le dernier envoi gagne côté plugin).
    case curveSet(String, [CurvePoint])
    /// Demande au plugin lesquels de ces réglages existent dans cette version de Lightroom.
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

/// Un message du plugin.
public enum PluginMessage: Equatable, Sendable {
    case pong
    case module(String)
    case value(String, Double)
    case error(String)
    /// L'aperçu du préréglage n est appliqué (une seule transaction annulable).
    case previewDone(Int)
    /// Noms des préréglages, séparés par des tabulations dans la ligne.
    case presets([String])
    /// Noms de tous les préréglages (réponse à `presetNames`), séparés par des tabulations.
    case presetNames([String])
    /// Courbe d'un canal telle que lue dans Lightroom.
    case curve(String, [CurvePoint])
    /// Outil de développement actif : « loupe », « crop », « masking »… ; « none » hors Développement.
    case tool(String)
    /// Bornes réelles d'un réglage, d'après Lightroom.
    case range(String, Double, Double)
    /// Résultat de la vérification : réglages trouvés, réglages locaux non testables, réglages introuvables.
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
