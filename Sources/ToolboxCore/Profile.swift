import Foundation
import SpeedEditorKit

/// Ce que fait une touche dans un profil.
public struct KeyBinding: Codable, Equatable, Sendable {
    public var press: ActionSpec?
    public var double: ActionSpec?
    public var long: ActionSpec?

    public init(press: ActionSpec? = nil, double: ActionSpec? = nil, long: ActionSpec? = nil) {
        self.press = press; self.double = double; self.long = long
    }
}

/// Touche tenue + autre touche.
public struct Combo: Codable, Equatable, Sendable {
    public var held: String
    public var key: String
    public var action: ActionSpec

    public init(held: String, key: String, action: ActionSpec) {
        self.held = held; self.key = key; self.action = action
    }

    enum CodingKeys: String, CodingKey { case held, key, action = "do" }
}

public struct Profile: Codable, Equatable, Sendable {
    public var name: String
    /// Identifiants des apps (bundle ID). Vide = profil « Global ».
    public var apps: [String]
    /// Affiche le Panneau flottant (profils Lightroom).
    public var panel: Bool
    public var wheel: WheelRole
    /// Touches, par leur nom imprimé : « CAM 1 », « TRIM IN »…
    public var keys: [String: KeyBinding]
    public var combos: [Combo]
    /// Menus rapides : entrées « action | libellé », « - » pour un séparateur.
    public var menus: [String: [String]]
    /// Modules Lightroom où ce profil s'applique (« library », « develop »…). Vide = tous :
    /// c'est ce qui permet des « couches » automatiques selon le module.
    public var modules: [String]

    public init(name: String, apps: [String] = [], modules: [String] = [], panel: Bool = false, wheel: WheelRole = .scroll,
                keys: [String: KeyBinding] = [:], combos: [Combo] = [], menus: [String: [String]] = [:]) {
        self.name = name; self.apps = apps; self.modules = modules; self.panel = panel; self.wheel = wheel
        self.keys = keys; self.combos = combos; self.menus = menus
    }

    enum CodingKeys: String, CodingKey { case name, apps, panel, wheel, keys, combos, menus, modules }

