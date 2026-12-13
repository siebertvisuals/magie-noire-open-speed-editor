import Foundation

/// Rôle de la molette (LED SHTL / JOG / SCRL).
public enum WheelRole: String, Codable, Sendable, CaseIterable {
    case adjust, navigate, scroll

    public var label: String {
        switch self {
        case .adjust: "Molette : réglage"
        case .navigate: "Molette : navigation"
        case .scroll: "Molette : défilement"
        }
    }
}

/// Raccourci clavier décrit par ses caractères : « ⇧⌘C », « ⌘Z », « ← », « F », « esc ».
/// La touche est retrouvée dans la disposition clavier active (AZERTY compris).
public struct Shortcut: Equatable, Sendable {
    public var command = false, shift = false, option = false, control = false
    /// Un caractère (« c », « \\ ») ou une touche nommée (« ← », « esc », « space », « f1 »…).
    public var key: String

    public init?(_ text: String) {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        while let c = rest.first, "⌘⇧⌥⌃".contains(c) {
            switch c {
            case "⌘": command = true
            case "⇧": shift = true
            case "⌥": option = true
            default: control = true
            }
            rest = rest.dropFirst()
        }
        guard !rest.isEmpty else { return nil }
        key = rest.count == 1 ? rest.lowercased() : rest.lowercased()
    }

    public var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
            + (key.count == 1 ? key.uppercased() : key)
    }
}

/// Ce que fait une touche. S'écrit en texte dans la configuration :
///
///     lr:rating 3          commande du plugin Lightroom (voir Init.lua, « do »)
///     key:⇧⌘C              raccourci clavier
///     reset / origin       réinitialiser le curseur / revenir à la valeur d'avant
///     escape               fermer un menu, annuler un choix, sinon « origin »
///     group:Lumière        (tenir) choisir un curseur du groupe
///     fine                 (tenir) réglage précis
///     keymap               (tenir) Carte des touches
///     wheel:navigate       rôle de la molette (appui)
///     wheelhold:navigate   (tenir) rôle de la molette le temps de l'appui
///     menu:lightroom       Menu rapide
///     macro:nom            suite d'actions définie dans « macros » de la configuration
///     wait:200             (dans une macro) pause en millisecondes
///     text:Bonjour         (dans une macro) saisie de texte
///     open:https://…       ouvrir une app, un fichier ou une URL
///     profile:next         profil suivant pour cette app
///     presets              parcourir les préréglages Lightroom (la molette choisit, rien n'est appliqué)
///     param:<id>           règle directement ce curseur (ex. param:Exposure2012)
///     lrmenu:A>B>C         clique cette commande dans les menus de Lightroom (accessibilité requise)
///     applypreset:<nom>    applique un préréglage (« Dossier · Nom ») aux photos sélectionnées
///     presets:fav          parcourir seulement les préréglages favoris (DIS les ajoute ou les retire pendant le parcours)
///     fullpanel            Panneau de développement complet : tous les curseurs dans l'ordre de Lightroom, à survoler
///     compose              Mode composition : angle, déplacement, zoom du cadre ; CAM 1 à 7 choisissent la ligne
///     preset:apply         pendant le parcours : appliquer le préréglage en surbrillance
///     curve                Courbe des tonalités : points à la molette (voir CurveEditor)
///     grade                Roues d'étalonnage : teinte, saturation, luminance par roue
///     panel                épingler / libérer le Panneau flottant
///     none                 rien (touche réservée aux combinaisons)
///
/// Un libellé peut suivre après « | » : `key:⌘Z | Annuler`.
public enum Action: Equatable, Sendable {
    case lightroom(String)
    case shortcut(Shortcut)
    case reset, origin, escape
    case group(String)
    case fine, keyMap, panel, nextProfile, presets, presetApply, curve, grade, autoAdvance, value, hslLayout, presetsFavorites, compose, fullPanel, none
    case wheel(WheelRole)
    case wheelWhileHeld(WheelRole)
    case menu(String)
    case macro(String)
    case wait(Int)          // millisecondes, dans une macro
    case text(String)       // saisie de texte
    case open(String)       // app, fichier ou URL
    case param(String)      // un curseur précis, réglé directement à la molette
    case lrMenu(String)     // une commande des menus de Lightroom : « Photo>Rotation>Pivoter à gauche »
    case applyPreset(String) // un préréglage par son nom (« Dossier · Nom »), sur les photos sélectionnées

