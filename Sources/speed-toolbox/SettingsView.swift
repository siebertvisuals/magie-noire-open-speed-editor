import AppKit
import SpeedEditorKit
import SwiftUI
import ToolboxCore
import UniformTypeIdentifiers

/// Settings window data: a copy of the configuration, written
/// only when saving.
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

/// Action suggestions, so you do not have to know the syntax by heart.
let suggestions: [(String, [(String, String)])] = [
    ("Lightroom: culling", [
        ("1 star", "lr:rating 1"), ("2 stars", "lr:rating 2"), ("3 stars", "lr:rating 3"),
        ("4 stars", "lr:rating 4"), ("5 stars", "lr:rating 5"), ("No stars", "lr:rating 0"),
        ("Pick", "lr:pick"), ("Reject", "lr:reject"), ("Unflag", "lr:unflag"),
        ("Red label", "lr:label red"), ("Yellow label", "lr:label yellow"), ("Green label", "lr:label green"),
        ("Blue label", "lr:label blue"), ("Purple label", "lr:label purple"), ("No label", "lr:label none"),
    ]),
    ("Lightroom: navigation", [
        ("Next photo", "lr:next"), ("Previous photo", "lr:previous"),
        ("Library / Develop", "lr:toggle-module"), ("Library", "lr:module library"), ("Develop", "lr:module develop"),
    ]),
    ("Lightroom: settings", [
        ("Auto settings", "lr:autotone"), ("Reset all", "lr:reset-all"),
        ("Rotate left", "lr:rotate left"), ("Rotate right", "lr:rotate right"),
        ("Crop tool", "lr:tool crop"), ("Masking tool", "lr:tool masking"), ("Spot removal tool", "lr:tool dust"),
    ]),
    ("Panel and wheel", [
        ("Reset slider", "reset"), ("Previous value", "origin"), ("Cancel / close", "escape"),
        ("Fine (hold)", "fine"), ("Light group (hold)", "group:Light"), ("Color group (hold)", "group:Color"),
        ("Presence group (hold)", "group:Presence"), ("Detail group (hold)", "group:Detail"),
        ("Grading group (hold)", "group:Grading"), ("Curve group (hold)", "group:Curve"),
        ("Crop group (hold)", "group:Crop"), ("Presets", "presets"), ("Favorite presets", "presets:fav"), ("Composition mode", "compose"), ("Full Develop Panel", "fullpanel"), ("Apply preset", "preset:apply"), ("Tone curve", "curve"), ("Grading wheels", "grade"),
        ("Wheel: adjust", "wheel:adjust"), ("Wheel: navigate", "wheel:navigate"), ("Wheel: scroll", "wheel:scroll"),
        ("Navigate (hold)", "wheelhold:navigate"), ("Pin panel", "panel"),
    ]),
    ("Application", [
        ("Key Map (hold)", "keymap"), ("Next profile", "profile:next"),
        ("Quick Menu…", "menu:lightroom"), ("Macro…", "macro:name"), ("Shortcut…", "key:⌘Z"),
        ("Text…", "text:Hello"), ("Open…", "open:https://"), ("Nothing", "none"),
    ]),
]

