import AppKit
import SpeedEditorKit
import SwiftUI
import ToolboxCore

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
private let suggestions: [(String, [(String, String)])] = [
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
        ("Pivoter à gauche", "key:⌘["), ("Pivoter à droite", "key:⌘]"),
        ("Outil Recadrage", "lr:tool crop"), ("Outil Masques", "lr:tool masking"), ("Outil Retouche", "lr:tool dust"),
    ]),
    ("Panneau et molette", [
        ("Réinitialiser le curseur", "reset"), ("Valeur d'avant", "origin"), ("Annuler / fermer", "escape"),
        ("Précis (tenir)", "fine"), ("Groupe Lumière (tenir)", "group:Lumière"), ("Groupe Couleur (tenir)", "group:Couleur"),
        ("Groupe Présence (tenir)", "group:Présence"), ("Groupe Détail (tenir)", "group:Détail"),
        ("Groupe Étalonnage (tenir)", "group:Étalonnage"), ("Groupe Courbe (tenir)", "group:Courbe"),
        ("Groupe Recadrage (tenir)", "group:Recadrage"), ("Préréglages", "presets"), ("Appliquer le préréglage", "preset:apply"),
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
                macrosTab.tabItem { Text("Macros") }
                menusTab.tabItem { Text("Menus rapides") }
                generalTab.tabItem { Text("Général") }
            }
            .padding(10)
        }
        .frame(minWidth: 860, minHeight: 600)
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
            Text("Appuyez sur une touche du Speed Editor pour aller à sa ligne (l'appareil ne déclenche rien tant que cette fenêtre est ouverte).")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("Touche").frame(width: 110, alignment: .leading)
                Text("Appui").frame(maxWidth: .infinity, alignment: .leading)
                Text("Double appui").frame(maxWidth: .infinity, alignment: .leading)
                Text("Appui long").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption.weight(.semibold)).padding(.horizontal, 6)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Key.allCases, id: \.rawValue) { key in row(key).id(key.rawValue) }
                    }
                }
                .onChange(of: model.selectedKey) { _, k in
                    if let k { withAnimation { proxy.scrollTo(k.rawValue, anchor: .center) } }
                }
            }
            .id(profileIndex)
            combosSection
        }
    }

    private func row(_ key: Key) -> some View {
        let b = model.config.profiles[profileIndex].keys[key.label]
        let selected = model.selectedKey == key
        return HStack {
            Text(key.label).font(.system(size: 11, weight: .semibold, design: .monospaced))
                .frame(width: 110, alignment: .leading)
            ActionField(placeholder: "—", initial: b?.press?.text ?? "") { spec in setBinding(key) { $0.press = spec } }
            ActionField(placeholder: "—", initial: b?.double?.text ?? "") { spec in setBinding(key) { $0.double = spec } }
            ActionField(placeholder: "—", initial: b?.long?.text ?? "") { spec in setBinding(key) { $0.long = spec } }
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.22) : Color.clear))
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
            Toggle("Laisser le Speed Editor à DaVinci Resolve quand il est ouvert",
                   isOn: Binding(get: { model.config.pauseWhenResolveRuns }, set: { v in model.edit { $0.pauseWhenResolveRuns = v } }))
            if !model.problems.isEmpty {
                Section("Problèmes") { ForEach(model.problems, id: \.self) { Text($0).foregroundStyle(.orange) } }
            }
        }
        .padding(20)
        .frame(maxWidth: 560)
    }

    // MARK: Profils

    private func addProfile() {
        model.edit { c in c.profiles.append(Profile(name: "Nouveau profil")) }
        model.profile = model.config.profiles.count - 1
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