    public init?(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        func arg(_ prefix: String) -> String? {
            t.hasPrefix(prefix) ? String(t.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces) : nil
        }
        if let a = arg("lr:"), !a.isEmpty { self = .lightroom(a) }
        else if let a = arg("key:"), let s = Shortcut(a) { self = .shortcut(s) }
        else if let a = arg("group:"), !a.isEmpty { self = .group(a) }
        else if let a = arg("wheel:"), let r = WheelRole(rawValue: a) { self = .wheel(r) }
        else if let a = arg("wheelhold:"), let r = WheelRole(rawValue: a) { self = .wheelWhileHeld(r) }
        else if let a = arg("menu:"), !a.isEmpty { self = .menu(a) }
        else if let a = arg("macro:"), !a.isEmpty { self = .macro(a) }
        else if let a = arg("wait:"), let ms = Int(a), ms >= 0 { self = .wait(ms) }
        else if t.hasPrefix("text:") { self = .text(String(t.dropFirst(5))) }
        else if let a = arg("open:"), !a.isEmpty { self = .open(a) }
        else if let a = arg("param:"), !a.isEmpty { self = .param(a) }
        else if let a = arg("lrmenu:"), !a.isEmpty { self = .lrMenu(a) }
        else if let a = arg("applypreset:"), !a.isEmpty { self = .applyPreset(a) }
        else {
            switch t {
            case "reset": self = .reset
            case "origin": self = .origin
            case "escape": self = .escape
            case "fine": self = .fine
            case "keymap": self = .keyMap
            case "panel": self = .panel
            case "profile:next": self = .nextProfile
            case "presets": self = .presets
            case "preset:apply": self = .presetApply
            case "presets:fav": self = .presetsFavorites
            case "compose": self = .compose
            case "fullpanel": self = .fullPanel
            case "curve": self = .curve
            case "grade": self = .grade
            case "advance": self = .autoAdvance
            case "value": self = .value
            case "hsl-layout": self = .hslLayout
            case "none", "": self = .none
            default: return nil
            }
        }
    }

    /// Actions qui agissent tant que la touche est tenue.
    public var isHold: Bool {
        switch self {
        case .group, .fine, .keyMap, .wheelWhileHeld: true
        default: false
        }
    }

    /// Libellé par défaut, en français.
    public var label: String {
        switch self {
        case .lightroom(let c): Self.lightroomLabel(c)
        case .shortcut(let s): s.display
        case .reset: "Réinitialiser le curseur"
        case .origin: "Valeur d'avant le réglage"
        case .escape: "Annuler / fermer"
        case .group(let g): "\(g) · tenir"
        case .fine: "Précis (tenir)"
        case .keyMap: "Carte des touches (tenir)"
        case .panel: "Panneau : épingler"
        case .nextProfile: "Profil suivant"
        case .presets: "Préréglages"
        case .presetApply: "Appliquer le préréglage"
        case .presetsFavorites: "Préréglages favoris"
        case .compose: "Mode composition"
        case .fullPanel: "Panneau de développement complet"
        case .curve: "Courbe des tonalités"
        case .grade: "Roues d'étalonnage"
        case .autoAdvance: "Avance auto après note"
        case .value: "Saisir une valeur"
        case .hslLayout: "Classement HSL"
        case .none: ""
        case .wheel(let r): r.label
        case .wheelWhileHeld(let r): r.label + " (tenir)"
        case .menu: "Menu rapide"
        case .macro(let m): "Macro \(m)"
        case .wait(let ms): "Attendre \(ms) ms"
        case .text(let t): "Texte « \(t) »"
        case .open(let o): "Ouvrir \(o)"
        case .param(let id): "Curseur : \(Catalog.param(id)?.name ?? id)"
        case .lrMenu(let path): path.split(separator: ">").last.map(String.init) ?? path
        case .applyPreset(let n): "Préréglage : \(n.components(separatedBy: " · ").last ?? n)"
        }
    }

