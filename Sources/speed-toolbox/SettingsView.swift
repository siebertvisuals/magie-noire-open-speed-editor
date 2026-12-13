import AppKit
import SpeedEditorKit
import SwiftUI
import ToolboxCore
import UniformTypeIdentifiers

/// Données de la fenêtre de réglages : une copie de la configuration, écrite
/// seulement quand on enregistre.
final class SettingsModel: ObservableObject {
    @Published var config: Config
    @Published var profile = 0
    @Published var selectedKey: Key?
    @Published var dirty = false
    var onSave: (Config) -> Void = { _ in }

    init(config: Config) { self.config = config }

    func load(_ c: Config) {
        config = c
        profile = min(profile, max(0, c.profiles.count - 1))
        dirty = false
    }

    func edit(_ change: (inout Config) -> Void) {
        change(&config)
        dirty = true
    }

    func save() {
        onSave(config)
        dirty = false
    }

    var problems: [String] { config.problems() }
}

/// Suggestions d'actions, pour ne pas avoir à connaître la syntaxe par cœur.
let suggestions: [(String, [(String, String)])] = [
    ("Lightroom : tri", [
        ("1 étoile", "lr:rating 1"), ("2 étoiles", "lr:rating 2"), ("3 étoiles", "lr:rating 3"),
        ("4 étoiles", "lr:rating 4"), ("5 étoiles", "lr:rating 5"), ("Sans étoile", "lr:rating 0"),
        ("Retenir", "lr:pick"), ("Rejeter", "lr:reject"), ("Sans marquage", "lr:unflag"),
        ("Libellé rouge", "lr:label red"), ("Libellé jaune", "lr:label yellow"), ("Libellé vert", "lr:label green"),
        ("Libellé bleu", "lr:label blue"), ("Libellé violet", "lr:label purple"), ("Sans libellé", "lr:label none"),
    ]),
    ("Lightroom : navigation", [
        ("Photo suivante", "lr:next"), ("Photo précédente", "lr:previous"),
        ("Biblio. / Dév.", "lr:toggle-module"), ("Bibliothèque", "lr:module library"), ("Développement", "lr:module develop"),
    ]),
    ("Lightroom : réglages", [
        ("Réglages auto", "lr:autotone"), ("Tout réinitialiser", "lr:reset-all"),
        ("Pivoter à gauche", "lr:rotate left"), ("Pivoter à droite", "lr:rotate right"),
        ("Outil Recadrage", "lr:tool crop"), ("Outil Masques", "lr:tool masking"), ("Outil Retouche", "lr:tool dust"),
    ]),
    ("Panneau et molette", [
        ("Réinitialiser le curseur", "reset"), ("Valeur d'avant", "origin"), ("Annuler / fermer", "escape"),
        ("Précis (tenir)", "fine"), ("Groupe Lumière (tenir)", "group:Lumière"), ("Groupe Couleur (tenir)", "group:Couleur"),
        ("Groupe Présence (tenir)", "group:Présence"), ("Groupe Détail (tenir)", "group:Détail"),
        ("Groupe Étalonnage (tenir)", "group:Étalonnage"), ("Groupe Courbe (tenir)", "group:Courbe"),
        ("Groupe Recadrage (tenir)", "group:Recadrage"), ("Préréglages", "presets"), ("Préréglages favoris", "presets:fav"), ("Mode composition", "compose"), ("Panneau de développement complet", "fullpanel"), ("Appliquer le préréglage", "preset:apply"), ("Courbe des tonalités", "curve"), ("Roues d'étalonnage", "grade"),
        ("Molette : réglage", "wheel:adjust"), ("Molette : navigation", "wheel:navigate"), ("Molette : défilement", "wheel:scroll"),
        ("Navigation (tenir)", "wheelhold:navigate"), ("Panneau épinglé", "panel"),
    ]),
    ("Application", [
        ("Carte des touches (tenir)", "keymap"), ("Profil suivant", "profile:next"),
        ("Menu rapide…", "menu:lightroom"), ("Macro…", "macro:nom"), ("Raccourci…", "key:⌘Z"),
        ("Texte…", "text:Bonjour"), ("Ouvrir…", "open:https://"), ("Rien", "none"),
    ]),
]

