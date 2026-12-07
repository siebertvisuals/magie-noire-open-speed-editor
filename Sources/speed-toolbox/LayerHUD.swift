import AppKit
import SpeedEditorKit
import SwiftUI
import ToolboxCore

private let hudSurface = Color(white: 0.11).opacity(0.92)
private let hudStroke = Color.white.opacity(0.09)
private let hudYellow = Color(red: 1.0, green: 0.84, blue: 0.04)

/// Rappel discret des touches de la couche active : le pavé du milieu et la barre du pouce.
/// Quand une touche Maj est tenue (le pouce), il montre ce que chaque touche devient.
struct LayerHUDView: View {
    let engine: Engine

    private static let rows: [[Key]] = [
        [.transition, .split, .snap, .rippleDelete],
        [.cam7, .cam8, .cam9, .liveOverwrite],
        [.cam4, .cam5, .cam6, .videoOnly],
        [.cam1, .cam2, .cam3, .audioOnly],
    ]

    private var layerName: String {
        let n = engine.profile.name
        return n.components(separatedBy: " · ").last ?? n
    }

    var body: some View {
        let shift = engine.shiftKey
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(layerName).font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 12)
                if let s = shift {
                    Text("\(s.label) tenu").font(.system(size: 10, weight: .semibold)).foregroundStyle(hudYellow)
                }
            }
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 4) {
                    ForEach(row, id: \.rawValue) { cell($0) }
                }
            }
            cell(.stopPlay, wide: true)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(hudSurface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(hudStroke))
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private func cell(_ key: Key, wide: Bool = false) -> some View {
        let l = engine.hudLabel(key)
        let isShift = engine.shiftKey == key
        return Text(l.text)
            .font(.system(size: 10))
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .multilineTextAlignment(.center)
            .frame(width: wide ? 4 * 78 + 12 : 78, height: 32)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(l.dimmed ? 0.04 : (engine.shiftKey != nil ? 0.16 : 0.10))))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(isShift ? hudYellow : Color.clear, lineWidth: 1.2))
            .opacity(l.dimmed && !isShift ? 0.45 : 1)
    }
}

// MARK: Saisie numérique

/// Fenêtre qui prend le clavier sans activer l'app : Lightroom reste au premier plan.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct ValueEntryView: View {
    let engine: Engine
    let entry: Engine.ValueEntry
    @State private var text: String
    @State private var invalid = false
    @FocusState private var focused: Bool

    init(engine: Engine, entry: Engine.ValueEntry) {
        self.engine = engine
        self.entry = entry
        let initial = entry.current.map { v in
            entry.decimals == 0 ? String(Int(v.rounded())) : String(format: "%.\(entry.decimals)f", v)
        } ?? ""
        _text = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.name).font(.system(size: 12, weight: .semibold))
            TextField("Valeur", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .medium, design: .rounded).monospacedDigit())
                .focused($focused)
                .onSubmit {
                    if !engine.submitValue(text) { invalid = true }
                }
                .onChange(of: text) { invalid = false }
                .onExitCommand { engine.closeValueEntry() }
            Text(invalid ? "Tapez un nombre" : "\(fmt(entry.min)) à \(fmt(entry.max)) · Entrée valide, Échap annule")
                .font(.system(size: 10))
                .foregroundStyle(invalid ? Color(red: 1, green: 0.4, blue: 0.4) : Color.white.opacity(0.55))
        }
        .padding(14)
        .frame(width: 250, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(hudSurface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(hudStroke))
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .onAppear { focused = true }
    }

    private func fmt(_ v: Double) -> String {
        entry.decimals == 0 ? String(Int(v)) : String(format: "%.\(min(entry.decimals, 2))f", v)
    }
}

final class ValueEntryController: NSObject, NSWindowDelegate {
    private let engine: Engine
    private let panel: KeyablePanel
    private var previousApp: NSRunningApplication?
    private var activated = false

    init(engine: Engine) {
        self.engine = engine
        panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 110),
                             styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        super.init()
        panel.isFloatingPanel = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.delegate = self
    }

    var isShown: Bool { panel.isVisible }

    func show(_ entry: Engine.ValueEntry) {
        previousApp = NSWorkspace.shared.frontmostApplication
        let host = NSHostingView(rootView: ValueEntryView(engine: engine, entry: entry))
        panel.contentView = host
        let size = host.fittingSize
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let f = screen?.visibleFrame ?? .zero
        var o = NSPoint(x: mouse.x + 28, y: mouse.y - 28 - size.height)
        o.x = min(max(o.x, f.minX + 8), f.maxX - size.width - 8)
        o.y = min(max(o.y, f.minY + 8), f.maxY - size.height - 8)
        panel.setFrame(NSRect(origin: o, size: size), display: true)
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        // Si le clavier n'arrive pas sans activer l'app, on l'active le temps de la saisie.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            if panel.isVisible, !panel.isKeyWindow {
                activated = true
                NSApp.activate(ignoringOtherApps: true)
                panel.makeKeyAndOrderFront(nil)
            }
        }
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        if activated {
            activated = false
            previousApp?.activate()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if engine.valueEntry != nil { engine.closeValueEntry() }
    }
}
