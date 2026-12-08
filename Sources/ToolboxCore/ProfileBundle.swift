import Foundation

/// Fichier d'échange de profils : un ou plusieurs profils et les macros qu'ils utilisent.
public struct ProfileBundle: Codable, Equatable, Sendable {
    public static let format = "speed-toolbox-profiles"
    public var format: String
    public var version: Int
    public var profiles: [Profile]
    public var macros: [String: [String]]

    public init(profiles: [Profile], macros: [String: [String]] = [:]) {
        self.format = Self.format
        self.version = 1
        self.profiles = profiles
        self.macros = macros
    }

    public enum ImportError: Error, Equatable, LocalizedError {
        case notABundle, empty
        public var errorDescription: String? {
            switch self {
            case .notABundle: "Ce fichier n'est pas un export de profils Speed Toolbox."
            case .empty: "Ce fichier ne contient aucun profil."
            }
        }
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> ProfileBundle {
        guard let b = try? JSONDecoder().decode(ProfileBundle.self, from: data), b.format == Self.format else {
            throw ImportError.notABundle
        }
        guard !b.profiles.isEmpty else { throw ImportError.empty }
        return b
    }
}

public extension Config {
    /// Profils choisis, avec les macros qu'ils appellent (« macro:nom »).
    func exportBundle(profiles indices: [Int]) -> ProfileBundle {
        let chosen = indices.filter { profiles.indices.contains($0) }.map { profiles[$0] }
        var used: Set<String> = []
        func scan(_ s: ActionSpec?) { if case .macro(let name)? = s?.action { used.insert(name) } }
        for p in chosen {
            for b in p.keys.values { scan(b.press); scan(b.double); scan(b.long) }
            for c in p.combos { scan(c.action) }
        }
        return ProfileBundle(profiles: chosen, macros: macros.filter { used.contains($0.key) })
    }

    /// Ajoute les profils importés (nom suffixé si déjà pris) et les macros absentes.
    func importing(_ bundle: ProfileBundle) -> Config {
        var out = self
        for var p in bundle.profiles {
            let base = p.name
            var n = 2
            while out.profiles.contains(where: { $0.name == p.name }) { p.name = "\(base) (\(n))"; n += 1 }
            out.profiles.append(p)
        }
        for (k, m) in bundle.macros where out.macros[k] == nil { out.macros[k] = m }
        return out
    }
}
