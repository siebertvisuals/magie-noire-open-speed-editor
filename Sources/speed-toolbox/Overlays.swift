import AppKit
import SpeedEditorKit
import SwiftUI
import ToolboxCore

/// Fenêtre d'affichage non activante, au-dessus du plein écran, transparente aux clics.
final class OverlayPanel<Content: View> {
    let panel: NSPanel
    let host: NSHostingView<Content>

    init(_ content: Content) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        host = NSHostingView(rootView: content)
        panel.contentView = host
    }

    var isShown: Bool { panel.isVisible && panel.alphaValue > 0 }

    enum Placement { case nearMouse, center, topCenter }

    func show(_ placement: Placement) {
        let size = host.fittingSize
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let f = screen?.visibleFrame ?? .zero
        var o: NSPoint
        switch placement {
        case .nearMouse: o = NSPoint(x: mouse.x + 28, y: mouse.y - 28 - size.height)
        case .center: o = NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2)
        case .topCenter: o = NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 24)
        }
        o.x = min(max(o.x, f.minX + 8), f.maxX - size.width - 8)
        o.y = min(max(o.y, f.minY + 8), f.maxY - size.height - 8)
        panel.setFrame(NSRect(origin: o, size: size), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.level = .screenSaver
    }

    /// Garde le haut en place quand le contenu change de taille.
    func relayout() {
        guard panel.isVisible else { return }
        let size = host.fittingSize
        var frame = panel.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        panel.setFrame(frame, display: true)
    }

    func hide(animated: Bool = false) {
        guard panel.isVisible else { return }
        if !animated { panel.alphaValue = 0; panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: { [panel] in
            if panel.alphaValue == 0 { panel.orderOut(nil) }
        })
    }
}

private let surface = Color(white: 0.11).opacity(0.94)
private let stroke = Color.white.opacity(0.09)
private let blue = Color(red: 0.04, green: 0.52, blue: 1.0)
private let yellow = Color(red: 1.0, green: 0.84, blue: 0.04)

// MARK: Menu rapide

struct QuickMenuView: View {
    let engine: Engine

    var body: some View {
        Group {
            if let m = engine.menu {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(engine.profile.name).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text(m.opener.label).font(.system(size: 10, design: .monospaced))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.1)))
                    }
                    .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 8)
                    ForEach(Array(m.items.enumerated()), id: \.offset) { i, item in
                        if let spec = item.spec {
                            HStack {
                                Text(spec.label).font(.system(size: 13))
                                Spacer()
                                if case .shortcut(let s) = spec.action, spec.label != s.display {
                                    Text(s.display).font(.system(size: 11)).opacity(0.7)
                                }
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 8).fill(i == m.highlight ? blue : Color.clear))
                            .foregroundStyle(i == m.highlight ? Color.white : Color(white: 0.84))
                        } else {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.vertical, 4)
                        }
                    }
                    Text("Molette : parcourir · \(m.opener.label) : valider · ESC : fermer")
                        .font(.system(size: 11)).foregroundStyle(Color(white: 0.56))
                        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
                }
                .padding(8)
                .frame(width: 320)
                .background(RoundedRectangle(cornerRadius: 14).fill(surface))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(stroke))
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }
}

// MARK: Préréglages

struct PresetBrowserView: View {
    let engine: Engine
    let hover: HoverMap
    private let visible = 9

    var body: some View {
        Group {
            if let p = engine.presets {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Préréglages").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if !p.loading {
                            Text("\(p.highlight) / \(p.names.count)").font(.system(size: 11, design: .monospaced)).opacity(0.7)
                        }
                    }
                    .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 8)
                    if p.loading {
                        Text("Chargement de la liste…").font(.system(size: 13)).foregroundStyle(Color(white: 0.63))
                            .padding(.horizontal, 10).frame(height: 32)
                    } else {
                        let rows = p.rows
                        let first = max(0, min(p.highlight - visible / 2, max(0, rows.count - visible)))
                        ForEach(first..<min(rows.count, first + visible), id: \.self) { i in
                            Text(rows[i]).font(.system(size: 13)).lineLimit(1)
                                .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 30)
                                .background(RoundedRectangle(cornerRadius: 8).fill(i == p.highlight ? blue : Color.clear))
                                .foregroundStyle(i == p.highlight ? Color.white : Color(white: 0.84))
                                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("presets")) }) { hover.rows[i] = $0 }
                                .onDisappear { hover.rows[i] = nil }
                        }
                    }
                    Text("Molette ou souris : parcourir · \(p.applyKey?.label ?? "(aucune touche)") : appliquer · \(p.opener?.label ?? "touche") ou ESC : fermer")
                        .font(.system(size: 11)).foregroundStyle(Color(white: 0.56))
                        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
                }
                .padding(8)
                .frame(width: 360)
                .background(RoundedRectangle(cornerRadius: 14).fill(surface))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(stroke))
                .coordinateSpace(name: "presets")
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }
}

// MARK: Notification brève

final class ToastModel: ObservableObject {
    @Published var text = ""
}

struct ToastView: View {
    @ObservedObject var model: ToastModel

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(Color(red: 0.19, green: 0.82, blue: 0.35)).frame(width: 8, height: 8)
            Text(model.text).font(.system(size: 13))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Capsule().fill(surface))
        .overlay(Capsule().stroke(stroke))
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }
}

// MARK: Carte des touches

struct KeyMapView: View {
    let engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Carte des touches · \(engine.profile.name)").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("Relâchez FULL VIEW pour fermer").font(.system(size: 12)).foregroundStyle(Color(white: 0.56))
            }
            SpeedEditorLayout(scale: 0.9, wheel: { legend }) { key, size in
                let d = engine.describe(key)
                KeyCap(key: key, size: size, main: d.main, extra: d.extra,
                       hold: engine.profile.binding(key)?.press?.action.isHold ?? false)
            }
            if !engine.profile.combos.isEmpty { combos }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 18).fill(surface))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(stroke))
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private var legend: some View {
        VStack(spacing: 6) {
            Text(engine.wheelRole.label).font(.system(size: 12, weight: .semibold)).multilineTextAlignment(.center)
            Text("En jaune : double appui, appui long ou touche tenue. Contour jaune : à tenir.")
                .font(.system(size: 10)).foregroundStyle(yellow.opacity(0.85)).multilineTextAlignment(.center)
        }
    }

    private var combos: some View {
        let text = engine.profile.combos.map { "\($0.held) + \($0.key) : \($0.action.label)" }.joined(separator: "   ·   ")
        return Text("Combinaisons : " + text)
            .font(.system(size: 11)).foregroundStyle(Color(white: 0.7))
            .frame(maxWidth: 1000, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
