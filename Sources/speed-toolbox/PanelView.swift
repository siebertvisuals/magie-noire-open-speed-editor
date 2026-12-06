import SwiftUI
import ToolboxCore

/// Contenu du Panneau flottant (d'après la maquette « Main »).
struct PanelView: View {
    let c: ToolboxController

    private let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    private let orange = Color(red: 1.0, green: 0.62, blue: 0.04)
    private let muted = Color(white: 0.63)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !c.connected {
                message("En attente du plugin Lightroom…",
                        "Lightroom ouvert et module externe Speed Toolbox activé ?")
            } else if !c.inDevelop {
                message("Module \(moduleName(c.module))",
                        "Passez en Développement pour régler les curseurs.")
            } else {
                groupStrip
                rows
                footer
            }
        }
        .padding(14)
        .frame(width: 380, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.11).opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.09)))
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        let group = c.groups[c.shownGroupIndex]
        return HStack {
            Text(c.isChoosing ? "Choisir · \(group.label)" : "\(group.label) · \(c.activeParam.name)")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Text(c.isChoosing ? "CHOISIR" : (c.fine ? "PRÉCIS" : "RÉGLER"))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill((c.isChoosing ? orange : green).opacity(0.22)))
                .foregroundStyle(c.isChoosing ? orange : green)
        }
    }

    private var groupStrip: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            ForEach(Array(c.groups.enumerated()), id: \.offset) { i, g in
                let on = i == c.shownGroupIndex
                VStack(spacing: 2) {
                    Text(g.label).font(.system(size: 12))
                    Text(g.key.label).font(.system(size: 9, design: .monospaced)).opacity(0.7)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(on ? (c.isChoosing ? orange : green).opacity(0.25) : Color.white.opacity(0.05)))
            }
        }
    }

    private var rows: some View {
        let g = c.groups[c.shownGroupIndex]
        return VStack(spacing: 2) {
            ForEach(Array(g.params.enumerated()), id: \.offset) { i, p in
                let lit = i == c.shownParamIndex
                let v = c.values[p.id]
                HStack(spacing: 10) {
                    Text(p.name).font(.system(size: 13, weight: lit ? .semibold : .regular))
                        .frame(width: 128, alignment: .leading)
                    Bar(param: p, value: v, color: lit ? (c.isChoosing ? orange : green) : Color.white.opacity(0.55))
                    Text(v.map(p.format) ?? "…")
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 62, alignment: .trailing)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(lit ? Color.white.opacity(0.10) : Color.clear))
            }
        }
    }

    private var footer: some View {
        let p = c.activeParam
        return HStack {
            if c.isChoosing {
                Text("Molette = choisir · relâcher = valider · ESC = annuler")
            } else if let o = c.origin {
                Text("Avant réglage : \(p.format(o)) · ESC pour revenir")
            } else {
                Text("CUT = réinitialiser · ROLL tenu = précis")
            }
            Spacer()
        }
        .font(.system(size: 11))
        .foregroundStyle(muted)
        .padding(.top, 8)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(muted)
        }
    }
}

/// Barre de valeur ; centrée sur zéro pour les curseurs bipolaires.
private struct Bar: View {
    let param: Param
    let value: Double?
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                if let v = value {
                    let f = param.fraction(v)
                    let zero = param.min < 0 ? param.fraction(0) : 0
                    let x0 = min(f, zero) * w
                    let x1 = max(f, zero) * w
                    Capsule().fill(color).frame(width: max(2, x1 - x0)).offset(x: x0)
                }
            }
        }
        .frame(height: 4)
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
