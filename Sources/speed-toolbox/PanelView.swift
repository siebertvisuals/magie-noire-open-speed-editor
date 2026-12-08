import SwiftUI
import ToolboxCore

/// Panneau flottant : un « HUD » compact, le curseur actif en grand, les autres en dessous.
/// Positions des lignes et des pastilles dans le panneau, pour le survol à la souris.
final class HoverMap {
    var rows: [Int: CGRect] = [:]
    var groups: [Int: CGRect] = [:]
    /// Cible sous la souris : une pastille (groupe, ou couleur) ou une ligne.
    func target(at p: CGPoint, in c: ToolboxController) -> (group: Int, param: Int?)? {
        let tabs = c.tabs
        if let i = groups.first(where: { $0.value.contains(p) })?.key, tabs.indices.contains(i) {
            return (tabs[i].group, tabs[i].param)
        }
        let rows = c.rows
        if let i = self.rows.first(where: { $0.value.contains(p) })?.key, rows.indices.contains(i) {
            return (rows[i].group, rows[i].index)
        }
        return nil
    }
}

struct PanelView: View {
    let c: ToolboxController
    let hover: HoverMap
    var hints: (String) -> [(key: String, label: String)] = { _ in [] }

    private let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    private let orange = Color(red: 1.0, green: 0.62, blue: 0.04)
    private let muted = Color(white: 0.6)

    private var accent: Color { c.isChoosing ? orange : green }

    private func swatch(_ k: HSLColor) -> Color { Color(red: k.rgb.r, green: k.rgb.g, blue: k.rgb.b) }
    /// « Teinte rouge » → « Teinte » quand la couleur est déjà dans la pastille choisie.
    private func shortName(_ n: String) -> String { n.split(separator: " ").first.map(String.init) ?? n }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !c.connected {
                message("En attente du plugin Lightroom…",
                        "Lightroom ouvert et module externe Speed Toolbox activé ?")
            } else if !c.inDevelop {
                message("Module \(moduleName(c.module))",
                        c.module == "library"
                            ? "Tri : CAM 1–5 étoiles · CAM 6 retenir · CAM 7 rejeter. Passez en Développement pour régler les curseurs."
                            : "Passez en Développement pour régler les curseurs.")
            } else {
                groupStrip
                hero
                others
                hintChips
                footer
            }
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black.opacity(0.55))
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeOut(duration: 0.15), value: c.shownGroupIndex)
        .animation(.easeOut(duration: 0.15), value: c.shownParamIndex)
        .animation(.easeOut(duration: 0.15), value: c.isChoosing)
        .coordinateSpace(name: "panel")
    }

    // MARK: Groupes

    private var groupStrip: some View {
        let items = c.tabs
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: items.count > 6 ? (c.showsByColor ? 4 : 5) : max(1, items.count)), spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, g in
                let on = i == c.activeTab
                HStack(spacing: 4) {
                    if let k = g.color { Circle().fill(swatch(k)).frame(width: 7, height: 7) }
                    Text(g.label).lineLimit(1).minimumScaleFactor(0.7)
                }
                    .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(on ? accent.opacity(0.9) : Color.white.opacity(0.07)))
                    .foregroundStyle(on ? Color.black.opacity(0.85) : Color(white: 0.75))
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("panel")) }) { hover.groups[i] = $0 }
            }
        }
    }

    // MARK: Curseur actif

    private var hero: some View {
        let r = c.rows[min(c.activeRow, c.rows.count - 1)]
        let p = r.param
        let v = c.values[p.id]
        let tag = c.tabs[min(c.activeTab, c.tabs.count - 1)].label
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let k = r.color { Circle().fill(swatch(k)).frame(width: 9, height: 9) }
                Text(c.showsByColor ? shortName(p.name) : p.name).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(c.isChoosing ? "CHOISIR" : (c.fine ? "PRÉCIS" : tag.uppercased()))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded)).tracking(0.8)
                    .foregroundStyle(accent)
            }
            Text(v.map(p.format) ?? "…")
                .font(.system(size: 40, weight: .light, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.1), value: v)
                .frame(maxWidth: .infinity, alignment: .leading)
            Slider(param: p, value: v, accent: r.color.map { swatch($0) } ?? accent, thick: true)
        }
    }

    // MARK: Les autres curseurs du groupe

    private var others: some View {
        let items = c.rows
        return VStack(spacing: 1) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, r in
                let p = r.param
                let lit = i == c.activeRow
                let v = c.values[p.id]
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        if !c.showsByColor, let k = r.color { Circle().fill(swatch(k)).frame(width: 7, height: 7) }
                        Text(c.showsByColor ? shortName(p.name) : p.name).font(.system(size: 12, weight: lit ? .semibold : .regular))
                            .foregroundStyle(lit ? Color.white : Color(white: 0.72))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 118, alignment: .leading)
                    Slider(param: p, value: v, accent: lit ? (r.color.map { swatch($0) } ?? accent) : Color.white.opacity(0.5), thick: false)
                    Text(v.map(p.format) ?? "…")
                        .font(.system(size: 11, design: .rounded)).monospacedDigit()
                        .foregroundStyle(lit ? Color.white : muted)
                        .frame(width: 54, alignment: .trailing)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(lit ? Color.white.opacity(0.09) : Color.clear))
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("panel")) }) { hover.rows[i] = $0 }
            }
        }
    }

    /// Raccourcis disponibles en tenant la touche du panneau (pivoter, ratio…).
    @ViewBuilder private var hintChips: some View {
        let h = hints(c.groups[c.shownGroupIndex].label)
        if !h.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("EN TENANT LA TOUCHE DU PANNEAU").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(0.8).foregroundStyle(muted)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], alignment: .leading, spacing: 4) {
                    ForEach(Array(h.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 6) {
                            Text(item.key).font(.system(size: 9, design: .monospaced)).opacity(0.65)
                            Text(item.label).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
                    }
                }
            }
        }
    }

    private var footer: some View {
        let p = c.activeParam
        return Group {
            if c.isChoosing {
                Text("Molette : choisir · relâcher : valider · ESC : annuler")
            } else if let o = c.origin {
                Text("Avant : \(p.format(o)) · ESC pour revenir")
            } else {
                Text("Survolez une ligne pour la régler · CUT : réinitialiser · ROLL tenu : précis")
            }
        }
        .font(.system(size: 10.5)).foregroundStyle(muted)
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(muted)
        }
    }
}