    static func lightroomLabel(_ c: String) -> String {
        let p = c.split(separator: " ").map(String.init)
        let a = p.count > 1 ? p[1] : ""
        switch p.first ?? "" {
        case "rating": return a == "0" ? "Sans étoile" : (a == "1" ? "1 étoile" : "\(a) étoiles")
        case "pick": return "Retenir"
        case "reject": return "Rejeter"
        case "unflag": return "Sans marquage"
        case "label":
            let names = ["red": "rouge", "yellow": "jaune", "green": "vert", "blue": "bleu", "purple": "violet", "none": "aucun"]
            return "Libellé \(names[a] ?? a)"
        case "next": return "Photo suivante"
        case "previous": return "Photo précédente"
        case "toggle-module": return "Biblio. / Dév."
        case "module": return a == "develop" ? "Développement" : (a == "library" ? "Bibliothèque" : a)
        case "autotone": return "Réglages auto"
        case "tool":
            return ["crop": "Recadrage", "masking": "Masques", "loupe": "Loupe", "dust": "Retouche", "redeye": "Yeux rouges"][a] ?? a
        case "reset-all": return "Tout réinitialiser"
        case "rotate": return a == "left" ? "Pivoter à gauche" : "Pivoter à droite"
        case "crop-ratio": return a == "original" ? "Format d'origine" : "Recadrer en \(a.replacingOccurrences(of: ":", with: " × "))"
        default: return c
        }
    }
}

/// Action et libellé tels qu'écrits dans la configuration.
public struct ActionSpec: Equatable, Sendable, Codable {
    public let action: Action
    public let label: String

    public init?(_ text: String) {
        let parts = text.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let a = Action(parts.first ?? "") else { return nil }
        action = a
        label = parts.count > 1 && !parts[1].isEmpty ? parts[1] : a.label
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let spec = ActionSpec(s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Action inconnue : \(s)"))
        }
        self = spec
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(text)
    }

    /// Forme texte (pour réécrire la configuration).
    public var text: String {
        let base: String = switch action {
        case .lightroom(let c): "lr:\(c)"
        case .shortcut(let s): "key:\(s.display)"
        case .reset: "reset"
        case .origin: "origin"
        case .escape: "escape"
        case .group(let g): "group:\(g)"
        case .fine: "fine"
        case .keyMap: "keymap"
        case .panel: "panel"
        case .nextProfile: "profile:next"
        case .presets: "presets"
        case .presetApply: "preset:apply"
        case .presetsFavorites: "presets:fav"
        case .compose: "compose"
        case .fullPanel: "fullpanel"
        case .curve: "curve"
        case .grade: "grade"
        case .autoAdvance: "advance"
        case .value: "value"
        case .hslLayout: "hsl-layout"
        case .none: "none"
        case .wheel(let r): "wheel:\(r.rawValue)"
        case .wheelWhileHeld(let r): "wheelhold:\(r.rawValue)"
        case .menu(let m): "menu:\(m)"
        case .macro(let m): "macro:\(m)"
        case .wait(let ms): "wait:\(ms)"
        case .text(let t): "text:\(t)"
        case .open(let o): "open:\(o)"
        case .param(let id): "param:\(id)"
        case .lrMenu(let p): "lrmenu:\(p)"
        case .applyPreset(let n): "applypreset:\(n)"
        }
        return label == action.label ? base : "\(base) | \(label)"
    }
}
