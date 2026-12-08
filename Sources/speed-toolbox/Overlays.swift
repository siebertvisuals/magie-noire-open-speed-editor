import AppKit
import SpeedEditorKit
import SwiftUI
import ToolboxCore

/// Fenêtre d'affichage non activante, au-dessus du plein écran.
/// Reçoit le clic même quand l'app n'est pas au premier plan (Lightroom reste devant).
private final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Taille des panneaux, réglable dans les Réglages.
final class PanelScale: ObservableObject {
    static let shared = PanelScale()
    @Published var k: CGFloat = 0.8
}

/// Dessine le contenu à l'échelle choisie, sans flou (c'est du vecteur), et prend la taille réduite.
struct Scaled<C: View>: View {
    @ObservedObject var scale = PanelScale.shared
    let content: C
    var onSize: () -> Void
    @State private var size: CGSize = .zero

    var body: some View {
        let k = scale.k
        content.fixedSize()
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0; DispatchQueue.main.async(execute: onSize) }
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: size == .zero ? nil : size.width * k, height: size == .zero ? nil : size.height * k, alignment: .topLeading)
            .onChange(of: k) { DispatchQueue.main.async(execute: onSize) }
    }
}

nonisolated(unsafe) var overlayPlacementMode = "anchored"

final class OverlayPanel<Content: View> {
    let panel: NSPanel
    let host: NSHostingView<Scaled<Content>>
    /// Nom sous lequel la position choisie par l'utilisateur est retenue ; nil = jamais déplaçable.
    let id: String?
    /// « anchored » : à gauche de l'écran, ou là où l'utilisateur l'a laissé ; « mouse » : près de la souris.
    private var programmatic = false
    /// Vrai : le panneau reçoit la souris (roues d'étalonnage). Sinon la souris le traverse.
    var interactive: Bool { get { !panel.ignoresMouseEvents } set { panel.ignoresMouseEvents = !newValue } }

    /// `id` non nil : le panneau se déplace en le tirant par son fond, et sa position est mémorisée.
    init(_ content: Content, id: String? = nil) {
        self.id = id
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = id == nil
        panel.isMovableByWindowBackground = id != nil
        panel.hidesOnDeactivate = false
        var resize: () -> Void = {}
        host = ClickThroughHost(rootView: Scaled(content: content, onSize: { resize() }))
        panel.contentView = host
        resize = { [weak self] in self?.relayout() }
        if id != nil {
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
                guard let self, !programmatic, panel.isVisible, let id = self.id else { return }
                UserDefaults.standard.set([panel.frame.minX, panel.frame.maxY], forKey: "panelPos.\(id)")
            }
        }
    }

    var isShown: Bool { panel.isVisible && panel.alphaValue > 0 }

    enum Placement { case nearMouse, center, topCenter, bottomRight }

    /// Oublie toutes les positions retenues.
    static func resetSavedPositions() {
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("panelPos.") {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }

    private func setFrame(_ f: NSRect) {
        programmatic = true
        panel.setFrame(f, display: true)
        programmatic = false
    }

    func show(_ placement: Placement) {
        let size = host.fittingSize
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let f = screen?.visibleFrame ?? .zero
        var o: NSPoint
        if let id, overlayPlacementMode == "anchored" {
            if let saved = UserDefaults.standard.array(forKey: "panelPos.\(id)") as? [Double], saved.count == 2,
               NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSPoint(x: saved[0] + 20, y: saved[1] - 20)) }) {
                o = NSPoint(x: saved[0], y: saved[1] - size.height)
            } else {
                // Par défaut : le bord gauche de l'écran, hors de la photo, un peu sous le haut.
                o = NSPoint(x: f.minX + 16, y: f.maxY - 90 - size.height)
            }
        } else {
            switch placement {
            case .nearMouse: o = NSPoint(x: mouse.x + 28, y: mouse.y - 28 - size.height)
            case .center: o = NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2)
            case .topCenter: o = NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 24)
            case .bottomRight: o = NSPoint(x: f.maxX - size.width - 24, y: f.minY + 24)
            }
        }
        o.x = min(max(o.x, f.minX + 8), max(f.minX + 8, f.maxX - size.width - 8))
        o.y = min(max(o.y, f.minY + 8), max(f.minY + 8, f.maxY - size.height - 8))
        setFrame(NSRect(origin: o, size: size))
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.level = .screenSaver
    }

    /// Garde le haut en place quand le contenu change de taille.
    func relayout() {
        guard panel.isVisible else { return }
        let size = host.fittingSize
        guard size.width > 1, size != panel.frame.size else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        setFrame(frame)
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
private let purple = Color(red: 0.49, green: 0.36, blue: 1.0)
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

    /// « Dossier · Nom » → (dossier, nom). Le nom passe en premier : c'est lui qu'on cherche.
    private func split(_ full: String) -> (folder: String, name: String) {
        guard let r = full.range(of: " · ") else { return ("", full) }
        return (String(full[..<r.lowerBound]), String(full[r.upperBound...]))
    }

    var body: some View {
        Group {
            if let p = engine.presets {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(p.onlyFavorites ? "Préréglages favoris" : "Préréglages").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if !p.loading {
                            Text("\(p.highlight) / \(p.count)").font(.system(size: 11, design: .monospaced)).opacity(0.7)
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
                            let on = i == p.highlight
                            let parts = i == 0 ? (folder: "", name: rows[0]) : split(rows[i])
                            HStack(spacing: 8) {
                                if i > 0 {
                                    Image(systemName: p.favorites.contains(rows[i]) ? "star.fill" : "star")
                                        .font(.system(size: 10)).foregroundStyle(p.favorites.contains(rows[i]) ? yellow : Color(white: 0.4))
                                }
                                Text(parts.name).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                                Spacer(minLength: 8)
                                if !parts.folder.isEmpty {
                                    Text(parts.folder).font(.system(size: 10.5)).lineLimit(1)
                                        .frame(maxWidth: 130, alignment: .trailing)
                                        .foregroundStyle(on ? Color.white.opacity(0.75) : Color(white: 0.5))
                                }
                            }
                            .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(on ? blue : Color.clear))
                            .foregroundStyle(on ? Color.white : Color(white: 0.84))
                            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("presets")) }) { hover.rows[i] = $0 }
                            .onDisappear { hover.rows[i] = nil }
                        }
                    }
                    Text("Molette ou souris : parcourir · \(p.applyKey?.label ?? "(aucune touche)") : appliquer · DIS : favori · \(p.opener?.label ?? "touche") ou ESC : fermer")
                        .font(.system(size: 11)).foregroundStyle(Color(white: 0.56))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
                }
                .padding(8)
                .frame(width: 440)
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

