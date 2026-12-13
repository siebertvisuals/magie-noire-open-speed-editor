import Foundation

/// Interface language. The app's text is written in English in the code;
/// `tr` looks it up in a French table when French is selected.
public enum Language: String, CaseIterable, Sendable {
    case en, fr

    public var displayName: String {
        switch self {
        case .en: "English"
        case .fr: "Français"
        }
    }

    /// French if the Mac's preferred language is French, English otherwise.
    public static var systemDefault: Language {
        Locale.preferredLanguages.first?.hasPrefix("fr") == true ? .fr : .en
    }
}

public enum Loc {
    /// Current language, set from the configuration.
    nonisolated(unsafe) public static var language: Language = .en

    /// Entries with "{}" match any text there ("Profile: {}" matches "Profile: Global").
    private static let patterns: [(regex: NSRegularExpression, french: String)] = frenchTable.compactMap { key, value in
        guard key.contains("{}") else { return nil }
        let escaped = NSRegularExpression.escapedPattern(for: key).replacingOccurrences(of: "\\{\\}", with: "(.*?)")
        guard let re = try? NSRegularExpression(pattern: "^" + escaped + "$", options: [.dotMatchesLineSeparators]) else { return nil }
        return (re, value)
    }

    public static func translate(_ s: String, to lang: Language? = nil) -> String {
        guard (lang ?? language) == .fr else { return s }
        if let v = frenchTable[s] { return v }
        let range = NSRange(s.startIndex..., in: s)
        for (re, french) in patterns {
            guard let m = re.firstMatch(in: s, range: range) else { continue }
            var out = french
            for i in 1..<m.numberOfRanges {
                guard let r = Range(m.range(at: i), in: s) else { continue }
                if let at = out.range(of: "{}") { out.replaceSubrange(at, with: String(s[r])) }
            }
            return out
        }
        return s
    }
}

/// Translates an interface text (a no-op in English). Text without an entry stays as is,
/// so names typed by the user are never touched.
public func tr(_ s: String) -> String { Loc.translate(s) }

/// Same, for a text with "{}" placeholders filled by `args`, in order.
public func tr(_ s: String, _ args: String...) -> String {
    var out = Loc.language == .fr ? (frenchTable[s] ?? s) : s
    for a in args { if let at = out.range(of: "{}") { out.replaceSubrange(at, with: a) } }
    return out
}
