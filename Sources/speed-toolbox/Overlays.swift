import AppKit
import SpeedEditorKit
import SwiftUI
import ToolboxCore

/// Non-activating display window, above full screen.
/// Receives clicks even when the app is not frontmost (Lightroom stays in front).
private final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Panel size, adjustable in the Settings.
final class PanelScale: ObservableObject {
    static let shared = PanelScale()
    @Published var k: CGFloat = 0.8
}

/// Draws the content at the chosen scale, without blur (it is vector), and takes the reduced size.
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
    /// Name under which the user's chosen position is remembered; nil = never movable.
    let id: String?
    /// "anchored": on the left of the screen, or where the user left it; "mouse": near the mouse.
    private var programmatic = false
    /// True: the panel receives the mouse (grading wheels). Otherwise the mouse goes through it.
    var interactive: Bool { get { !panel.ignoresMouseEvents } set { panel.ignoresMouseEvents = !newValue } }

    /// non-nil `id`: the panel moves by dragging its background, and its position is remembered.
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

    /// Forgets all remembered positions.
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
                // Default: the left edge of the screen, off the photo, a little below the top.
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

    /// Keeps the top in place when the content changes size.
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
                                Text(tr(spec.label)).font(.system(size: 13))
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
                    Text(tr("Wheel or \(m.opener.label): next row · \(m.opener.label) held: confirm · ESC: close"))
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

// MARK: Presets

struct PresetBrowserView: View {
    let engine: Engine
    let hover: HoverMap
    private let visible = 9

    /// "Folder · Name" → (folder, name). The name comes first: it is what we look for.
    private func split(_ full: String) -> (folder: String, name: String) {
        guard let r = full.range(of: " · ") else { return ("", full) }
        return (String(full[..<r.lowerBound]), String(full[r.upperBound...]))
    }

    var body: some View {
        Group {
            if let p = engine.presets {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(tr(p.onlyFavorites ? "Favorite presets" : "Presets")).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if !p.loading {
                            Text("\(p.highlight) / \(p.count)").font(.system(size: 11, design: .monospaced)).opacity(0.7)
                        }
                    }
                    .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 8)
                    if p.loading {
                        Text(tr("Loading the list…")).font(.system(size: 13)).foregroundStyle(Color(white: 0.63))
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
                    Text(tr("Wheel or mouse: browse · \(p.applyKey?.label ?? "(no key)") : apply · DIS: favorite · \(p.opener?.label ?? "key"): next (held: apply) · ESC: close"))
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
                        Text(tr("Mode composition")).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text(tr("Framing")).font(.system(size: 11)).foregroundStyle(Color(white: 0.55))
                    }
                    .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 8)
                    ForEach(Array(Engine.Compose.rows.enumerated()), id: \.offset) { i, name in
                        let on = i == c.selected
                        HStack(spacing: 8) {
                            Text(tr("CAM \(i + 1)")).font(.system(size: 9.5, design: .monospaced)).opacity(0.55).frame(width: 40, alignment: .leading)
                            Text(tr(name)).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(value(i)).font(.system(size: 12, design: .rounded)).monospacedDigit()
                                .foregroundStyle(on ? Color.white : Color(white: 0.6))
                        }
                        .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? purple : Color.clear))
                        .foregroundStyle(on ? Color.white : Color(white: 0.84))
                    }
                    Text(tr("CAM 1 to 7: choose · wheel: adjust · ROLL held: fine · ESC: cancel · opener key: confirm"))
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

// MARK: Tone curve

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
                        Text(tr("Curve")).font(.system(size: 13, weight: .semibold))
                        Spacer()
                        ForEach(Array(Engine.CurveEditor.channels.enumerated()), id: \.offset) { i, ch in
                            let on = ch == c.channel
                            Text(["RGB", "R", "G", "B"][i])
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
                            Text(tr("Reading the curve…")).font(.system(size: 12)).foregroundStyle(Color(white: 0.6))
                        }
                    }
                    .frame(width: plot, height: plot)
                    .frame(maxWidth: .infinity)
                    HStack {
                        if !c.loading {
                            let p = c.points[c.selected]
                            Text(tr("Point \(c.selected + 1) / \(c.points.count)"))
                            Spacer()
                            Text(tr("X \(Int(p.x.rounded()))  ·  Y \(Int(p.y.rounded()))")).font(.system(size: 12, design: .monospaced))
                        }
                    }
                    .font(.system(size: 12)).foregroundStyle(Color(white: 0.75))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("SHTL: height · JOG: choose the point · SCRL: position"))
                        Text(tr("CAM 1–4: channel · CAM 7: add · CAM 8: remove · CUT: straighten"))
                        Text(tr("\(c.opener?.label ?? "Key"): confirm · ESC: cancel"))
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