/// Champ d'action : validé à la frappe, rouge tant que le texte n'est pas compris.
private struct ActionField: View {
    let placeholder: String
    let initial: String
    let commit: (ActionSpec?) -> Void
    @State private var text = ""
    @State private var valid = true
    @State private var library = false

    var body: some View {
        HStack(spacing: 2) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(valid ? Color.clear : Color.red, lineWidth: 1.5))
                .onChange(of: text) { _, new in
                    let t = new.trimmingCharacters(in: .whitespaces)
                    if t.isEmpty { valid = true; commit(nil) }
                    else if let spec = ActionSpec(t) { valid = true; commit(spec) }
                    else { valid = false }
                }
            Button { library = true } label: { Image(systemName: "books.vertical") }
                .buttonStyle(.borderless).help("Bibliothèque d'actions : curseurs, menus de Lightroom, préréglages…")
                .sheet(isPresented: $library) { ActionLibraryView(onPick: { text = $0 }, close: { library = false }) }
            Menu {
                ForEach(suggestions, id: \.0) { group in
                    Menu(group.0) {
                        ForEach(group.1, id: \.1) { item in Button(item.0) { text = item.1 } }
                    }
                }
                Divider()
                Button("Effacer") { text = "" }
            } label: { Image(systemName: "chevron.down.circle") }
                .menuStyle(.borderlessButton).frame(width: 26)
        }
        .onAppear { text = initial }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Profil", selection: $model.profile) {
                    ForEach(Array(model.config.profiles.enumerated()), id: \.offset) { i, p in Text(p.name).tag(i) }
                }
                .frame(width: 280)
                Button("Nouveau profil") { addProfile() }
                Button("Dupliquer") { duplicateProfile() }
                Button("Supprimer") { deleteProfile() }
                    .disabled(model.config.profiles.count <= 1)
                Menu("Échanger") {
                    Button("Exporter ce profil…") { exportProfiles(all: false) }
                    Button("Exporter tous les profils…") { exportProfiles(all: true) }
                    Divider()
                    Button("Importer des profils…") { importProfiles() }
                }
                .menuStyle(.borderlessButton).fixedSize()
                Spacer()
                if !model.problems.isEmpty {
                    Label("\(model.problems.count) problème(s)", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).help(model.problems.joined(separator: "\n"))
                }
                Button("Enregistrer") { model.save() }
                    .keyboardShortcut("s")
                    .disabled(!model.dirty)
                    .buttonStyle(.borderedProminent)
            }
            .padding(12)
            Divider()
            TabView {
                keysTab.tabItem { Text("Touches") }
                panelsTab.tabItem { Text("Panneaux") }
                macrosTab.tabItem { Text("Macros") }
                menusTab.tabItem { Text("Menus rapides") }
                generalTab.tabItem { Text("Général") }
            }
            .padding(10)
        }
        .frame(minWidth: 960, minHeight: 820)
    }

    // MARK: Touches

    private var profileIndex: Int { min(model.profile, max(0, model.config.profiles.count - 1)) }

    private var keysTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                TextField("Nom du profil", text: Binding(
                    get: { model.config.profiles[profileIndex].name },
                    set: { v in model.edit { $0.profiles[profileIndex].name = v } }))
                    .frame(width: 220)
                Toggle("Panneau flottant (Lightroom)", isOn: Binding(
                    get: { model.config.profiles[profileIndex].panel },
                    set: { v in model.edit { $0.profiles[profileIndex].panel = v } }))
                Picker("Molette", selection: Binding(
                    get: { model.config.profiles[profileIndex].wheel },
                    set: { v in model.edit { $0.profiles[profileIndex].wheel = v } })) {
                    ForEach(WheelRole.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .frame(width: 260)
            }
            HStack {
                Text("Apps (identifiants, séparés par une virgule ; vide = Global)").font(.caption).foregroundStyle(.secondary)
                TextField("com.adobe.LightroomClassicCC7", text: Binding(
                    get: { model.config.profiles[profileIndex].apps.joined(separator: ", ") },
                    set: { v in
                        model.edit { $0.profiles[profileIndex].apps = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                    }))
            }
            HStack {
                Text("Modules Lightroom (library, develop… ; vide = tous)").font(.caption).foregroundStyle(.secondary)
                TextField("develop", text: Binding(
                    get: { model.config.profiles[profileIndex].modules.joined(separator: ", ") },
                    set: { v in
                        model.edit { $0.profiles[profileIndex].modules = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty } }
                    }))
            }
            Text("Cliquez une touche, ou appuyez dessus sur le Speed Editor (il ne déclenche rien tant que cette fenêtre est ouverte).")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    SpeedEditorLayout(scale: 0.78, wheel: {
                        Text("Molette").font(.system(size: 11)).foregroundStyle(Color(white: 0.5))
                    }) { key, size in
                        let b = model.config.profiles[profileIndex].keys[key.label]
                        let extra = [b?.double.map { "×2 \($0.label)" }, b?.long.map { "long \($0.label)" }]
                            .compactMap { $0 }.joined(separator: " · ")
                        KeyCap(key: key, size: size, main: b?.press?.label ?? "", extra: extra.isEmpty ? nil : extra,
                               hold: b?.press?.action.isHold ?? false, selected: model.selectedKey == key)
                            .onTapGesture { model.selectedKey = key }
                    }
                    .frame(maxWidth: .infinity)
                    keyEditor
                    combosSection
                }
                .padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder private var keyEditor: some View {
        if let key = model.selectedKey {
            let b = model.config.profiles[profileIndex].keys[key.label]
            VStack(alignment: .leading, spacing: 6) {
                Text(key.label).font(.system(size: 13, weight: .semibold, design: .monospaced))
                HStack(alignment: .top, spacing: 10) {
                    editorField("Appui", b?.press) { spec in setBinding(key) { $0.press = spec } }
                    editorField("Double appui", b?.double) { spec in setBinding(key) { $0.double = spec } }
                    editorField("Appui long", b?.long) { spec in setBinding(key) { $0.long = spec } }
                }
            }
            .id(key.rawValue)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
        } else {
            Text("Cliquez une touche du dessin, ou appuyez dessus sur le Speed Editor, pour la configurer.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func editorField(_ title: String, _ spec: ActionSpec?, _ commit: @escaping (ActionSpec?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold))
            ActionField(placeholder: "—", initial: spec?.text ?? "", commit: commit)
        }
        .frame(maxWidth: .infinity)
    }

    private func setBinding(_ key: Key, _ change: (inout KeyBinding) -> Void) {
        model.edit { c in
            var b = c.profiles[profileIndex].keys[key.label] ?? KeyBinding()
            change(&b)
            if b.press == nil && b.double == nil && b.long == nil {
                c.profiles[profileIndex].keys[key.label] = nil
            } else {
                c.profiles[profileIndex].keys[key.label] = b
            }
        }
    }

    private var combosSection: some View {
        DisclosureGroup("Combinaisons (touche tenue + autre touche) : \(model.config.profiles[profileIndex].combos.count)") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(model.config.profiles[profileIndex].combos.enumerated()), id: \.offset) { i, c in
                    HStack {
                        keyPicker(c.held) { v in model.edit { $0.profiles[profileIndex].combos[i].held = v } }
                        Text("+")
                        keyPicker(c.key) { v in model.edit { $0.profiles[profileIndex].combos[i].key = v } }
                        ActionField(placeholder: "action", initial: c.action.text) { spec in
                            if let spec { model.edit { $0.profiles[profileIndex].combos[i].action = spec } }
                        }
                        Button { model.edit { $0.profiles[profileIndex].combos.remove(at: i) } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                Button("Ajouter une combinaison") {
                    model.edit { $0.profiles[profileIndex].combos.append(Combo(held: Key.syncBin.label, key: Key.cam1.label, action: ActionSpec("none")!)) }
                }
            }
            .padding(.top, 4)
        }
        .frame(maxHeight: 190)
    }

    private func keyPicker(_ current: String, _ set: @escaping (String) -> Void) -> some View {
        Picker("", selection: Binding(get: { current }, set: set)) {
            ForEach(Key.allCases, id: \.rawValue) { Text($0.label).tag($0.label) }
        }
        .labelsHidden().frame(width: 150)
    }

    // MARK: Panneaux

    @State private var panelIndex = 0

    /// Modifie les panneaux (la liste par défaut est copiée dans la configuration à la première modification).
    private func editPanels(_ change: @escaping (inout [PanelDef]) -> Void) {
        model.edit { c in
            var p = c.effectivePanels
            change(&p)
            c.panels = p
        }
    }

    /// Touche qui ouvre le panneau dans le profil affiché, d'après « group:nom ».
    private func openingKey(of label: String) -> Key? {
        model.config.profiles[profileIndex].keys.first { $0.value.press?.text == "group:\(label)" }
            .flatMap { entry in Key.allCases.first { $0.label == entry.key } }
    }

    @State private var showAddParam = false
    @State private var paramSearch = ""

    private func setOpeningKey(_ name: String, for label: String) {
        model.edit { c in
            for (k, b) in c.profiles[profileIndex].keys where b.press?.text == "group:\(label)" {
                var nb = b; nb.press = nil
                c.profiles[profileIndex].keys[k] = (nb.double == nil && nb.long == nil) ? nil : nb
            }
            if !name.isEmpty {
                var b = c.profiles[profileIndex].keys[name] ?? KeyBinding()
                b.press = ActionSpec("group:\(label)")
                c.profiles[profileIndex].keys[name] = b
            }
        }
    }

    private func rename(panel i: Int, from old: String, to v: String) {
        model.edit { c in
            var all = c.effectivePanels
            all[i].label = v
            c.panels = all
            for pi in c.profiles.indices {
                for (k, var b) in c.profiles[pi].keys where b.press?.text == "group:\(old)" {
                    b.press = ActionSpec("group:\(v)")
                    c.profiles[pi].keys[k] = b
                }
            }
        }
    }

    private func fmt(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

    private var panelsTab: some View {
        let panels = model.config.effectivePanels
        let i = min(panelIndex, max(0, panels.count - 1))
        return HStack(alignment: .top, spacing: 0) {
            // Liste des panneaux
            VStack(spacing: 0) {
                List(selection: Binding(get: { Optional(i) }, set: { panelIndex = $0 ?? 0 })) {
                    ForEach(Array(panels.enumerated()), id: \.offset) { n, p in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.label).font(.system(size: 13, weight: .semibold))
                            HStack(spacing: 6) {
                                Text("\(p.params.count) curseur\(p.params.count > 1 ? "s" : "")")
                                if let k = openingKey(of: p.label) {
                                    Text(k.label).font(.system(size: 9, weight: .medium, design: .monospaced))
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                                }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                        .tag(n)
                    }
                    .onMove { from, to in
                        editPanels { $0.move(fromOffsets: from, toOffset: to) }
                        if let f = from.first { panelIndex = f < to ? to - 1 : to }
                    }
                }
                .listStyle(.sidebar)
                Divider()
                HStack(spacing: 4) {
                    Button {
                        editPanels { $0.append(PanelDef(label: "Panneau \($0.count + 1)", params: [])) }
                        panelIndex = panels.count
                    } label: { Label("Nouveau", systemImage: "plus") }
                    Spacer()
                    Button {
                        editPanels { if $0.count > 1 { $0.remove(at: i) } }
                        panelIndex = max(0, i - 1)
                    } label: { Image(systemName: "trash") }
                    .help("Supprimer ce panneau")
                    .disabled(panels.count <= 1)
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
            .frame(width: 220)
            Divider()
            if panels.indices.contains(i) { panelEditor(panels[i], index: i) } else { Spacer() }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
        .padding(.top, 6)
    }

    private func panelEditor(_ p: PanelDef, index i: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Nom du panneau", text: Binding(get: { p.label }, set: { rename(panel: i, from: p.label, to: $0) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .semibold))
                Text("Un panneau est un groupe de curseurs que tu règles à la molette.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Image(systemName: "hand.tap").foregroundStyle(.secondary)
                Text("S'ouvre en tenant")
                Picker("", selection: Binding(get: { openingKey(of: p.label)?.label ?? "" },
                                              set: { setOpeningKey($0, for: p.label) })) {
                    Text("Aucune touche").tag("")
                    ForEach(Key.allCases, id: \.rawValue) { Text($0.label).tag($0.label) }
                }
                .labelsHidden().frame(width: 170)
                Text("dans le profil « \(model.config.profiles[profileIndex].name) »")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.08)))

            HStack {
                Text("Curseurs").font(.headline)
                Spacer()
                Button { paramSearch = ""; showAddParam = true } label: { Label("Ajouter un curseur", systemImage: "plus.circle.fill") }
                    .popover(isPresented: $showAddParam, arrowEdge: .bottom) { addParamPicker(panel: i, current: p) }
            }
            if p.params.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text("Aucun curseur").font(.headline)
                    Text("Ajoute des curseurs Lightroom : exposition, teintes, mixage couleur…")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(p.params.enumerated()), id: \.offset) { n, d in
                        HStack(spacing: 10) {
                            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                            Text("\(n + 1)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(d.name).font(.system(size: 13, weight: .medium))
                                Text("\(d.id) · \(fmt(d.min)) à \(fmt(d.max))")
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { editPanels { $0[i].params.remove(at: n) } } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Retirer ce curseur")
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { from, to in editPanels { $0[i].params.move(fromOffsets: from, toOffset: to) } }
                }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                Text("Glisse les lignes pour changer l'ordre.").font(.caption).foregroundStyle(.secondary)
            }
            if model.config.panels != nil {
                Button("Revenir aux panneaux par défaut") { model.edit { $0.panels = nil }; panelIndex = 0 }
                    .buttonStyle(.link).font(.caption)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func addParamPicker(panel i: Int, current p: PanelDef) -> some View {
        let q = paramSearch.trimmingCharacters(in: .whitespaces).lowercased()
        let have = Set(p.params.map(\.id))
        return VStack(spacing: 0) {
            TextField("Rechercher un curseur", text: $paramSearch)
                .textFieldStyle(.roundedBorder).padding(10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(Catalog.known, id: \.0) { cat in
                        let items = cat.1.filter { q.isEmpty || $0.name.lowercased().contains(q) || cat.0.lowercased().contains(q) }
                        if !items.isEmpty {
                            Section {
                                ForEach(items, id: \.id) { param in
                                    Button {
                                        if !have.contains(param.id) { editPanels { $0[i].params.append(ParamDef(param)) } }
                                    } label: {
                                        HStack {
                                            Text(param.name)
                                            Spacer()
                                            if have.contains(param.id) { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                                        }
                                        .contentShape(Rectangle())
                                        .padding(.horizontal, 12).padding(.vertical, 5)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } header: {
                                Text(cat.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(.horizontal, 12).padding(.vertical, 4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.bar)
                            }
                        }
                    }
                }
            }
        }
        .frame(width: 300, height: 380)
    }

    // MARK: Macros

    @State private var macroName: String?

    private var macrosTab: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading) {
                List(model.config.macros.keys.sorted(), id: \.self, selection: $macroName) { Text($0) }
                HStack {
                    Button("Nouvelle") {
                        var n = 1
                        while model.config.macros["macro\(n)"] != nil { n += 1 }
                        let name = "macro\(n)"
                        model.edit { $0.macros[name] = ["key:⌘C"] }
                        macroName = name
                    }
                    Button("Supprimer") {
                        if let m = macroName { model.edit { $0.macros[m] = nil }; macroName = nil }
                    }.disabled(macroName == nil)
                }
            }
            .frame(width: 200)
            VStack(alignment: .leading, spacing: 6) {
                if let m = macroName, model.config.macros[m] != nil {
                    Text("Une étape par ligne : key:⌘C · lr:rating 3 · wait:200 · text:Bonjour · open:https://… · macro:autre")
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: Binding(
                        get: { (model.config.macros[m] ?? []).joined(separator: "\n") },
                        set: { v in model.edit { $0.macros[m] = v.split(separator: "\n", omittingEmptySubsequences: true).map(String.init) } }))
                        .font(.system(size: 13, design: .monospaced))
                        .border(Color.gray.opacity(0.4))
                    Text("Pour la lancer : mettez « macro:\(m) » sur une touche.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Choisissez ou créez une macro.").foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }

    // MARK: Menus rapides

    @State private var menuName: String?

    private var menusTab: some View {
        let menus = model.config.profiles[profileIndex].menus
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading) {
                List(menus.keys.sorted(), id: \.self, selection: $menuName) { Text($0) }
                HStack {
                    Button("Nouveau") {
                        var n = 1
                        while menus["menu\(n)"] != nil { n += 1 }
                        let name = "menu\(n)"
                        model.edit { $0.profiles[profileIndex].menus[name] = ["key:⌘C | Copier"] }
                        menuName = name
                    }
                    Button("Supprimer") {
                        if let m = menuName { model.edit { $0.profiles[profileIndex].menus[m] = nil }; menuName = nil }
                    }.disabled(menuName == nil)
                }
            }
            .frame(width: 200)
            VStack(alignment: .leading, spacing: 6) {
                if let m = menuName, menus[m] != nil {
                    Text("Une entrée par ligne : action | libellé. « - » = séparateur.").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: Binding(
                        get: { (menus[m] ?? []).joined(separator: "\n") },
                        set: { v in model.edit { $0.profiles[profileIndex].menus[m] = v.split(separator: "\n", omittingEmptySubsequences: true).map(String.init) } }))
                        .font(.system(size: 13, design: .monospaced))
                        .border(Color.gray.opacity(0.4))
                    Text("Pour l'ouvrir : mettez « menu:\(m) » sur une touche.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Choisissez ou créez un menu (propre au profil « \(model.config.profiles[profileIndex].name) »).").foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }

    // MARK: Général

    private var generalTab: some View {
        Form {
            Slider(value: Binding(get: { model.config.doubleDelay }, set: { v in model.edit { $0.doubleDelay = v } }), in: 0.15...0.6) {
                Text("Double appui : \(Int(model.config.doubleDelay * 1000)) ms")
            }
            Slider(value: Binding(get: { model.config.longDelay }, set: { v in model.edit { $0.longDelay = v } }), in: 0.25...1.0) {
                Text("Appui long : \(Int(model.config.longDelay * 1000)) ms")
            }
            Slider(value: Binding(get: { model.config.hideDelay }, set: { v in model.edit { $0.hideDelay = v } }), in: 0.5...6) {
                Text("Le panneau se masque après : \(String(format: "%.1f", model.config.hideDelay)) s")
            }
            Toggle("Préréglages : aperçu en direct pendant le parcours (sinon rien n'est appliqué avant la touche d'application)",
                   isOn: Binding(get: { model.config.presetPreview }, set: { v in model.edit { $0.presetPreview = v } }))
            Toggle("Le panneau flottant suit l'outil Lightroom (Masques : réglages locaux ; Recadrage : angle)",
                   isOn: Binding(get: { model.config.autoToolPanels }, set: { v in model.edit { $0.autoToolPanels = v } }))
            Toggle("Passer à la photo suivante après une note, un drapeau ou un rejet",
                   isOn: Binding(get: { model.config.autoAdvance }, set: { v in model.edit { $0.autoAdvance = v } }))
            Picker("Mixage HSL dans le panneau", selection: Binding(get: { model.config.hslLayout }, set: { v in model.edit { $0.hslLayout = v } })) {
                Text("Par réglage : Teinte, Saturation, Luminance").tag("kind")
                Text("Par couleur : Rouge, Orange, Jaune…").tag("color")
            }
            Slider(value: Binding(get: { model.config.panelScale }, set: { v in model.edit { $0.panelScale = (v * 20).rounded() / 20 } }), in: 0.6...1.2) {
                Text("Taille des panneaux flottants : \(Int(model.config.panelScale * 100)) %")
            }
            Picker("Placement des panneaux", selection: Binding(get: { model.config.panelPlacement }, set: { v in model.edit { $0.panelPlacement = v } })) {
                Text("À gauche de l'écran, déplaçables (la position est retenue)").tag("anchored")
                Text("Près de la souris").tag("mouse")
            }
            Button("Replacer les panneaux à leur place d'origine") { OverlayPanel<ToastView>.resetSavedPositions() }
            Picker("Mini-HUD de la couche active", selection: Binding(get: { model.config.hudMode }, set: { v in model.edit { $0.hudMode = v } })) {
                Text("Discret : au changement de couche et pouce tenu").tag("auto")
                Text("Toujours affiché dans Lightroom").tag("always")
                Text("Jamais").tag("off")
            }
            Toggle("Couper la liaison avec le Speed Editor quand aucune app avec un profil n'est ouverte",
                   isOn: Binding(get: { model.config.sleepWhenIdle }, set: { v in model.edit { $0.sleepWhenIdle = v } }))
            Toggle("Laisser le Speed Editor à DaVinci Resolve quand il est ouvert",
                   isOn: Binding(get: { model.config.pauseWhenResolveRuns }, set: { v in model.edit { $0.pauseWhenResolveRuns = v } }))
            Section("Disposition Lightroom") {
                ForEach(LightroomLayout.allCases, id: \.rawValue) { layout in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(layout.title).font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button("Appliquer…") { applyLayout(layout) }
                        }
                        Text(layout.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
                Text("Remplace les profils Lightroom ; une copie de ta configuration est gardée à côté du fichier.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !model.problems.isEmpty {
                Section("Problèmes") { ForEach(model.problems, id: \.self) { Text($0).foregroundStyle(.orange) } }
            }
        }
        .padding(20)
        .frame(maxWidth: 560)
    }

    // MARK: Dispositions

    private func applyLayout(_ layout: LightroomLayout) {
        let alert = NSAlert()
        alert.messageText = "Appliquer « \(layout.title) » ?"
        alert.informativeText = "Les profils Lightroom actuels sont remplacés (une copie de la configuration est gardée). Pense à Enregistrer ensuite."
        alert.addButton(withTitle: "Appliquer")
        alert.addButton(withTitle: "Annuler")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let url = AppDelegate.configURL
        if FileManager.default.fileExists(atPath: url.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backup = url.deletingLastPathComponent().appendingPathComponent("config.backup-\(stamp).json")
            try? FileManager.default.copyItem(at: url, to: backup)
        }
        model.edit { $0 = $0.applying(layout) }
        model.profile = 0
    }

    // MARK: Profils

    private func addProfile() {
        model.edit { c in c.profiles.append(Profile(name: "Nouveau profil")) }
        model.profile = model.config.profiles.count - 1
    }

    private func exportProfiles(all: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = (all ? "Speed Toolbox profils" : model.config.profiles[profileIndex].name) + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let indices = all ? Array(model.config.profiles.indices) : [profileIndex]
        do { try model.config.exportBundle(profiles: indices).encoded().write(to: url, options: .atomic) }
        catch { NSAlert(error: error).runModal() }
    }

    private func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let bundle = try ProfileBundle.decode(Data(contentsOf: url))
            let before = model.config.profiles.count
            model.edit { $0 = $0.importing(bundle) }
            model.profile = before
        } catch { NSAlert(error: error).runModal() }
    }

    private func duplicateProfile() {
        model.edit { c in
            var p = c.profiles[profileIndex]
            p.name += " (copie)"
            c.profiles.append(p)
        }
        model.profile = model.config.profiles.count - 1
    }

    private func deleteProfile() {
        guard model.config.profiles.count > 1 else { return }
        let i = profileIndex
        model.edit { $0.profiles.remove(at: i) }
        model.profile = max(0, i - 1)
    }
}