    /// Les anciennes configurations n'ont pas de « modules » : on tolère.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        apps = try c.decode([String].self, forKey: .apps)
        panel = try c.decode(Bool.self, forKey: .panel)
        wheel = try c.decode(WheelRole.self, forKey: .wheel)
        keys = try c.decode([String: KeyBinding].self, forKey: .keys)
        combos = try c.decode([Combo].self, forKey: .combos)
        menus = try c.decode([String: [String]].self, forKey: .menus)
        modules = try c.decodeIfPresent([String].self, forKey: .modules) ?? []
    }

    public func binding(_ key: Key) -> KeyBinding? { keys[key.label] }

    public func combo(held: Key, key: Key) -> ActionSpec? {
        combos.first { $0.held == held.label && $0.key == key.label }?.action
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var doubleDelay: TimeInterval
    public var longDelay: TimeInterval
    public var hideDelay: TimeInterval
    public var pauseWhenResolveRuns: Bool
    /// Préréglages : applique chaque préréglage en direct pendant le parcours (annulable).
    public var presetPreview: Bool
    /// Préréglages favoris (« dossier · nom »), dans l'ordre où Lightroom les liste.
    public var favoritePresets: [String] = []
    /// Taille des panneaux flottants (1 = taille d'origine) et leur placement : « anchored » (à gauche, déplaçables, position mémorisée) ou « mouse » (près de la souris).
    public var panelScale: Double = 0.8
    public var panelPlacement: String = "anchored"
    /// Le Panneau flottant suit l'outil Lightroom (Masques, Recadrage).
    public var autoToolPanels: Bool
    /// Après une note, un drapeau ou un rejet, passe tout de suite à la photo suivante.
    public var autoAdvance: Bool
    /// Classement du mixage HSL dans le panneau : « kind » (par réglage) ou « color » (par couleur).
    public var hslLayout: String
    /// Veille : l'appareil ne fait rien (touches, molette, LED) quand l'app au premier plan n'a aucun profil.
    public var sleepWhenIdle: Bool
    /// Mini-HUD de la couche active : « auto » (au changement de couche et pouce tenu), « always » ou « off ».
    public var hudMode: String
    /// Macros : nom → étapes (« key:⌘C », « wait:200 », « text:… », « lr:… »…).
    public var macros: [String: [String]]
    public var profiles: [Profile]
    /// Panneaux personnalisés ; absent = panneaux par défaut.
    public var panels: [PanelDef]?

    public var effectivePanels: [PanelDef] { panels ?? Catalog.develop.map(PanelDef.init) }
    public var groups: [ParamGroup] { panels?.map(\.group) ?? Catalog.develop }

    public init(doubleDelay: TimeInterval = 0.3, longDelay: TimeInterval = 0.45, hideDelay: TimeInterval = 2,
                pauseWhenResolveRuns: Bool = true, presetPreview: Bool = false, autoToolPanels: Bool = true, autoAdvance: Bool = false, hslLayout: String = "kind", sleepWhenIdle: Bool = false, hudMode: String = "auto", macros: [String: [String]] = [:], profiles: [Profile], panels: [PanelDef]? = nil) {
        self.panels = panels
        self.doubleDelay = doubleDelay; self.longDelay = longDelay; self.hideDelay = hideDelay
        self.pauseWhenResolveRuns = pauseWhenResolveRuns; self.presetPreview = presetPreview; self.autoToolPanels = autoToolPanels; self.autoAdvance = autoAdvance; self.hslLayout = hslLayout; self.sleepWhenIdle = sleepWhenIdle; self.hudMode = hudMode; self.macros = macros; self.profiles = profiles
    }

    enum CodingKeys: String, CodingKey {
        case doubleDelay, longDelay, hideDelay, pauseWhenResolveRuns, presetPreview, favoritePresets, panelScale, panelPlacement, autoToolPanels, autoAdvance, hslLayout, sleepWhenIdle, hudMode, macros, profiles, panels
    }

    /// Les anciennes configurations n'ont pas de « macros » : on tolère.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        doubleDelay = try c.decode(TimeInterval.self, forKey: .doubleDelay)
        longDelay = try c.decode(TimeInterval.self, forKey: .longDelay)
        hideDelay = try c.decode(TimeInterval.self, forKey: .hideDelay)
        pauseWhenResolveRuns = try c.decode(Bool.self, forKey: .pauseWhenResolveRuns)
        presetPreview = try c.decodeIfPresent(Bool.self, forKey: .presetPreview) ?? false
        favoritePresets = try c.decodeIfPresent([String].self, forKey: .favoritePresets) ?? []
        panelScale = try c.decodeIfPresent(Double.self, forKey: .panelScale) ?? 0.8
        panelPlacement = try c.decodeIfPresent(String.self, forKey: .panelPlacement) ?? "anchored"
        autoToolPanels = try c.decodeIfPresent(Bool.self, forKey: .autoToolPanels) ?? true
        autoAdvance = try c.decodeIfPresent(Bool.self, forKey: .autoAdvance) ?? false
        hslLayout = try c.decodeIfPresent(String.self, forKey: .hslLayout) ?? "kind"
        sleepWhenIdle = try c.decodeIfPresent(Bool.self, forKey: .sleepWhenIdle) ?? false
        hudMode = try c.decodeIfPresent(String.self, forKey: .hudMode) ?? "auto"
        macros = try c.decodeIfPresent([String: [String]].self, forKey: .macros) ?? [:]
        profiles = try c.decode([Profile].self, forKey: .profiles)
        panels = try c.decodeIfPresent([PanelDef].self, forKey: .panels)
    }

    /// Noms de touches inconnus ou actions illisibles, pour prévenir l'utilisateur.
    public func problems() -> [String] {
        let names = Set(Key.allCases.map(\.label))
        var out: [String] = []
        for (name, steps) in macros {
            for s in steps {
                guard let spec = ActionSpec(s) else { out.append("Macro \(name) : étape illisible « \(s) »"); continue }
                if case .macro(let m) = spec.action, !macros.keys.contains(m) { out.append("Macro \(name) : macro inconnue « \(m) »") }
            }
        }
        for p in profiles {
            for k in p.keys.keys where !names.contains(k) { out.append("\(p.name) : touche inconnue « \(k) »") }
            for c in p.combos {
                for k in [c.held, c.key] where !names.contains(k) { out.append("\(p.name) : touche inconnue « \(k) »") }
            }
            for (id, items) in p.menus {
                for i in items where i != "-" && ActionSpec(i) == nil { out.append("\(p.name), menu \(id) : « \(i) »") }
            }
        }
        return out
    }

    /// Après une mise à jour : ajoute les touches, menus et macros des réglages par
    /// défaut qui manquent, sans toucher à ce que l'utilisateur a réglé.
    public func addingMissingDefaults(from defaults: Config = .defaults) -> (config: Config, added: Int) {
        var out = self
        var added = 0
        for d in defaults.profiles {
            guard let i = out.profiles.firstIndex(where: { $0.name == d.name }) else { continue }
            for (k, b) in d.keys where out.profiles[i].keys[k] == nil { out.profiles[i].keys[k] = b; added += 1 }
            for (k, m) in d.menus where out.profiles[i].menus[k] == nil { out.profiles[i].menus[k] = m; added += 1 }
            for c in d.combos where !out.profiles[i].combos.contains(where: { $0.held == c.held && $0.key == c.key }) {
                out.profiles[i].combos.append(c); added += 1
            }
        }
        for (k, m) in defaults.macros where out.macros[k] == nil { out.macros[k] = m; added += 1 }
        return (out, added)
    }

    public static func load(from url: URL) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(self).write(to: url, options: .atomic)
    }
}