// MARK: Grading wheels

struct GradeView: View {
    let engine: Engine
    let hover: HoverMap
    private let size: CGFloat = 112

    var body: some View {
        Group {
            if let g = engine.grade {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(tr("Grading")).font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(tr(Engine.GradeEditor.wheels[g.selected].name)).font(.system(size: 12)).foregroundStyle(Color(white: 0.7))
                    }
                    HStack(spacing: 10) {
                        ForEach(Array(Engine.GradeEditor.wheels.enumerated()), id: \.offset) { i, w in
                            wheel(i, w, selected: i == g.selected)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Mouse: click or drag in a wheel · CAM 1–4: choose the wheel"))
                        Text(tr("SHTL: hue · SCRL: saturation · JOG: luminance · ROLL: fine"))
                        Text(tr("CUT: reset the wheel · STOP/PLAY: confirm · ESC: cancel"))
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
            Text(tr(w.name)).font(.system(size: 11, weight: selected ? .semibold : .regular))
            Text(tr("H \(Int(hue.rounded()))° · S \(Int(sat.rounded()))"))
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(Color(white: 0.7))
            Text(tr("L \(lum > 0 ? "+" : "")\(Int(lum.rounded()))"))
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(Color(white: 0.7))
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.white.opacity(0.08) : Color.clear))
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("grade")) }) { hover.rows[i] = $0 }
    }
}

// MARK: Brief notification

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

// MARK: Key Map

