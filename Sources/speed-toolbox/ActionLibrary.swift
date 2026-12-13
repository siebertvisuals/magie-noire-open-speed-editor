import SwiftUI
import ToolboxCore

/// What the library must ask Lightroom for: menus (accessibility) and presets (plugin).
final class ActionLibrarySource: ObservableObject {
    static let shared = ActionLibrarySource()
    @Published var menus: [LightroomMenus.Entry] = []
    @Published var menusState = ""
    @Published var presetNames: [String] = []
    var fetchPresets: () -> Void = {}

    func refreshMenus() {
        menusState = "Reading menus…"
        DispatchQueue.global(qos: .userInitiated).async {
            let list = LightroomMenus.list()
            DispatchQueue.main.async { [self] in
                if let list { menus = list; menusState = list.isEmpty ? "No command read." : "" }
                else { menusState = "Lightroom must be open, and Speed Toolbox allowed in Accessibility." }
            }
        }
    }
}

/// All possible actions, by category, with search: pick one and the action writes itself.
struct ActionLibraryView: View {
    @ObservedObject private var src = ActionLibrarySource.shared
    let onPick: (String) -> Void
    let close: () -> Void
    @State private var category = "All"
    @State private var query = ""
    @State private var selected: String?

    private struct Item: Identifiable { let id: String; let title: String; let detail: String; let category: String; let text: String; var enabled = true }

    private var items: [Item] {
        var out: [Item] = []
        for (rubric, params) in Catalog.known {
            for p in params { out.append(Item(id: "param:" + p.id, title: p.name, detail: rubric, category: "Sliders", text: "param:\(p.id)")) }
        }
        for (cat, list) in suggestions {
            for (name, text) in list { out.append(Item(id: "s:" + text, title: name, detail: cat, category: "Functions", text: text)) }
        }
        for e in src.menus {
            out.append(Item(id: "m:" + e.id, title: e.title, detail: e.folder, category: "Lightroom menus", text: "lrmenu:\(e.id)", enabled: e.enabled))
        }
        for n in src.presetNames {
            let parts = n.components(separatedBy: " · ")
            out.append(Item(id: "p:" + n, title: parts.last ?? n, detail: parts.count > 1 ? parts[0] : "", category: "Presets", text: "applypreset:\(n)"))
        }
        return out
    }

    private let categories = ["All", "Sliders", "Functions", "Lightroom menus", "Presets"]

    private var shown: [Item] {
        let q = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return items.filter { it in
            (category == "All" || it.category == category)
            && (q.isEmpty || (it.title + " " + it.detail + " " + it.text).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(q))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(categories, id: \.self, selection: Binding(get: { category }, set: { category = $0 ?? "All" })) { c in
                    Label(c, systemImage: icon(c)).tag(c)
                }
                .frame(width: 170)
                Divider()
                VStack(spacing: 8) {
                    TextField(tr("Search: exposure, red hue, copy…"), text: $query).textFieldStyle(.roundedBorder)
                    if category == "Lightroom menus" || (category == "All" && src.menus.isEmpty) {
                        HStack {
                            Button(src.menus.isEmpty ? "Read Lightroom menus" : "Reread menus") { src.refreshMenus() }
                            Text(src.menusState).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                    if category == "Presets" || (category == "All" && src.presetNames.isEmpty) {
                        HStack {
                            Button(src.presetNames.isEmpty ? "Read presets" : "Reread presets") { src.fetchPresets() }
                            Text(tr("Lightroom open, plugin connected")).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                    List(shown.prefix(400), selection: $selected) { it in
                        HStack {
                            Text(it.title).foregroundStyle(it.enabled ? Color.primary : Color.secondary)
                            Spacer()
                            Text(it.detail.isEmpty ? it.category : it.detail + " · " + it.category)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .tag(it.id)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { onPick(it.text); close() }
                    }
                    if shown.count > 400 { Text(tr("\(shown.count) results: narrow the search.")).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(10)
                Divider()
                detail.frame(width: 210).padding(12)
            }
        }
        .frame(width: 780, height: 480)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let id = selected, let it = items.first(where: { $0.id == id }) {
                Text(it.title).font(.headline)
                Text(it.detail.isEmpty ? it.category : it.detail).font(.caption).foregroundStyle(.secondary)
                Text(it.text).font(.system(size: 11, design: .monospaced))
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                Text(explain(it)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(tr("Use this action")) { onPick(it.text); close() }.buttonStyle(.borderedProminent)
            } else {
                Text(tr("Choose an action")).foregroundStyle(.secondary)
                Spacer()
            }
            Button(tr("Close")) { close() }
        }
    }

    private func explain(_ it: Item) -> String {
        if it.text.hasPrefix("param:") { return "Adjusts this slider directly with the wheel, without going through a group." }
        if it.text.hasPrefix("lrmenu:") { return "Clicks this command in Lightroom's menus. Requires Accessibility access." }
        if it.text.hasPrefix("applypreset:") { return "Applies this preset to the selected photos." }
        return ActionSpec(it.text)?.label ?? ""
    }

    private func icon(_ c: String) -> String {
        switch c {
        case "Sliders": "slider.horizontal.3"
        case "Functions": "bolt"
        case "Lightroom menus": "list.bullet"
        case "Presets": "paintpalette"
        default: "square.grid.2x2"
        }
    }
}