// MARK: Configuration par défaut (d'après la maquette « Carte des touches »)

private func b(_ press: String? = nil, double: String? = nil, long: String? = nil) -> KeyBinding {
    KeyBinding(press: press.flatMap(ActionSpec.init), double: double.flatMap(ActionSpec.init), long: long.flatMap(ActionSpec.init))
}

public extension Config {
    static let lightroomBundleID = "com.adobe.LightroomClassicCC7"

    static let defaults = Config(macros: [
        // L'outil Recadrage doit être actif pour que ces touches aient leur sens de recadrage.
        "crop-swap": ["lr:tool crop", "wait:80", "key:X"],
        "crop-lock": ["lr:tool crop", "wait:80", "key:A"],
        "crop-grid": ["lr:tool crop", "wait:80", "key:O"],
    ], profiles: [
        Profile(
            name: "Lightroom Classic",
            apps: [lightroomBundleID],
            panel: true,
            wheel: .adjust,
            keys: [
                "ESC": b("escape"),
                "FULL VIEW": b("keymap"),
                "SYNC BIN": b("none"),
                "SMART INSRT": b("key:F | Plein écran"),
                "APPND": b("lr:tool crop"),
                "RIPL O/WR": b("lr:tool masking"),
                "CLOSE UP": b("lr:autotone", long: "lr:reset-all"),
                "PLACE ON TOP": b("lr:toggle-module"),
                "SRC O/WR": b("key:Y | Avant / après"),
                "TRIM IN": b("group:Lumière"),
                "TRIM OUT": b("group:Couleur"),
                "ROLL": b("fine"),
                "SLIP SRC": b("group:Présence"),
                "SLIP DEST": b("group:Détail"),
                "IN": b("key:⌘Z | Annuler"),
                "OUT": b("key:⇧⌘Z | Rétablir"),
                "CUT": b("reset"),
                "CAM 1": b("lr:rating 1", double: "lr:rating 0"),
                "CAM 2": b("lr:rating 2"),
                "CAM 3": b("lr:rating 3"),
                "CAM 4": b("lr:rating 4"),
                "CAM 5": b("lr:rating 5"),
                "CAM 6": b("lr:pick", double: "lr:unflag"),
                "CAM 7": b("lr:reject"),
                "CAM 8": b("key:⇧⌘C | Copier les réglages"),
                "CAM 9": b("menu:lightroom"),
                "DIS": b("presets"),
                "SMTH CUT": b("preset:apply"),
                "STOP/PLAY": b("panel"),
                "SOURCE": b("lr:previous"),
                "TIMELINE": b("lr:next"),
                "SHTL": b("wheel:adjust"),
                "JOG": b("wheel:navigate"),
                "SCRL": b("wheel:scroll"),
                "TRANS DUR": b("group:Calibrage"),
                "LIVE O/WR": b("wheelhold:navigate"),
                "SNAP": b("group:Étalonnage"),
                "SPLIT": b("group:Courbe"),
                "TRANS": b("group:Recadrage"),
                "VIDEO ONLY": b("lr:rotate left | Pivoter à gauche"),
                "AUDIO ONLY": b("group:Luminance"),
                "RIPL DEL": b("group:Teinte"),
                "AUDIO LEVEL": b("group:Saturation"),
            ],
            combos: [
                Combo(held: "SYNC BIN", key: "CAM 8", action: ActionSpec("key:⇧⌘V | Coller les réglages")!),
                Combo(held: "SYNC BIN", key: "CAM 1", action: ActionSpec("lr:label red")!),
                Combo(held: "SYNC BIN", key: "CAM 2", action: ActionSpec("lr:label yellow")!),
                Combo(held: "SYNC BIN", key: "CAM 3", action: ActionSpec("lr:label green")!),
                Combo(held: "SYNC BIN", key: "CAM 4", action: ActionSpec("lr:label blue")!),
                Combo(held: "SYNC BIN", key: "CAM 5", action: ActionSpec("lr:label purple")!),
                Combo(held: "SYNC BIN", key: "CAM 6", action: ActionSpec("lr:label none")!),
                Combo(held: "SNAP", key: "CAM 1", action: ActionSpec("grade | Roues d'étalonnage")!),
                Combo(held: "SNAP", key: "CAM 2", action: ActionSpec("curve | Courbe des tonalités")!),
                Combo(held: "TRANS", key: "CAM 1", action: ActionSpec("lr:rotate left | Pivoter à gauche")!),
                Combo(held: "TRANS", key: "CAM 2", action: ActionSpec("lr:rotate right | Pivoter à droite")!),
                Combo(held: "TRANS", key: "CAM 3", action: ActionSpec("macro:crop-swap | Inverser le ratio")!),
                Combo(held: "TRANS", key: "CAM 4", action: ActionSpec("macro:crop-lock | Verrouiller le ratio")!),
                Combo(held: "TRANS", key: "CAM 5", action: ActionSpec("macro:crop-grid | Grille de recadrage")!),
                Combo(held: "TRANS", key: "CAM 6", action: ActionSpec("key:⌥⌘R | Réinitialiser le recadrage")!),
                Combo(held: "TRANS", key: "CAM 7", action: ActionSpec("menu:crop | Formats")!),
            ],
            menus: [
                "crop": [
                    "lr:crop-ratio original | Format d'origine",
                    "-",
                    "lr:crop-ratio 1:1 | 1 × 1",
                    "lr:crop-ratio 4:5 | 4 × 5",
                    "lr:crop-ratio 5:7 | 5 × 7",
                    "lr:crop-ratio 2:3 | 2 × 3",
                    "lr:crop-ratio 3:4 | 3 × 4",
                    "lr:crop-ratio 16:9 | 16 × 9",
                    "lr:crop-ratio 16:10 | 16 × 10",
                    "lr:crop-ratio 1.91:1 | 1,91 × 1",
                ],
                "lightroom": [
                    "key:⌥⇧⌘E | Exporter (réglages précédents)",
                    "key:⇧⌘C | Copier les réglages",
                    "key:⇧⌘V | Coller les réglages",
                    "key:⇧⌘S | Synchroniser les réglages",
                    "-",
                    "key:⌘' | Créer une copie virtuelle",
                    "key:⌘E | Ouvrir dans Photoshop",
                    "-",
                    "lr:reset-all",
                    "profile:next",
                ],
            ]
        ),
        Profile(
            name: "Global",
            wheel: .scroll,
            keys: [
                "ESC": b("key:esc | Échap"),
                "FULL VIEW": b("keymap"),
                "IN": b("key:⌘Z | Annuler"),
                "OUT": b("key:⇧⌘Z | Rétablir"),
                "SOURCE": b("key:← | Précédent"),
                "TIMELINE": b("key:→ | Suivant"),
                "SHTL": b("wheel:adjust"),
                "JOG": b("wheel:navigate"),
                "SCRL": b("wheel:scroll"),
                "CAM 9": b("menu:global"),
                "TRANS DUR": b("profile:next"),
            ],
            menus: [
                "global": [
                    "key:⌘C | Copier",
                    "key:⌘V | Coller",
                    "-",
                    "key:⌘Z | Annuler",
                    "key:⇧⌘Z | Rétablir",
                ],
            ]
        ),
    ])
}
