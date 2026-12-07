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
            "Bibliothèque : étoiles sur IN à ROLL, couleurs sur SLIP SRC à SMTH CUT, pick/reject, vues, collection rapide, piles, rotation, export. Développement : CAM 1 à 9 ouvrent les panneaux dans l'ordre de Lightroom, plus courbe, roues, masques, retouche, recadrage ; tenir LIVE O/WR donne le tri (étoiles, drapeaux, couleurs, photo suivante)."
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

    static let library = Profile(
        name: "Tri et retouche · Bibliothèque",
        apps: [Config.lightroomBundleID],
        modules: ["library"],
        panel: true,
        wheel: .navigate,
        keys: [
            "ESC": b("escape"),
            "FULL VIEW": b("keymap"),
            // Bloc haut gauche : drapeaux, puis vues.
            "SMART INSRT": b("lr:pick | Retenir"),
            "APPND": b("lr:reject | Rejeter"),
            "RIPL O/WR": b("lr:unflag | Sans drapeau"),
            "CLOSE UP": b("key:E | Loupe"),
            "PLACE ON TOP": b("key:G | Grille"),
            "SRC O/WR": b("key:C | Comparer"),
            // Rangée du milieu : sélection et organisation.
            "TRANS": b("key:N | Sélection"),
            "SPLIT": b("key:B | Collection rapide", double: "key:⌘B | Afficher la collection rapide"),
            "SNAP": b("key:⌘G | Empiler", double: "key:⇧⌘G | Dépiler"),
            "RIPL DEL": b("key:Z | Zoom"),
            // Réglages : copier, coller.
            "SYNC BIN": b("key:⇧⌘C | Copier les réglages"),
            "AUDIO LEVEL": b("key:⇧⌘V | Coller les réglages", double: "key:⇧⌘S | Synchroniser les réglages"),
            // Étoiles : cinq touches voisines.
            "IN": b("lr:rating 1", double: "lr:rating 0"),
            "OUT": b("lr:rating 2"),
            "TRIM IN": b("lr:rating 3"),
            "TRIM OUT": b("lr:rating 4"),
            "ROLL": b("lr:rating 5"),
            // Couleurs.
            "SLIP SRC": b("lr:label red"),
            "SLIP DEST": b("lr:label yellow"),
            "TRANS DUR": b("lr:label green"),
            "CUT": b("lr:label blue"),
            "DIS": b("lr:label purple"),
            "SMTH CUT": b("lr:label none | Sans étiquette"),
            // Pavé central : pivoter, exporter, affichage.
            "CAM 1": b("lr:rotate left | Pivoter à gauche"),
            "CAM 2": b("lr:rotate right | Pivoter à droite"),
            "CAM 3": b("key:⌘E | Modifier dans Photoshop"),
            "CAM 4": b("lr:module develop | Développement"),
            "CAM 5": b("key:⌥⇧⌘E | Exporter (réglages précédents)"),
            "CAM 6": b("key:⇧⌘E | Exporter…"),
            "CAM 7": b("key:I | Infos de la vue"),
            "CAM 8": b("key:L | Éteindre les lumières"),
            "CAM 9": b("menu:lightroom"),
            // Colonne de droite : photo par photo, défilement.
            "LIVE O/WR": b("wheelhold:scroll"),
            "VIDEO ONLY": b("lr:previous | Photo précédente"),
            "AUDIO ONLY": b("lr:next | Photo suivante"),
            "STOP/PLAY": b("panel"),
            // Modules.
            "SOURCE": b("lr:module library | Bibliothèque"),
            "TIMELINE": b("lr:module develop | Développement"),
            // Molette : défilement rapide, photo par photo, réglage.
            "SHTL": b("wheel:adjust"), "JOG": b("wheel:navigate"), "SCRL": b("wheel:scroll"),
        ],
        combos: [],
        menus: ["lightroom": Config.defaults.profiles[0].menus["lightroom"] ?? []]
    )

    // MARK: Couche Développement

    static let develop = Profile(
        name: "Tri et retouche · Développement",
        apps: [Config.lightroomBundleID],
        modules: ["develop"],
        panel: true,
        wheel: .adjust,
        keys: [
            "ESC": b("escape"),
            "FULL VIEW": b("keymap"),
            // Outils : recadrage, masques, retouche, et retour à la loupe.
            "SMART INSRT": b("key:F | Plein écran"),
            "APPND": b("lr:tool crop"),
            "RIPL O/WR": b("lr:tool masking"),
            "CLOSE UP": b("lr:autotone", long: "lr:reset-all"),
            "PLACE ON TOP": b("lr:tool loupe | Fermer l'outil"),
            "SRC O/WR": b("key:Y | Avant / après"),
            "VIDEO ONLY": b("lr:tool dust | Retouche", double: "key:O | Superposition"),
            // Copier / coller les réglages : appui, puis appui long.
            "SYNC BIN": b("key:⇧⌘C | Copier les réglages", long: "key:⇧⌘V | Coller les réglages"),
            // Tenir LIVE O/WR : la touche devient un Maj de tri (étoiles, drapeaux, couleurs).
            "LIVE O/WR": b("none | Tri : tenir + une touche"),
            // Bloc du bas à gauche : historique, éditeurs spéciaux, précision.
            "IN": b("key:⌘Z | Annuler"),
            "OUT": b("key:⇧⌘Z | Rétablir"),
            "TRIM IN": b("curve"),
            "TRIM OUT": b("grade"),
            "ROLL": b("fine"),
            "SLIP SRC": b("key:W | Balance des blancs", double: "key:J | Écrêtage"),
            "SLIP DEST": b("menu:crop | Formats de recadrage"),
            "TRANS DUR": b("lr:rotate right | Pivoter à droite", double: "lr:rotate left | Pivoter à gauche"),
            "CUT": b("reset"),
            "DIS": b("presets"),
            "SMTH CUT": b("preset:apply"),
            // Rangée des groupes : recadrage, courbe, étalonnage, mixage.
            "TRANS": b("group:Recadrage"),
            "SPLIT": b("group:Courbe | Courbe (curseurs)"),
            "SNAP": b("group:Étalonnage"),
            "RIPL DEL": b("group:Teinte"),
            "AUDIO LEVEL": b("group:Saturation"),
            "AUDIO ONLY": b("group:Luminance"),
            // Pavé central : panneaux dans l'ordre de Lightroom (tenir + molette).
            "CAM 1": b("group:Lumière | Base"),
            "CAM 2": b("curve | Courbe des tonalités"),
            "CAM 3": b("group:Teinte | Mixage couleur"),
            "CAM 4": b("group:Étalonnage"),
            "CAM 5": b("group:Détail"),
            "CAM 6": b("group:Présence"),
            "CAM 7": b("group:Recadrage | Transformation"),
            "CAM 8": b("group:Couleur"),
            "CAM 9": b("menu:lightroom"),
            "STOP/PLAY": b("panel"),
            // Modules.
            "SOURCE": b("lr:module library | Bibliothèque"),
            "TIMELINE": b("lr:module develop | Développement"),
            "SHTL": b("wheel:adjust"), "JOG": b("wheel:navigate"), "SCRL": b("wheel:scroll"),
        ],
        combos: [
            Combo(held: "TRANS", key: "CAM 1", action: ActionSpec("lr:rotate left | Pivoter à gauche")!),
            Combo(held: "TRANS", key: "CAM 2", action: ActionSpec("lr:rotate right | Pivoter à droite")!),
            Combo(held: "TRANS", key: "CAM 3", action: ActionSpec("macro:crop-swap | Inverser le ratio")!),
            Combo(held: "TRANS", key: "CAM 4", action: ActionSpec("macro:crop-lock | Verrouiller le ratio")!),
            Combo(held: "TRANS", key: "CAM 5", action: ActionSpec("macro:crop-grid | Grille de recadrage")!),
            Combo(held: "TRANS", key: "CAM 6", action: ActionSpec("key:⌥⌘R | Réinitialiser le recadrage")!),
            Combo(held: "TRANS", key: "CAM 7", action: ActionSpec("menu:crop | Formats")!),
            Combo(held: "SNAP", key: "CAM 1", action: ActionSpec("grade | Roues d'étalonnage")!),
            // Tri sans quitter le Développement : LIVE O/WR tenu + une touche.
            Combo(held: "LIVE O/WR", key: "CAM 1", action: ActionSpec("lr:rating 1")!),
            Combo(held: "LIVE O/WR", key: "CAM 2", action: ActionSpec("lr:rating 2")!),
            Combo(held: "LIVE O/WR", key: "CAM 3", action: ActionSpec("lr:rating 3")!),
            Combo(held: "LIVE O/WR", key: "CAM 4", action: ActionSpec("lr:rating 4")!),
            Combo(held: "LIVE O/WR", key: "CAM 5", action: ActionSpec("lr:rating 5")!),
            Combo(held: "LIVE O/WR", key: "CAM 6", action: ActionSpec("lr:pick | Retenir")!),
            Combo(held: "LIVE O/WR", key: "CAM 7", action: ActionSpec("lr:reject | Rejeter")!),
            Combo(held: "LIVE O/WR", key: "CAM 8", action: ActionSpec("lr:unflag | Sans drapeau")!),
            Combo(held: "LIVE O/WR", key: "CAM 9", action: ActionSpec("lr:rating 0 | Sans étoile")!),
            Combo(held: "LIVE O/WR", key: "SLIP SRC", action: ActionSpec("lr:label red")!),
            Combo(held: "LIVE O/WR", key: "SLIP DEST", action: ActionSpec("lr:label yellow")!),
            Combo(held: "LIVE O/WR", key: "TRANS DUR", action: ActionSpec("lr:label green")!),
            Combo(held: "LIVE O/WR", key: "CUT", action: ActionSpec("lr:label blue")!),
            Combo(held: "LIVE O/WR", key: "DIS", action: ActionSpec("lr:label purple")!),
            Combo(held: "LIVE O/WR", key: "SMTH CUT", action: ActionSpec("lr:label none | Sans étiquette")!),
            Combo(held: "LIVE O/WR", key: "IN", action: ActionSpec("lr:next | Photo suivante")!),
            Combo(held: "LIVE O/WR", key: "OUT", action: ActionSpec("lr:previous | Photo précédente")!),
        ],
        menus: Config.defaults.profiles[0].menus
    )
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