// MARK: Mode composition

struct ComposeView: View {
    let engine: Engine

    private func value(_ i: Int) -> String {
        let f = engine.composeFrame
        switch i {
        case 0: return String(format: "%+.1f°", f.angle)
        case 1: return String(format: "%.0f %%", (f.t + f.b) / 2 * 100)
        case 2: return String(format: "%.0f %%", (f.l + f.r) / 2 * 100)
        case 3: return String(format: "%.0f %%", min(f.r - f.l, f.b - f.t) * 100)
        default: return ""
        }
    }

    var body: some View {
        Group {
            if let c = engine.compose {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Mode composition").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text("Cadrage").font(.system(size: 11)).foregroundStyle(Color(white: 0.55))
                    }
                    .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 8)
                    ForEach(Array(Engine.Compose.rows.enumerated()), id: \.offset) { i, name in
                        let on = i == c.selected
                        HStack(spacing: 8) {
                            Text("CAM \(i + 1)").font(.system(size: 9.5, design: .monospaced)).opacity(0.55).frame(width: 40, alignment: .leading)
                            Text(name).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(value(i)).font(.system(size: 12, design: .rounded)).monospacedDigit()
                                .foregroundStyle(on ? Color.white : Color(white: 0.6))
                        }
                        .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? purple : Color.clear))
                        .foregroundStyle(on ? Color.white : Color(white: 0.84))
                    }
                    Text("CAM 1 à 7 : choisir · molette : régler · ROLL tenu : précis · ESC : annuler · touche d'ouverture : valider")
                        .font(.system(size: 11)).foregroundStyle(Color(white: 0.56))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
                }
                .padding(8)
                .frame(width: 360)
                .background(RoundedRectangle(cornerRadius: 14).fill(surface))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(purple.opacity(0.9), lineWidth: 1.5))
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }
}

// MARK: Courbe des tonalités

struct CurveView: View {
    let engine: Engine
    private let plot: CGFloat = 300