/// Action field: validated as you type, red while the text is not understood.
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
                .buttonStyle(.borderless).help(tr("Action library: sliders, Lightroom menus, presets…"))
                .sheet(isPresented: $library) { ActionLibraryView(onPick: { text = $0 }, close: { library = false }) }
            Menu {
                ForEach(suggestions, id: \.0) { group in
                    Menu(group.0) {
                        ForEach(group.1, id: \.1) { item in Button(item.0) { text = item.1 } }
                    }
                }
                Divider()
                Button(tr("Clear")) { text = "" }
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
                Picker(tr("Profile"), selection: $model.profile) {
                    ForEach(Array(model.config.profiles.enumerated()), id: \.offset) { i, p in Text(p.name).tag(i) }
                }
                .frame(width: 280)
                Button(tr("New profile")) { addProfile() }
                Button(tr("Duplicate")) { duplicateProfile() }
                Button(tr("Delete")) { deleteProfile() }
                    .disabled(model.config.profiles.count <= 1)
                Menu(tr("Exchange")) {
                    Button(tr("Export this profile…")) { exportProfiles(all: false) }
                    Button(tr("Export all profiles…")) { exportProfiles(all: true) }
                    Divider()
                    Button(tr("Import profiles…")) { importProfiles() }
                }
                .menuStyle(.borderlessButton).fixedSize()
                Spacer()
                if !model.problems.isEmpty {
                    Label(tr("\(model.problems.count) problem(s)"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).help(model.problems.joined(separator: "\n"))
                }
                Button(tr("Save")) { model.save() }
                    .keyboardShortcut("s")
                    .disabled(!model.dirty)
                    .buttonStyle(.borderedProminent)
            }
            .padding(12)
            Divider()
            TabView {
                keysTab.tabItem { Text(tr("Keys")) }
                panelsTab.tabItem { Text(tr("Panels")) }
                macrosTab.tabItem { Text(tr("Macros")) }
                menusTab.tabItem { Text(tr("Quick Menus")) }
                generalTab.tabItem { Text(tr("General")) }
            }
            .padding(10)
        }
        .frame(minWidth: 960, minHeight: 820)
    }

    // MARK: Keys

    private var profileIndex: Int { min(model.profile, max(0, model.config.profiles.count - 1)) }

    private var keysTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                TextField(tr("Profile name"), text: Binding(
                    get: { model.config.profiles[profileIndex].name },
                    set: { v in model.edit { $0.profiles[profileIndex].name = v } }))
                    .frame(width: 220)
                Toggle(tr("Floating Panel (Lightroom)"), isOn: Binding(
                    get: { model.config.profiles[profileIndex].panel },
                    set: { v in model.edit { $0.profiles[profileIndex].panel = v } }))
                Picker(tr("Wheel"), selection: Binding(
                    get: { model.config.profiles[profileIndex].wheel },
                    set: { v in model.edit { $0.profiles[profileIndex].wheel = v } })) {
                    ForEach(WheelRole.allCases, id: \.self) { Text(tr($0.label)).tag($0) }
                }
                .frame(width: 260)
            }
            HStack {
                Text(tr("Apps (identifiers, comma-separated; empty = Global)")).font(.caption).foregroundStyle(.secondary)
                TextField(tr("com.adobe.LightroomClassicCC7"), text: Binding(
                    get: { model.config.profiles[profileIndex].apps.joined(separator: ", ") },
                    set: { v in
                        model.edit { $0.profiles[profileIndex].apps = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                    }))
            }
            HStack {
                Text(tr("Lightroom modules (library, develop…; empty = all)")).font(.caption).foregroundStyle(.secondary)
                TextField(tr("develop"), text: Binding(
                    get: { model.config.profiles[profileIndex].modules.joined(separator: ", ") },
                    set: { v in
                        model.edit { $0.profiles[profileIndex].modules = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty } }
                    }))
            }
            Text(tr("Click a key, or press it on the Speed Editor (it triggers nothing while this window is open)."))
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    SpeedEditorLayout(scale: 0.78, wheel: {
                        Text(tr("Wheel")).font(.system(size: 11)).foregroundStyle(Color(white: 0.5))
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
                    editorField("Press", b?.press) { spec in setBinding(key) { $0.press = spec } }
                    editorField("Double press", b?.double) { spec in setBinding(key) { $0.double = spec } }
                    editorField("Long press", b?.long) { spec in setBinding(key) { $0.long = spec } }
                }
            }
            .id(key.rawValue)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
        } else {
            Text(tr("Click a key in the drawing, or press it on the Speed Editor, to configure it."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func editorField(_ title: String, _ spec: ActionSpec?, _ commit: @escaping (ActionSpec?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr(title)).font(.caption.weight(.semibold))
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
        DisclosureGroup(tr("Combinations (held key + another key): \(model.config.profiles[profileIndex].combos.count)")) {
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
                Button(tr("Add a combination")) {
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

    // MARK: Panels

    @State private var panelIndex = 0

    /// Edits the panels (the default list is copied into the configuration on the first change).
    private func editPanels(_ change: @escaping (inout [PanelDef]) -> Void) {
        model.edit { c in
            var p = c.effectivePanels
            change(&p)
            c.panels = p
        }
    }

    /// Key that opens the panel in the displayed profile, from "group:name".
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
            // Panel list
            VStack(spacing: 0) {
                List(selection: Binding(get: { Optional(i) }, set: { panelIndex = $0 ?? 0 })) {
                    ForEach(Array(panels.enumerated()), id: \.offset) { n, p in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr(p.label)).font(.system(size: 13, weight: .semibold))
                            HStack(spacing: 6) {
                                Text(tr("\(p.params.count) slider\(p.params.count > 1 ? "s" : "")"))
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
                        editPanels { $0.append(PanelDef(label: "Panel \($0.count + 1)", params: [])) }
                        panelIndex = panels.count
                    } label: { Label(tr("New"), systemImage: "plus") }
                    Spacer()
                    Button {
                        editPanels { if $0.count > 1 { $0.remove(at: i) } }
                        panelIndex = max(0, i - 1)
                    } label: { Image(systemName: "trash") }
                    .help(tr("Delete this panel"))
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
                TextField(tr("Panel name"), text: Binding(get: { p.label }, set: { rename(panel: i, from: p.label, to: $0) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .semibold))
                Text(tr("A panel is a group of sliders that you adjust with the wheel."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Image(systemName: "hand.tap").foregroundStyle(.secondary)
                Text(tr("Opens while holding"))
                Picker("", selection: Binding(get: { openingKey(of: p.label)?.label ?? "" },
                                              set: { setOpeningKey($0, for: p.label) })) {
                    Text(tr("No key")).tag("")
                    ForEach(Key.allCases, id: \.rawValue) { Text($0.label).tag($0.label) }
                }
                .labelsHidden().frame(width: 170)
                Text(tr("in the profile \"\(model.config.profiles[profileIndex].name)\""))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.08)))

            HStack {
                Text(tr("Sliders")).font(.headline)
                Spacer()
                Button { paramSearch = ""; showAddParam = true } label: { Label(tr("Add a slider"), systemImage: "plus.circle.fill") }
                    .popover(isPresented: $showAddParam, arrowEdge: .bottom) { addParamPicker(panel: i, current: p) }
            }
            if p.params.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(tr("No slider")).font(.headline)
                    Text(tr("Add Lightroom sliders: exposure, hues, color mixer…"))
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
                                Text(tr(d.name)).font(.system(size: 13, weight: .medium))
                                Text(tr("\(d.id) · \(fmt(d.min)) to \(fmt(d.max))"))
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { editPanels { $0[i].params.remove(at: n) } } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless).foregroundStyle(.secondary).help(tr("Remove this slider"))
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { from, to in editPanels { $0[i].params.move(fromOffsets: from, toOffset: to) } }
                }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                Text(tr("Drag the rows to change the order.")).font(.caption).foregroundStyle(.secondary)
            }
            if model.config.panels != nil {
                Button(tr("Back to the default panels")) { model.edit { $0.panels = nil }; panelIndex = 0 }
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
            TextField(tr("Search a slider"), text: $paramSearch)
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
                                            Text(tr(param.name))
                                            Spacer()
                                            if have.contains(param.id) { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                                        }
                                        .contentShape(Rectangle())
                                        .padding(.horizontal, 12).padding(.vertical, 5)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } header: {
                                Text(tr(cat.0)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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
                    Button(tr("New")) {
                        var n = 1
                        while model.config.macros["macro\(n)"] != nil { n += 1 }
                        let name = "macro\(n)"
                        model.edit { $0.macros[name] = ["key:⌘C"] }
                        macroName = name
                    }
                    Button(tr("Delete")) {
                        if let m = macroName { model.edit { $0.macros[m] = nil }; macroName = nil }
                    }.disabled(macroName == nil)
                }
            }
            .frame(width: 200)
            VStack(alignment: .leading, spacing: 6) {
                if let m = macroName, model.config.macros[m] != nil {
                    Text(tr("One step per line: key:⌘C · lr:rating 3 · wait:200 · text:Hello · open:https://… · macro:other"))
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: Binding(
                        get: { (model.config.macros[m] ?? []).joined(separator: "\n") },
                        set: { v in model.edit { $0.macros[m] = v.split(separator: "\n", omittingEmptySubsequences: true).map(String.init) } }))
                        .font(.system(size: 13, design: .monospaced))
                        .border(Color.gray.opacity(0.4))
                    Text(tr("To run it: put \"macro:\(m)\" on a key.")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(tr("Choose or create a macro.")).foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }

    // MARK: Quick Menus

    @State private var menuName: String?

    private var menusTab: some View {
        let menus = model.config.profiles[profileIndex].menus
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading) {
                List(menus.keys.sorted(), id: \.self, selection: $menuName) { Text($0) }
                HStack {
                    Button(tr("New")) {
                        var n = 1
                        while menus["menu\(n)"] != nil { n += 1 }
                        let name = "menu\(n)"
                        model.edit { $0.profiles[profileIndex].menus[name] = ["key:⌘C | Copy"] }
                        menuName = name
                    }
                    Button(tr("Delete")) {
                        if let m = menuName { model.edit { $0.profiles[profileIndex].menus[m] = nil }; menuName = nil }
                    }.disabled(menuName == nil)
                }
            }
            .frame(width: 200)
            VStack(alignment: .leading, spacing: 6) {
                if let m = menuName, menus[m] != nil {
                    Text(tr("One entry per line: action | label. \"-\" = separator.")).font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: Binding(
                        get: { (menus[m] ?? []).joined(separator: "\n") },
                        set: { v in model.edit { $0.profiles[profileIndex].menus[m] = v.split(separator: "\n", omittingEmptySubsequences: true).map(String.init) } }))
                        .font(.system(size: 13, design: .monospaced))
                        .border(Color.gray.opacity(0.4))
                    Text(tr("To open it: put \"menu:\(m)\" on a key.")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(tr("Choose or create a menu (specific to the profile \"\(model.config.profiles[profileIndex].name)\").")).foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Picker(tr("Language"), selection: Binding(get: { Language(rawValue: model.config.language) ?? .en }, set: { v in
                Loc.language = v
                model.edit { $0.language = v.rawValue }
                model.save()
            })) {
                ForEach(Language.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Slider(value: Binding(get: { model.config.doubleDelay }, set: { v in model.edit { $0.doubleDelay = v } }), in: 0.15...0.6) {
                Text(tr("Double press: \(Int(model.config.doubleDelay * 1000)) ms"))
            }
            Slider(value: Binding(get: { model.config.longDelay }, set: { v in model.edit { $0.longDelay = v } }), in: 0.25...1.0) {
                Text(tr("Long press: \(Int(model.config.longDelay * 1000)) ms"))
            }
            Slider(value: Binding(get: { model.config.hideDelay }, set: { v in model.edit { $0.hideDelay = v } }), in: 0.5...6) {
                Text(tr("The panel hides after: \(String(format: "%.1f", model.config.hideDelay)) s"))
            }
            Toggle(tr("Presets: live preview while browsing (otherwise nothing is applied before the apply key)"),
                   isOn: Binding(get: { model.config.presetPreview }, set: { v in model.edit { $0.presetPreview = v } }))
            Toggle(tr("The floating panel follows the Lightroom tool (Masking: local settings; Crop: angle)"),
                   isOn: Binding(get: { model.config.autoToolPanels }, set: { v in model.edit { $0.autoToolPanels = v } }))
            Toggle(tr("Move to the next photo after a rating, a flag or a reject"),
                   isOn: Binding(get: { model.config.autoAdvance }, set: { v in model.edit { $0.autoAdvance = v } }))
            Picker(tr("HSL mixer in the panel"), selection: Binding(get: { model.config.hslLayout }, set: { v in model.edit { $0.hslLayout = v } })) {
                Text(tr("By setting: Hue, Saturation, Luminance")).tag("kind")
                Text(tr("By color: Red, Orange, Yellow…")).tag("color")
            }
            Slider(value: Binding(get: { model.config.panelScale }, set: { v in model.edit { $0.panelScale = (v * 20).rounded() / 20 } }), in: 0.6...1.2) {
                Text(tr("Floating panel size: \(Int(model.config.panelScale * 100)) %"))
            }
            Picker(tr("Panel placement"), selection: Binding(get: { model.config.panelPlacement }, set: { v in model.edit { $0.panelPlacement = v } })) {
                Text(tr("On the left of the screen, movable (the position is remembered)")).tag("anchored")
                Text(tr("Near the mouse")).tag("mouse")
            }
            Button(tr("Put the panels back in their original place")) { OverlayPanel<ToastView>.resetSavedPositions() }
            Picker(tr("Active layer mini-HUD"), selection: Binding(get: { model.config.hudMode }, set: { v in model.edit { $0.hudMode = v } })) {
                Text(tr("Discreet: on layer change and while the thumb is held")).tag("auto")
                Text(tr("Always shown in Lightroom")).tag("always")
                Text(tr("Never")).tag("off")
            }
            Toggle(tr("Disconnect from the Speed Editor when no app with a profile is open"),
                   isOn: Binding(get: { model.config.sleepWhenIdle }, set: { v in model.edit { $0.sleepWhenIdle = v } }))
            Toggle(tr("Leave the Speed Editor to DaVinci Resolve when it is open"),
                   isOn: Binding(get: { model.config.pauseWhenResolveRuns }, set: { v in model.edit { $0.pauseWhenResolveRuns = v } }))
            Section(tr("Lightroom layout")) {
                ForEach(LightroomLayout.allCases, id: \.rawValue) { layout in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(tr(layout.title)).font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button(tr("Apply…")) { applyLayout(layout) }
                        }
                        Text(tr(layout.detail)).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
                Text(tr("Replaces the Lightroom profiles; a copy of your configuration is kept next to the file."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !model.problems.isEmpty {
                Section(tr("Problems")) { ForEach(model.problems, id: \.self) { Text($0).foregroundStyle(.orange) } }
            }
        }
        .padding(20)
        .frame(maxWidth: 560)
    }

    // MARK: Layouts

    private func applyLayout(_ layout: LightroomLayout) {
        let alert = NSAlert()
        alert.messageText = tr("Apply \"{}\"?", tr(layout.title))
        alert.informativeText = tr("The current Lightroom profiles are replaced (a copy of the configuration is kept). Remember to Save afterwards.")
        alert.addButton(withTitle: tr("Apply"))
        alert.addButton(withTitle: tr("Cancel"))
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

    // MARK: Profiles

    private func addProfile() {
        model.edit { c in c.profiles.append(Profile(name: "New profile")) }
        model.profile = model.config.profiles.count - 1
    }

    private func exportProfiles(all: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = (all ? "Speed Toolbox profiles" : model.config.profiles[profileIndex].name) + ".json"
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
            p.name += " (copy)"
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