struct KeyMapView: View {
    let engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Key Map · \(engine.profile.name)")).font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(tr("Release FULL VIEW to close")).font(.system(size: 12)).foregroundStyle(Color(white: 0.56))
            }
            SpeedEditorLayout(scale: mapScale, wheel: { legend }) { key, size in
                let shifted = engine.shiftKey != nil
                let d = shifted ? (main: engine.hudLabel(key).text, extra: nil as String?) : engine.describe(key)
                KeyCap(key: key, size: size, main: d.main, extra: d.extra,
                       hold: !shifted && (engine.profile.binding(key)?.press?.action.isHold ?? false),
                       selected: engine.shiftKey == key, zoom: textZoom)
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
            Text(tr(engine.wheelRole.label)).font(.system(size: 12 * textZoom, weight: .semibold)).multilineTextAlignment(.center)
            Text(tr(engine.shiftKey.map { "\($0.label) held: here is what the other keys do. Nothing is sent." }
                 ?? "Press STOP/PLAY to see the thumb layer. No key acts while the map is shown. In yellow: double press, long press or held key."))
                .font(.system(size: 10 * textZoom)).foregroundStyle(yellow.opacity(0.85)).multilineTextAlignment(.center)
        }
    }

    /// The map takes up almost the whole screen, combinations included.
    private var mapScale: CGFloat {
        let f = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let extra: CGFloat = engine.profile.combos.isEmpty ? 90 : 190
        let byH = (f.height * 0.95 - extra) / SpeedEditorGeometry.size.height
        let byW = (f.width * 0.95 - 40) / SpeedEditorGeometry.size.width
        return max(0.55, min(2.2, min(byH, byW)))
    }

    private var textZoom: CGFloat { max(1, mapScale / 0.8) }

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
                    Text(tr("Hold {}", g.held)).font(.system(size: 12, weight: .semibold)).foregroundStyle(yellow)
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(Array(stride(from: 0, to: g.items.count, by: 6)), id: \.self) { i in
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(g.items[i..<min(i + 6, g.items.count)], id: \.self) {
                                    Text(tr($0)).font(.system(size: 11)).foregroundStyle(Color(white: 0.72))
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

// MARK: Full Develop Panel

/// Positions of the full panel's rows (by slider identifier) and of its visible area, for hover.
final class FullHoverMap {
    var rows: [String: CGRect] = [:]
    var viewport = CGRect.zero
    /// Area of the curve graph, in the panel's coordinate space.
    var curveRect = CGRect.zero
    /// Grab radius of a point, in curve units (≈ 10 px).
    var hitRadius: Double { curveRect.width > 0 ? 10 / Double(curveRect.width) * 255 : 10 }
    func curveUnits(_ p: CGPoint) -> (x: Double, y: Double)? {
        guard curveRect.width > 0, viewport.contains(p), curveRect.contains(p) else { return nil }
        return (Double((p.x - curveRect.minX) / curveRect.width * 255), Double((curveRect.maxY - p.y) / curveRect.height * 255))
    }
    func target(at p: CGPoint) -> String? {
        guard viewport.contains(p) else { return nil }
        return rows.first(where: { $0.value.contains(p) })?.key
    }
}

struct FullPanelView: View {
    let engine: Engine
    let hover: FullHoverMap
    @State private var collapsed: Set<String> = []
    @State private var seeded = false
    @State private var lastDrag: TimeInterval = 0
    @State private var curveGrabbed = false

    private var maxHeight: CGFloat {
        let h = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }?.visibleFrame.height ?? 800
        return max(300, (h - 140) / PanelScale.shared.k)
    }

    var body: some View {
        Group {
            if engine.fullPanel {
                let activeID = engine.panel.activeParam.id
                VStack(spacing: 0) {
                    HStack {
                        Text(tr("Develop")).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text(tr("Hover + wheel · double-click: zero"))
                            .font(.system(size: 10.5)).foregroundStyle(Color(white: 0.56))
                    }
                    .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(Catalog.lightroomOrder.enumerated()), id: \.offset) { _, section in
                                let open = !collapsed.contains(section.0)
                                Button {
                                    if open { collapsed.insert(section.0) } else { collapsed.remove(section.0) }
                                } label: {
                                    HStack {
                                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                                            .rotationEffect(.degrees(open ? 90 : 0))
                                        Text(tr(section.0).uppercased()).font(.system(size: 10, weight: .bold, design: .rounded)).tracking(0.6)
                                        Spacer()
                                    }
                                    .foregroundStyle(Color(white: 0.62))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if open {
                                    if section.0 == "Tone curve" { curveEditor }
                                    ForEach(section.1, id: \.id) { p in row(p, active: p.id == activeID) }
                                }
                            }
                        }
                        .padding(.bottom, 6)
                    }
                    .frame(maxHeight: maxHeight)
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("full")) }) { hover.viewport = $0 }
                }
                .frame(width: 400)
                .background(RoundedRectangle(cornerRadius: 14).fill(surface))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(purple.opacity(0.9), lineWidth: 1.5))
                .coordinateSpace(name: "full")
                .onAppear {
                    if !seeded { seeded = true; collapsed = Set(Catalog.lightroomOrder.map(\.0).dropFirst()) }
                }
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: true, vertical: false)
    }

    private let plot: CGFloat = 240

    private func tint(_ ch: String) -> Color {
        switch ch {
        case "red": Color(red: 1.0, green: 0.27, blue: 0.23)
        case "green": Color(red: 0.19, green: 0.82, blue: 0.35)
        case "blue": Color(red: 0.25, green: 0.55, blue: 1.0)
        default: Color.white
        }
    }

    /// Tone curve like in Lightroom: channels, click to add, drag, double-click to remove.
    private var curveEditor: some View {
        let c = engine.fullCurve
        let tn = tint(c.channel)
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(Engine.CurveEditor.channels.enumerated()), id: \.offset) { i, ch in
                    let on = ch == c.channel
                    Button { engine.selectFullCurveChannel(ch) } label: {
                        Text(tr(["RGB", "Red", "Green", "Blue"][i]))
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 20)
                            .background(Capsule().fill(on ? tint(ch).opacity(0.9) : Color.white.opacity(0.08)))
                            .foregroundStyle(on ? Color.black.opacity(0.85) : Color(white: 0.75))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button { engine.fullCurveReset() } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 10, weight: .semibold))
                        .frame(width: 26, height: 20)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .foregroundStyle(Color(white: 0.75)).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35))
                Canvas { ctx, size in drawCurve(c, tn, ctx, size) }
                if c.loading { Text(tr("Reading the curve…")).font(.system(size: 11)).foregroundStyle(Color(white: 0.6)) }
            }
            .frame(width: plot, height: plot)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { d in
                    let u = { (pt: CGPoint) -> (Double, Double) in (Double(pt.x / plot * 255), Double((plot - pt.y) / plot * 255)) }
                    if !curveGrabbed {
                        curveGrabbed = true
                        let s = u(d.startLocation)
                        engine.fullCurveGrab(x: s.0, y: s.1, radius: 10 / Double(plot) * 255)
                    }
                    let l = u(d.location)
                    engine.fullCurveDrag(x: l.0, y: l.1)
                }
                .onEnded { _ in curveGrabbed = false })
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { e in
                engine.fullCurveRemove(x: Double(e.location.x / plot * 255), y: Double((plot - e.location.y) / plot * 255), radius: 10 / Double(plot) * 255)
            })
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("full")) }) { hover.curveRect = $0 }
            .onDisappear { hover.curveRect = .zero }
            HStack {
                if !c.loading, c.selected < c.points.count {
                    let p = c.points[c.selected]
                    Text(tr("Input \(Int(p.x.rounded())) · Output \(Int(p.y.rounded()))")).monospacedDigit()
                }
                Spacer()
                Text(tr("Click: point · double-click: remove")).foregroundStyle(Color(white: 0.5))
            }
            .font(.system(size: 10.5)).foregroundStyle(Color(white: 0.7))
            .frame(width: plot)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
    }

    private func drawCurve(_ c: Engine.CurveEditor, _ tn: Color, _ ctx: GraphicsContext, _ size: CGSize) {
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
        ctx.stroke(line, with: .color(tn), lineWidth: 2)
        for (i, p) in c.points.enumerated() {
            let sel = i == c.selected || i == engine.fullCurveHover
            let r: CGFloat = sel ? 6 : 4
            let q = pt(p.x, p.y)
            let dot = Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2))
            ctx.fill(dot, with: .color(sel ? .white : tn))
            if sel { ctx.stroke(dot, with: .color(tn), lineWidth: 2) }
        }
    }

    private func row(_ p: Param, active: Bool) -> some View {
        let v = engine.panel.values[p.id]
        return HStack(spacing: 8) {
            Text(tr(p.name)).font(.system(size: 12, weight: active ? .semibold : .regular)).lineLimit(1)
                .frame(width: 150, alignment: .leading)
                .foregroundStyle(active ? Color.white : Color(white: 0.76))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14)).frame(height: 4)
                    if let v {
                        let f = p.fraction(v)
                        if p.min < 0 {
                            let z = p.fraction(0)
                            Capsule().fill(active ? purple : Color.white.opacity(0.5)).frame(width: max(3, abs(f - z) * g.size.width), height: 4)
                                .offset(x: min(f, z) * g.size.width)
                        } else {
                            Capsule().fill(active ? purple : Color.white.opacity(0.5)).frame(width: max(3, f * g.size.width), height: 4)
                        }
                        Circle().fill(Color.white).frame(width: 9, height: 9).offset(x: f * (g.size.width - 9))
                    }
                }
                .frame(height: g.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                    let now = ProcessInfo.processInfo.systemUptime
                    guard now - lastDrag > 0.04 else { return }
                    lastDrag = now
                    let t = min(1, max(0, d.location.x / max(1, g.size.width)))
                    engine.setFull(p.id, p.min + t * (p.max - p.min))
                })
                .simultaneousGesture(TapGesture(count: 2).onEnded { engine.resetFull(p.id) })
            }
            .frame(height: 18)
            Text(v.map(p.format) ?? "…").font(.system(size: 11, design: .rounded)).monospacedDigit()
                .frame(width: 48, alignment: .trailing)
                .foregroundStyle(active ? Color.white : Color(white: 0.6))
        }
        .padding(.horizontal, 12).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(active ? purple.opacity(0.22) : Color.clear).padding(.horizontal, 4))
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("full")) }) { hover.rows[p.id] = $0 }
        .onDisappear { hover.rows[p.id] = nil }
    }
}
