import Foundation

/// Dispositions toutes faites pour Lightroom Classic, applicables depuis les Réglages.
public enum LightroomLayout: String, CaseIterable, Sendable {
    /// Une seule disposition, la même dans tous les modules.
    case classic
    /// Deux couches qui changent toutes seules avec le module : tri en Bibliothèque, retouche en Développement.
    case sortAndEdit

    public var title: String {
        switch self {
        case .classic: "Classique : une seule disposition"
        case .sortAndEdit: "Tri et retouche : couches automatiques selon le module"
        }
    }

    public var detail: String {
        switch self {
        case .classic:
            "Les mêmes touches partout : étoiles sur CAM 1 à 5, groupes de curseurs sur TRIM IN/OUT, SLIP SRC/DEST."
        case .sortAndEdit:
            "La main gauche reste sur le pavé du milieu. Bibliothèque : étoiles en bas, drapeaux au milieu, couleurs en tenant le pouce (STOP/PLAY), vues sur la rangée TRANS. Développement : panneaux Lumière, Couleur, Présence, Détail au milieu, annuler / rétablir en bas, tri en tenant le pouce. STOP/PLAY = photo suivante."
        }
    }

    public var profiles: [Profile] {
        switch self {
        case .classic: Config.defaults.profiles.filter { $0.apps.contains(Config.lightroomBundleID) }
        case .sortAndEdit: [Self.library, Self.develop]
        }
    }

    // MARK: Couche Bibliothèque

    private static func b(_ press: String? = nil, double: String? = nil, long: String? = nil) -> KeyBinding {
        KeyBinding(press: press.map { ActionSpec($0)! }, double: double.map { ActionSpec($0)! }, long: long.map { ActionSpec($0)! })
    }

    /// Les touches communes aux deux couches : mêmes places, mêmes gestes.
    private static func common() -> [String: KeyBinding] {
        [
            "ESC": b("escape"),
            "FULL VIEW": b("keymap"),
            "SYNC BIN": b("key:⇧⌘C | Copier les réglages"),
            "AUDIO LEVEL": b("key:⇧⌘V | Coller les réglages"),
            "SOURCE": b("lr:module library | Bibliothèque"),
            "TIMELINE": b("lr:module develop | Développement"),
            "SHTL": b("wheel:adjust"), "JOG": b("wheel:navigate"), "SCRL": b("wheel:scroll"),
            // Le pouce : photo suivante ; tenu, il change de couche (voir les combinaisons).
            "STOP/PLAY": b("lr:next | Photo suivante"),
        ]
    }

    /// Tri : étoiles en bas et à droite, drapeaux au milieu, précédente en haut à droite.
    private static func sortKeys() -> [String: KeyBinding] {
        [
            "CAM 1": b("lr:rating 1", double: "lr:rating 0"), "CAM 2": b("lr:rating 2"), "CAM 3": b("lr:rating 3"),
            "AUDIO ONLY": b("lr:rating 4"), "VIDEO ONLY": b("lr:rating 5"),
            "CAM 4": b("lr:reject | Rejeter"), "CAM 5": b("lr:unflag | Sans drapeau"), "CAM 6": b("lr:pick | Retenir"),
            "LIVE O/WR": b("lr:previous | Photo précédente"),
        ]
    }

    private static func sortCombos(held: String) -> [Combo] {
        [
            ("CAM 1", "lr:rating 1"), ("CAM 2", "lr:rating 2"), ("CAM 3", "lr:rating 3"),
            ("AUDIO ONLY", "lr:rating 4"), ("VIDEO ONLY", "lr:rating 5"),
            ("CAM 4", "lr:reject | Rejeter"), ("CAM 5", "lr:unflag | Sans drapeau"), ("CAM 6", "lr:pick | Retenir"),
            ("LIVE O/WR", "lr:previous | Photo précédente"),
            ("CAM 7", "lr:rotate left | Pivoter à gauche"), ("CAM 8", "lr:rotate right | Pivoter à droite"),
        ].map { Combo(held: held, key: $0.0, action: ActionSpec($0.1)!) }
    }

    // MARK: Couche Bibliothèque

    static let library: Profile = {
        var keys = common()
        keys.merge(sortKeys()) { $1 }
        keys.merge([
            // Bloc de gauche : organisation, export, réglages rares.
            "SMART INSRT": b("key:B | Collection rapide", double: "key:⌘B | Afficher la collection rapide"),
            "APPND": b("key:⌘G | Empiler"),
            "RIPL O/WR": b("key:⇧⌘G | Dépiler"),
            "CLOSE UP": b("key:Z | Zoom"),
            "PLACE ON TOP": b("key:I | Infos de la vue"),
            "SRC O/WR": b("key:L | Éteindre les lumières"),
            "IN": b("key:⇧⌘E | Exporter…"),
            "OUT": b("key:⌥⇧⌘E | Exporter (réglages précédents)"),
            "TRIM IN": b("key:⌘E | Modifier dans Photoshop"),
            "TRIM OUT": b("key:⇧⌘S | Synchroniser les réglages"),
            "CUT": b("advance"),
            // Rangée des vues, à portée de la main.
            "TRANS": b("key:E | Loupe"),
            "SPLIT": b("key:G | Grille"),
            "SNAP": b("key:C | Comparer"),
            "RIPL DEL": b("key:N | Sélection"),
            // Haut du pavé : rotation et menu.
            "CAM 7": b("lr:rotate left | Pivoter à gauche"),
            "CAM 8": b("lr:rotate right | Pivoter à droite"),
            "CAM 9": b("menu:lightroom"),
        ]) { $1 }
        // Pouce tenu : couleurs, aux places des étoiles.
        let colors: [(String, String)] = [
            ("CAM 1", "lr:label red"), ("CAM 2", "lr:label yellow"), ("CAM 3", "lr:label green"),
            ("AUDIO ONLY", "lr:label blue"), ("VIDEO ONLY", "lr:label purple"), ("CAM 5", "lr:label none | Sans étiquette"),
        ]
        return Profile(
            name: "Tri et retouche · Bibliothèque",
            apps: [Config.lightroomBundleID],
            modules: ["library"],
            panel: true,
            wheel: .navigate,
            keys: keys,
            combos: colors.map { Combo(held: "STOP/PLAY", key: $0.0, action: ActionSpec($0.1)!) },
            menus: ["lightroom": Config.defaults.profiles[0].menus["lightroom"] ?? []]
        )
    }()