    private func tint(_ ch: String) -> Color {
        switch ch {
        case "red": Color(red: 1.0, green: 0.27, blue: 0.23)
        case "green": Color(red: 0.19, green: 0.82, blue: 0.35)
        case "blue": Color(red: 0.25, green: 0.55, blue: 1.0)
        default: Color.white
        }
    }

    var body: some View {
        Group {
            if let c = engine.curve {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 4) {
                        Text("Courbe").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        ForEach(Array(Engine.CurveEditor.channels.enumerated()), id: \.offset) { i, ch in
                            let on = ch == c.channel
                            Text(["RVB", "R", "V", "B"][i])
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 34, height: 24)
                                .background(Capsule().fill(on ? tint(ch).opacity(0.9) : Color.white.opacity(0.08)))
                                .foregroundStyle(on ? Color.black.opacity(0.85) : Color(white: 0.75))
                        }
                    }
                    ZStack {
                        RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.35))
                        Canvas { ctx, size in draw(c, ctx, size) }
                        if c.loading {
                            Text("Lecture de la courbe…").font(.system(size: 12)).foregroundStyle(Color(white: 0.6))
                        }
                    }
                    .frame(width: plot, height: plot)
                    .frame(maxWidth: .infinity)
                    HStack {
                        if !c.loading {
                            let p = c.points[c.selected]
                            Text("Point \(c.selected + 1) / \(c.points.count)")
                            Spacer()
                            Text("X \(Int(p.x.rounded()))  ·  Y \(Int(p.y.rounded()))").font(.system(size: 12, design: .monospaced))
                        }
                    }
                    .font(.system(size: 12)).foregroundStyle(Color(white: 0.75))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("SHTL : hauteur · JOG : choisir le point · SCRL : position")
                        Text("CAM 1–4 : canal · CAM 7 : ajouter · CAM 8 : retirer · CUT : remettre droite")
                        Text("\(c.opener?.label ?? "Touche") : valider · ESC : annuler")
                    }
                    .font(.system(size: 10.5)).foregroundStyle(Color(white: 0.56))
                }
                .padding(14)
                .frame(width: 340)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(surface))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(stroke))
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private func draw(_ c: Engine.CurveEditor, _ ctx: GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x / 255 * w, y: h - y / 255 * h) }
        var grid = Path()
        for i in 1..<4 {
            let f = CGFloat(i) / 4
            grid.move(to: CGPoint(x: f * w, y: 0)); grid.addLine(to: CGPoint(x: f * w, y: h))
            grid.move(to: CGPoint(x: 0, y: f * h)); grid.addLine(to: CGPoint(x: w, y: f * h))
        }
        ctx.stroke(grid, with: .color(.white.opacity(0.10)), lineWidth: 1)
        var diag = Path(); diag.move(to: pt(0, 0)); diag.addLine(to: pt(255, 255))
        ctx.stroke(diag, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        guard !c.loading else { return }
        var line = Path()
        var first = true
        for x in stride(from: c.points[0].x, through: c.points[c.points.count - 1].x, by: 2) {
            let p = pt(x, CurveMath.value(c.points, at: x))
            if first { line.move(to: p); first = false } else { line.addLine(to: p) }
        }
        line.addLine(to: pt(c.points[c.points.count - 1].x, c.points[c.points.count - 1].y))
        ctx.stroke(line, with: .color(tint(c.channel)), lineWidth: 2.5)
        for (i, p) in c.points.enumerated() {
            let sel = i == c.selected
            let r: CGFloat = sel ? 7 : 4.5
            let q = pt(p.x, p.y)
            let dot = Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2))
            ctx.fill(dot, with: .color(sel ? .white : tint(c.channel)))
            if sel { ctx.stroke(dot, with: .color(tint(c.channel)), lineWidth: 2) }
        }
    }
}

// MARK: Roues d'étalonnage

struct GradeView: View {
    let engine: Engine
    let hover: HoverMap
    private let size: CGFloat = 112

