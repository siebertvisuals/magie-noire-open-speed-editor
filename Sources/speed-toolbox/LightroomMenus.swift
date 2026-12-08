import AppKit
import ApplicationServices

/// Les menus de Lightroom lus et cliqués par l'accessibilité de macOS :
/// chaque commande de la barre de menus devient une action possible (`lrmenu:Photo>…>Commande`).
enum LightroomMenus {
    struct Entry: Identifiable, Hashable {
        let path: [String]
        let enabled: Bool
        var id: String { path.joined(separator: ">") }
        var title: String { path.last ?? "" }
        var folder: String { path.dropLast().joined(separator: " › ") }
    }

    private static var app: AXUIElement? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.adobe.LightroomClassicCC7").first
            .map { AXUIElementCreateApplication($0.processIdentifier) }
    }

    private static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    private static func children(_ e: AXUIElement) -> [AXUIElement] { (value(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
    private static func title(_ e: AXUIElement) -> String { (value(e, kAXTitleAttribute) as? String) ?? "" }

    /// Sous-menu d'un élément de menu (le premier enfant de rôle AXMenu).
    private static func submenu(_ e: AXUIElement) -> AXUIElement? {
        children(e).first { (value($0, kAXRoleAttribute) as? String) == kAXMenuRole }
    }

    /// Toutes les commandes (feuilles) des menus, hors menu Pomme et séparateurs.
    static func list() -> [Entry]? {
        guard AXIsProcessTrusted(), let app, let bar = value(app, kAXMenuBarAttribute) else { return nil }
        var out: [Entry] = []
        func walk(_ menu: AXUIElement, _ path: [String], depth: Int) {
            guard depth < 5, out.count < 3000 else { return }
            for item in children(menu) {
                let t = title(item)
                guard !t.isEmpty else { continue }
                if let sub = submenu(item) { walk(sub, path + [t], depth: depth + 1) }
                else { out.append(Entry(path: path + [t], enabled: (value(item, kAXEnabledAttribute) as? Bool) ?? true)) }
            }
        }
        for top in children(bar as! AXUIElement).dropFirst() {   // le premier est le menu Pomme
            let t = title(top)
            if let m = submenu(top), !t.isEmpty { walk(m, [t], depth: 1) }
        }
        return out
    }

    /// Clique la commande « A>B>C ». Faux si Lightroom est fermé, l'accès refusé ou la commande introuvable.
    @discardableResult
    static func press(_ path: String) -> Bool {
        guard AXIsProcessTrusted(), let app, let bar = value(app, kAXMenuBarAttribute) else { return false }
        let names = path.split(separator: ">").map { $0.trimmingCharacters(in: .whitespaces) }
        func norm(_ s: String) -> String { s.replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "").lowercased().trimmingCharacters(in: .whitespaces) }
        var level = children(bar as! AXUIElement)
        for (i, name) in names.enumerated() {
            guard let hit = level.first(where: { title($0) == name }) ?? level.first(where: { norm(title($0)) == norm(name) }) else { return false }
            if i == names.count - 1 {
                return AXUIElementPerformAction(hit, kAXPressAction as CFString) == .success
            }
            guard let sub = submenu(hit) else { return false }
            level = children(sub)
        }
        return false
    }
}