    // MARK: Couche Développement

    static let develop: Profile = {
        var keys = common()
        keys.merge([
            // Bloc de gauche : outils (puis on revient à la souris), réglages rares.
            "SMART INSRT": b("lr:tool crop"),
            "APPND": b("lr:tool masking"),
            "RIPL O/WR": b("lr:tool dust | Retouche"),
            "CLOSE UP": b("lr:tool loupe | Fermer l'outil"),
            "PLACE ON TOP": b("key:W | Balance des blancs"),
            "SRC O/WR": b("lr:autotone", long: "lr:reset-all"),
            "IN": b("presets", long: "presets:fav | Préréglages favoris"),
            "OUT": b("menu:crop | Formats de recadrage"),
            "TRIM IN": b("lr:rotate left | Pivoter à gauche"),
            "TRIM OUT": b("lr:rotate right | Pivoter à droite"),
            "ROLL": b("key:J | Écrêtage"),
            "SLIP SRC": b("key:Z | Zoom"),
            "SLIP DEST": b("key:F | Plein écran"),
            "TRANS DUR": b("group:Calibrage"),
            "CUT": b("advance"),
            "DIS": b("value"),
            "SMTH CUT": b("preset:apply"),
            // Rangée des groupes : recadrage et mixage couleur.
            "TRANS": b("group:Recadrage"),
            "SPLIT": b("group:Teinte"),
            "SNAP": b("group:Saturation"),
            "RIPL DEL": b("group:Luminance"),
            // Haut du pavé : courbe, roues, menu ; précision au bout.
            "CAM 7": b("curve | Courbe des tonalités"),
            "CAM 8": b("grade | Roues d'étalonnage"),
            "CAM 9": b("menu:lightroom"),
            "LIVE O/WR": b("fine"),
            // Rangée du milieu : les trois panneaux de tous les jours.
            "CAM 4": b("group:Lumière"),
            "CAM 5": b("group:Couleur"),
            "CAM 6": b("group:Présence"),
            "VIDEO ONLY": b("group:Détail"),
            // Rangée du bas : historique, remise à zéro, avant / après.
            "CAM 1": b("key:⌘Z | Annuler"),
            "CAM 2": b("key:⇧⌘Z | Rétablir"),
            "CAM 3": b("reset"),
            "AUDIO ONLY": b("key:Y | Avant / après"),
        ]) { $1 }
        var combos = sortCombos(held: "STOP/PLAY")
        combos += [
            Combo(held: "TRANS", key: "CAM 1", action: ActionSpec("lr:rotate left | Pivoter à gauche")!),
            Combo(held: "TRANS", key: "CAM 2", action: ActionSpec("lr:rotate right | Pivoter à droite")!),
            Combo(held: "TRANS", key: "CAM 3", action: ActionSpec("macro:crop-swap | Inverser le ratio")!),
            Combo(held: "TRANS", key: "CAM 4", action: ActionSpec("macro:crop-lock | Verrouiller le ratio")!),
            Combo(held: "TRANS", key: "CAM 5", action: ActionSpec("macro:crop-grid | Grille de recadrage")!),
            Combo(held: "TRANS", key: "CAM 6", action: ActionSpec("key:⌥⌘R | Réinitialiser le recadrage")!),
            Combo(held: "TRANS", key: "CAM 7", action: ActionSpec("menu:crop | Formats")!),
            Combo(held: "TRANS", key: "CAM 8", action: ActionSpec("compose | Mode composition")!),
            Combo(held: "TRANS", key: "CAM 9", action: ActionSpec("fullpanel | Panneau complet")!),
            Combo(held: "SPLIT", key: "SNAP", action: ActionSpec("hsl-layout | Classement HSL")!),
        ]
        return Profile(
            name: "Tri et retouche · Développement",
            apps: [Config.lightroomBundleID],
            modules: ["develop"],
            panel: true,
            wheel: .adjust,
            keys: keys,
            combos: combos,
            menus: Config.defaults.profiles[0].menus
        )
    }()
}

public extension Config {
    /// Remplace les profils Lightroom par une disposition toute faite ; les autres profils restent.
    func applying(_ layout: LightroomLayout) -> Config {
        var out = self
        let isLightroom: (Profile) -> Bool = { $0.apps.contains(Config.lightroomBundleID) }
        let at = out.profiles.firstIndex(where: isLightroom) ?? 0
        out.profiles.removeAll(where: isLightroom)
        out.profiles.insert(contentsOf: layout.profiles, at: min(at, out.profiles.count))
        for (k, m) in Config.defaults.macros where out.macros[k] == nil { out.macros[k] = m }
        return out
    }
}