/// Barre de valeur ; centrée sur zéro pour les curseurs bipolaires, dégradé pour la
/// température et la teinte, comme dans Lightroom.
private struct Slider: View {
    let param: Param
    let value: Double?
    let accent: Color
    let thick: Bool

    private var track: LinearGradient? {
        switch param.id {
        case "Temperature":
            LinearGradient(colors: [Color(red: 0.25, green: 0.5, blue: 0.95), Color(white: 0.85), Color(red: 1, green: 0.8, blue: 0.2)],
                           startPoint: .leading, endPoint: .trailing)
        case "Tint":
            LinearGradient(colors: [Color(red: 0.2, green: 0.75, blue: 0.35), Color(white: 0.85), Color(red: 0.9, green: 0.3, blue: 0.8)],
                           startPoint: .leading, endPoint: .trailing)
        case _ where param.id.hasSuffix("Hue"):
            LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { Color(hue: $0, saturation: 0.8, brightness: 0.95) },
                           startPoint: .leading, endPoint: .trailing)
        default: nil
        }
    }

    var body: some View {
        let h: CGFloat = thick ? 8 : 3
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                if let t = track {
                    Capsule().fill(t).opacity(thick ? 0.9 : 0.45)
                } else {
                    Capsule().fill(Color.white.opacity(thick ? 0.14 : 0.12))
                }
                if let v = value {
                    let f = param.fraction(v)
                    if track != nil {
                        Circle().fill(Color.white).frame(width: thick ? 16 : 8, height: thick ? 16 : 8)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .offset(x: f * (w - (thick ? 16 : 8)))
                    } else {
                        let zero = param.min < 0 ? param.fraction(0) : 0
                        let x0 = min(f, zero) * w
                        let x1 = max(f, zero) * w
                        Capsule().fill(accent).frame(width: max(h, x1 - x0)).offset(x: x0)
                        if thick {
                            Circle().fill(Color.white).frame(width: 16, height: 16)
                                .shadow(color: .black.opacity(0.4), radius: 2)
                                .offset(x: f * (w - 16))
                        }
                        if param.min < 0 {
                            Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: h + 4)
                                .offset(x: param.fraction(0) * w)
                        }
                    }
                }
            }
            .frame(height: geo.size.height)
        }
        .frame(height: thick ? 16 : 6)
    }
}

func moduleName(_ m: String) -> String {
    switch m {
    case "library": "Bibliothèque"
    case "develop": "Développement"
    case "map": "Cartes"
    case "book": "Livres"
    case "slideshow": "Diaporama"
    case "print": "Impression"
    case "web": "Web"
    default: m
    }
}
