import SwiftUI
import ToolboxCore

/// Ce que la bibliothèque doit demander à Lightroom : les menus (accessibilité) et les préréglages (plugin).
final class ActionLibrarySource: ObservableObject {
    static let shared = ActionLibrarySource()
    @Published var menus: [LightroomMenus.Entry] = []
    @Published var menusState = ""
    @Published var presetNames: [String] = []
    var fetchPresets: () -> Void = {}

    func refreshMenus() {
        menusState = "Lecture des menus…"
        DispatchQueue.global(qos: .userInitiated).async {
            let list = LightroomMenus.list()
            DispatchQueue.main.async { [self] in
                if let list { menus = list; menusState = list.isEmpty ? "Aucune commande lue." : "" }
                else { menusState = "Lightroom doit être ouvert, et Speed Toolbox autorisé dans Accessibilité." }
            }
        }
    }
}

/// Toutes les actions possibles, par catégorie, avec recherche : on choisit, l'action s'écrit toute seule.
struct ActionLibraryView: View {
    @ObservedObject private var src = ActionLibrarySource.shared
    let onPick: (String) -> Void
    let close: () -> Void
    @State private var category = "Tout"
    @State private var query = ""
    @State private var selected: String?

    private struct Item: Identifiable { let id: String; let title: String; let detail: String; let category: String; let text: String; var enabled = true }

    private var items: [Item] {
        var out: [Item] = []
        for (rubric, params) in Catalog.known {
            for p in params { out.append(Item(id: "param:" + p.id, title: p.name, detail: rubric, category: "Curseurs", text: "param:\(p.id)")) }
        }
        for (cat, list) in suggestions {
            for (name, text) in list { out.append(Item(id: "s:" + text, title: name, detail: cat, category: "Fonctions", text: text)) }
        }
        for e in src.menus {
            out.append(Item(id: "m:" + e.id, title: e.title, detail: e.folder, category: "Menus Lightroom", text: "lrmenu:\(e.id)", enabled: e.enabled))
        }
        for n in src.presetNames {
            let parts = n.components(separatedBy: " · ")
            out.append(Item(id: "p:" + n, title: parts.last ?? n, detail: parts.count > 1 ? parts[0] : "", category: "Préréglages", text: "applypreset:\(n)"))
        }
        return out
    }

    private let categories = ["Tout", "Curseurs", "Fonctions", "Menus Lightroom", "Préréglages"]

    private var shown: [Item] {
        let q = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return items.filter { it in
            (category == "Tout" || it.category == category)
            && (q.isEmpty || (it.title + " " + it.detail + " " + it.text).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(q))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(categories, id: \.self, selection: Binding(get: { category }, set: { category = $0 ?? "Tout" })) { c in
                    Label(c, systemImage: icon(c)).tag(c)
                }
                .frame(width: 170)
                Divider()
                VStack(spacing: 8) {
                    TextField("Rechercher : exposition, teinte rouge, copier…", text: $query).textFieldStyle(.roundedBorder)
                    if category == "Menus Lightroom" || (category == "Tout" && src.menus.isEmpty) {
                        HStack {
                            Button(src.menus.isEmpty ? "Lire les menus de Lightroom" : "Relire les menus") { src.refreshMenus() }
                            Text(src.menusState).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                    if category == "Préréglages" || (category == "Tout" && src.presetNames.isEmpty) {
                        HStack {
                            Button(src.presetNames.isEmpty ? "Lire les préréglages" : "Relire les préréglages") { src.fetchPresets() }
                            Text("Lightroom ouvert, plugin connecté").font(.caption).foregroundStyle(.secondary)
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
                    if shown.count > 400 { Text("\(shown.count) résultats : précisez la recherche.").font(.caption).foregroundStyle(.secondary) }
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
                Button("Utiliser cette action") { onPick(it.text); close() }.buttonStyle(.borderedProminent)
            } else {
                Text("Choisissez une action").foregroundStyle(.secondary)
                Spacer()
            }
            Button("Fermer") { close() }
        }
    }

    private func explain(_ it: Item) -> String {
        if it.text.hasPrefix("param:") { return "Règle directement ce curseur à la molette, sans passer par un groupe." }
        if it.text.hasPrefix("lrmenu:") { return "Clique cette commande dans les menus de Lightroom. Demande l'accès Accessibilité." }
        if it.text.hasPrefix("applypreset:") { return "Applique ce préréglage aux photos sélectionnées." }
        return ActionSpec(it.text)?.label ?? ""
    }

    private func icon(_ c: String) -> String {
        switch c {
        case "Curseurs": "slider.horizontal.3"
        case "Fonctions": "bolt"
        case "Menus Lightroom": "list.bullet"
        case "Préréglages": "paintpalette"
        default: "square.grid.2x2"
        }
    }
}