    var body: some View {
        Group {
            if let g = engine.grade {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Étalonnage").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(Engine.GradeEditor.wheels[g.selected].name).font(.system(size: 12)).foregroundStyle(Color(white: 0.7))
                    }
                    HStack(spacing: 10) {
                        ForEach(Array(Engine.GradeEditor.wheels.enumerated()), id: \.offset) { i, w in
                            wheel(i, w, selected: i == g.selected)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Souris : cliquer ou glisser dans une roue · CAM 1–4 : choisir la roue")
                        Text("SHTL : teinte · SCRL : saturation · JOG : luminance · ROLL : précis")
                        Text("CUT : réinitialiser la roue · STOP/PLAY : valider · ESC : annuler")
                    }
                    .font(.system(size: 10.5)).foregroundStyle(Color(white: 0.56))
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(surface))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(stroke))
                .coordinateSpace(name: "grade")
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private func wheel(_ i: Int, _ w: Engine.GradeEditor.Wheel, selected: Bool) -> some View {
        let v = engine.panel.values
        let hue = v[w.hue] ?? 0, sat = v[w.sat] ?? 0, lum = v[w.lum] ?? 0
        let r = size / 2
        let theta = hue / 360 * 2 * Double.pi
        let dx = cos(theta) * r * sat / 100, dy = sin(theta) * r * sat / 100
        let tint = Color(hue: hue / 360, saturation: max(0.25, sat / 100), brightness: 1)
        return VStack(spacing: 6) {
            ZStack {
                Circle().fill(AngularGradient(
                    gradient: Gradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { Color(hue: $0, saturation: 0.85, brightness: 0.95) }),
                    center: .center))
                Circle().fill(RadialGradient(colors: [Color(white: 0.5), Color(white: 0.5).opacity(0)], center: .center, startRadius: 0, endRadius: r))
                Circle().stroke(selected ? Color.white : Color.white.opacity(0.15), lineWidth: selected ? 3 : 1)
                Circle().fill(sat > 0.5 ? tint : Color.white).frame(width: 14, height: 14)
                    .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 2))
                    .offset(x: dx, y: dy)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { g in
                    engine.gradeDragging = true
                    engine.placeWheel(i, dx: g.location.x - size / 2, dy: g.location.y - size / 2, radius: size / 2)
                }
                .onEnded { _ in engine.gradeDragging = false })
            Text(w.name).font(.system(size: 11, weight: selected ? .semibold : .regular))
            Text("T \(Int(hue.rounded()))° · S \(Int(sat.rounded()))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(Color(white: 0.7))
            Text("L \(lum > 0 ? "+" : "")\(Int(lum.rounded()))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(Color(white: 0.7))
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.white.opacity(0.08) : Color.clear))
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("grade")) }) { hover.rows[i] = $0 }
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
            SpeedEditorLayout(scale: mapScale, wheel: { legend }) { key, size in
                let shifted = engine.shiftKey != nil
                let d = shifted ? (main: engine.hudLabel(key).text, extra: nil as String?) : engine.describe(key)
                KeyCap(key: key, size: size, main: d.main, extra: d.extra,
                       hold: !shifted && (engine.profile.binding(key)?.press?.action.isHold ?? false),
                       selected: engine.shiftKey == key)
            }
            if !engine.profile.combos.isEmpty, engine.shiftKey == nil { combos }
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
            Text(engine.shiftKey.map { "\($0.label) tenu : voici ce que font les autres touches. Rien n'est envoyé." }
                 ?? "Appuyez sur STOP/PLAY pour voir la couche du pouce. Aucune touche n'agit tant que la carte est affichée. En jaune : double appui, appui long ou touche tenue.")
                .font(.system(size: 10)).foregroundStyle(yellow.opacity(0.85)).multilineTextAlignment(.center)
        }
    }

    /// La carte doit tenir dans l'écran, combinaisons comprises.
    private var mapScale: CGFloat {
        let h = NSScreen.main?.visibleFrame.height ?? 900
        let extra: CGFloat = engine.profile.combos.isEmpty ? 120 : 240
        return max(0.55, min(0.9, (h - extra) / SpeedEditorGeometry.size.height))
    }

    private var comboGroups: [(held: String, items: [String])] {
        var order: [String] = []
        var map: [String: [String]] = [:]
        for c in engine.profile.combos {
            if map[c.held] == nil { order.append(c.held) }
            map[c.held, default: []].append("\(c.key) : \(c.action.label)")
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var combos: some View {
        HStack(alignment: .top, spacing: 22) {
            ForEach(comboGroups, id: \.held) { g in
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tenir " + g.held).font(.system(size: 11, weight: .semibold)).foregroundStyle(yellow)
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(Array(stride(from: 0, to: g.items.count, by: 6)), id: \.self) { i in
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(g.items[i..<min(i + 6, g.items.count)], id: \.self) {
                                    Text($0).font(.system(size: 10)).foregroundStyle(Color(white: 0.72))
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
