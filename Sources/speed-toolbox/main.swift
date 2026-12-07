// speed-toolbox : l'app (jalons M2 et M3).
//
// Icône dans la barre de menus, Panneau flottant, Menu rapide, Carte des
// touches et notifications, au-dessus des apps même en plein écran, sans leur
// prendre le focus. Le comportement des touches vient du profil actif
// (~/Library/Application Support/SpeedToolbox/config.json).

import AppKit
import ServiceManagement
import SwiftUI
import LightroomKit
import SpeedEditorKit
import ToolboxCore

setvbuf(stdout, nil, _IOLBF, 0)
let start = Date()
func log(_ s: String) { print(String(format: "[%7.2f] ", Date().timeIntervalSince(start)) + s) }

let resolveBundleID = "com.blackmagic-design.DaVinciResolve"

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let transport = IOKitSpeedEditorTransport()
    lazy var session = SpeedEditorSession(transport: transport)
    let link = LightroomLink()
    let engine = Engine()
    let poster = InputPoster()
    var stepper = WheelStepper(stepsPerTurn: 64)
    var skipFirstJog = true
    var reauthTimer: Timer?
    var hideTimer: Timer?
    var toastTimer: Timer?
    var pausedForResolve = false

    var deviceText = "Speed Editor : non connecté"
    var battery: (charging: Bool, level: Int)?
    var configProblems: [String] = []

    var statusItem: NSStatusItem!
    var panel: OverlayPanel<PanelView>!
    var menuPanel: OverlayPanel<QuickMenuView>!
    var keyMapPanel: OverlayPanel<KeyMapView>!
    var presetPanel: OverlayPanel<PresetBrowserView>!
    var curvePanel: OverlayPanel<CurveView>!
    var gradePanel: OverlayPanel<GradeView>!
    var hudPanel: OverlayPanel<LayerHUDView>!
    var entryController: ValueEntryController!
    var ledsShown: LEDs?
    var ledsReady = false
    var hudUntil = Date.distantPast
    var lastHUDProfile = ""
    let gradeHover = HoverMap()
    var toastPanel: OverlayPanel<ToastView>!
    let toastModel = ToastModel()
    let hoverMap = HoverMap()
    let presetHover = HoverMap()
    var lastMouse = NSPoint.zero
    var settingsWindow: NSWindow?
    lazy var settingsModel = SettingsModel(config: engine.config)

    var hideDelay: TimeInterval { engine.config.hideDelay }

    static let configURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/SpeedToolbox/config.json")

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = OverlayPanel(PanelView(c: engine.panel, hover: hoverMap, hints: { [unowned self] in self.engine.comboHints(forGroup: $0) }))
        menuPanel = OverlayPanel(QuickMenuView(engine: engine))
        keyMapPanel = OverlayPanel(KeyMapView(engine: engine))
        presetPanel = OverlayPanel(PresetBrowserView(engine: engine, hover: presetHover))
        curvePanel = OverlayPanel(CurveView(engine: engine))
        gradePanel = OverlayPanel(GradeView(engine: engine, hover: gradeHover))
        toastPanel = OverlayPanel(ToastView(model: toastModel))
        hudPanel = OverlayPanel(LayerHUDView(engine: engine))
        entryController = ValueEntryController(engine: engine)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        loadConfig()

        engine.send = { [weak self] cmd in _ = self?.link.send(cmd) }
        engine.postShortcut = { [weak self] s in self?.poster.post(s) }
        engine.postScroll = { [weak self] n in self?.poster.scroll(n) }
        engine.typeText = { [weak self] t in self?.poster.type(t) }
        engine.openTarget = { target in
            if target.contains("://"), let url = URL(string: target) {
                NSWorkspace.shared.open(url)
            } else {
                let path = (target as NSString).expandingTildeInPath
                if FileManager.default.fileExists(atPath: path) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                } else {
                    // « Safari », « Photoshop »… : le nom d'une app.
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    p.arguments = ["-a", target]
                    try? p.run()
                }
            }
        }
        engine.toast = { [weak self] t in self?.showToast(t) }
        engine.onPanelActivity = { [weak self] in self?.panelActivity() }
        engine.onOverlayChange = { [weak self] in self?.overlaysChanged() }
        poster.onMissingPermission = { [weak self] in
            self?.showToast("Autorisez l'accessibilité pour les raccourcis (Réglages Système)")
        }

        link.onConnectionChange = { [weak self] up in
            log(up ? "Lightroom : plugin connecté." : "Lightroom : en attente du plugin.")
            self?.engine.panel.connectionChanged(up)
            self?.refreshMenu()
        }
        link.onMessage = { [weak self] msg in
            guard let self else { return }
            switch msg {
            case .error(let e): log("Lightroom : erreur \(e)")
            case .module(let m): log("Lightroom : module \(m)")
            case .check(let f, let u, let miss): showCheckResult(found: f, untested: u, missing: miss)
            default: break
            }
            engine.receive(msg)
            if case .module = msg { refreshMenu(); panel.relayout() }
        }

        session.onEvent = { [weak self] e in self?.handle(e) }
        transport.onConnect = { [weak self] t in
            self?.authAttempts = 0
            self?.deviceText = "Speed Editor : connecté (\(t.transportName ?? "?"))"
            log("Speed Editor connecté via \(t.transportName ?? "?").")
            self?.authenticate()
            self?.refreshMenu()
        }
        transport.onDisconnect = { [weak self] _ in
            guard let self else { return }
            reauthTimer?.invalidate()
            session.forgetHeldKeys()
            ledsReady = false
            deviceText = "Speed Editor : non connecté"
            battery = nil
            log("Speed Editor déconnecté.")
            refreshMenu()
        }

        // Toutes les 16 ms : crans de molette groupés, appuis longs et doubles.
        Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { [weak self] _ in
            guard let self else { return }
            engine.tick(at: ProcessInfo.processInfo.systemUptime)
            engine.panel.flush()
            hoverTick()
            syncLEDs()
        }

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.frontAppChanged(app?.bundleIdentifier)
        }
        ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == resolveBundleID { self?.resolveChanged(running: true) }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == resolveBundleID { self?.resolveChanged(running: false) }
        }

        frontAppChanged(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        let resolveRuns = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == resolveBundleID }
        if resolveRuns && engine.config.pauseWhenResolveRuns {
            resolveChanged(running: true)
        } else {
            _ = transport.start(on: .main)
        }
        link.start()
        if !poster.trusted { log("Raccourcis et défilement : autorisation « Accessibilité » requise.") }
        log("Speed Toolbox lancé. Profil : \(engine.profile.name). Tenir FULL VIEW = carte des touches.")
    }

    func applicationWillTerminate(_ note: Notification) {
        try? session.setLEDs([])
        try? session.setJogLEDs([])
    }

    // MARK: Configuration

    func loadConfig() {
        let url = Self.configURL
        var config = Config.defaults
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                config = try Config.load(from: url)
                log("Configuration lue : \(url.path)")
            } catch {
                log("Configuration illisible, réglages par défaut utilisés : \(error)")
                showToast("Configuration illisible : réglages par défaut")
            }
        } else {
            do {
                try Config.defaults.save(to: url)
                log("Configuration par défaut écrite : \(url.path)")
            } catch {
                log("Impossible d'écrire la configuration : \(error)")
            }
        }
        configProblems = config.problems()
        for p in configProblems { log("Configuration : \(p)") }
        engine.apply(config)
        refreshMenu()
    }

    @objc func reloadConfig() {
        loadConfig()
        showToast(configProblems.isEmpty ? "Configuration rechargée" : "Configuration : \(configProblems.count) problème(s), voir le terminal")
    }

    @objc func openSettings() {
        settingsModel.load(engine.config)
        settingsModel.onSave = { [weak self] config in
            guard let self else { return }
            do {
                try config.save(to: Self.configURL)
                loadConfig()
                settingsModel.load(engine.config)
                showToast(configProblems.isEmpty ? "Réglages enregistrés" : "Réglages enregistrés : \(configProblems.count) problème(s)")
            } catch {
                showToast("Enregistrement impossible : \(error.localizedDescription)")
            }
        }
        engine.onSuspendedKey = { [weak self] key in
            DispatchQueue.main.async { self?.settingsModel.selectedKey = key }
        }
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 840),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Speed Toolbox : réglages"
            w.contentView = NSHostingView(rootView: SettingsView(model: settingsModel))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settingsWindow = w
        }
        engine.suspended = true
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        engine.suspended = false
    }

    @objc func addDefaults() {
        let (merged, added) = engine.config.addingMissingDefaults()
        guard added > 0 else { showToast("Rien à ajouter : tout est déjà là"); return }
        do {
            try merged.save(to: Self.configURL)
            loadConfig()
            showToast("\(added) réglage(s) par défaut ajouté(s)")
        } catch {
            showToast("Enregistrement impossible : \(error.localizedDescription)")
        }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
            showToast(SMAppService.mainApp.status == .enabled ? "Démarrage automatique activé" : "Démarrage automatique désactivé")
        } catch {
            showToast("Démarrage automatique impossible : \(error.localizedDescription)")
        }
        refreshMenu()
    }

    @objc func openConfig() {
        NSWorkspace.shared.open(Self.configURL)
    }

    @objc func askAccessibility() {
        poster.requestPermission()
    }

    // MARK: Apps

    func frontAppChanged(_ id: String?) {
        guard id != Bundle.main.bundleIdentifier else { return }
        engine.frontAppChanged(id)
        if !engine.profile.panel { panel.hide() }
        updateJogLEDs()
        refreshMenu()
    }

    /// DaVinci Resolve veut l'appareil pour lui : on le lui laisse.
    func resolveChanged(running: Bool) {
        guard engine.config.pauseWhenResolveRuns else { return }
        if running && !pausedForResolve {
            pausedForResolve = true
            reauthTimer?.invalidate()
            transport.stop()
            session.forgetHeldKeys()
            deviceText = "Speed Editor : laissé à DaVinci Resolve"
            log("DaVinci Resolve est ouvert : Speed Toolbox libère l'appareil.")
            showToast("Speed Editor laissé à DaVinci Resolve")
        } else if !running && pausedForResolve {
            pausedForResolve = false
            deviceText = "Speed Editor : non connecté"
            log("DaVinci Resolve fermé : Speed Toolbox reprend l'appareil.")
            _ = transport.start(on: .main)
        }
        refreshMenu()
    }

    // MARK: Appareil

    var authAttempts = 0

    func authenticate() {
        do {
            let timeout = try session.authenticate()
            try session.setJogMode(.relative)
            try session.setLEDs([])
            ledsShown = []
            ledsReady = true
            updateJogLEDs()
            skipFirstJog = true
            stepper.reset()
            log("Speed Editor prêt.")
            authAttempts = 0
            reauthTimer?.invalidate()
            reauthTimer = Timer.scheduledTimer(withTimeInterval: max(30, timeout * 0.8), repeats: false) { [weak self] _ in
                self?.authenticate()
            }
        } catch {
            // En Bluetooth, la première tentative échoue parfois juste après la connexion.
            authAttempts += 1
            log("Speed Editor : échec de l'authentification (essai \(authAttempts)) : \(error)")
            reauthTimer?.invalidate()
            if authAttempts < 4 && transport.isConnected {
                reauthTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                    self?.authenticate()
                }
            }
        }
    }

    func handle(_ event: SpeedEditorEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        switch event {
        case .jog(_, let v):
            if skipFirstJog { skipFirstJog = false; return }
            engine.wheel(stepper.feed(v))
        case .keyDown(let code):
            guard let k = Key(rawValue: code) else { return }
            stepper.reset()
            log("touche \(k.label) · profil \(engine.profile.name)")
            engine.keyDown(k, at: now)
        case .keyUp(let code):
            guard let k = Key(rawValue: code) else { return }
            engine.keyUp(k, at: now)
        case .battery(let charging, let level):
            battery = (charging, level)
            refreshMenu()
        case .unknownReport:
            break
        }
    }

    var shownRole: WheelRole?

    func updateJogLEDs() {
        let role = engine.wheelRole
        guard transport.isConnected else { return }
        let leds: JogLEDs = switch role {
        case .adjust: .shuttle
        case .navigate: .jog
        case .scroll: .scroll
        }
        try? session.setJogLEDs(leds)
        shownRole = role
    }

    // MARK: Affichages

    /// Quand la souris bouge au-dessus du panneau, la ligne survolée devient le curseur réglé.
    func hoverTick() {
        let m = NSEvent.mouseLocation
        guard m != lastMouse else { return }
        lastMouse = m
        if gradePanel.isShown, engine.grade != nil {
            let gf = gradePanel.panel.frame
            if gf.contains(m) {
                let p = CGPoint(x: m.x - gf.minX, y: gf.maxY - m.y)
                if let i = gradeHover.rows.first(where: { $0.value.contains(p) })?.key { engine.selectWheel(i) }
            }
            return
        }
        if presetPanel.isShown, engine.presets != nil {
            let pf = presetPanel.panel.frame
            if pf.contains(m) {
                let p = CGPoint(x: m.x - pf.minX, y: pf.maxY - m.y)
                if let row = presetHover.rows.first(where: { $0.value.contains(p) })?.key { engine.hoverPreset(row) }
            }
            return
        }
        let f = panel.panel.frame
        guard panel.isShown, engine.panel.inDevelop, !engine.panel.isChoosing, f.contains(m) else { return }
        let p = CGPoint(x: m.x - f.minX, y: f.maxY - m.y)
        let c = engine.panel
        let t = hoverMap.target(at: p, shownGroup: c.shownGroupIndex)
        if let t {
            c.hover(group: t.group, param: t.param ?? c.lastUsed[t.group])
        }
    }

    func panelActivity() {
        DispatchQueue.main.async { [self] in
            if panel.isShown { panel.relayout() } else { panel.show(.nearMouse) }
            armHideTimer()
        }
    }

    func armHideTimer() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: hideDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            if engine.panel.isChoosing { armHideTimer(); return }
            if panel.panel.frame.contains(NSEvent.mouseLocation) { armHideTimer(); return }
            if engine.panelPinned && engine.profile.panel { return }
            panel.hide(animated: true)
        }
    }

    func overlaysChanged() {
        DispatchQueue.main.async { [self] in
            if engine.menu != nil {
                if menuPanel.isShown { menuPanel.relayout() } else { menuPanel.show(.nearMouse) }
            } else {
                menuPanel.hide()
            }
            if engine.presets != nil {
                if presetPanel.isShown { presetPanel.relayout() } else { presetPanel.show(.nearMouse) }
            } else {
                presetPanel.hide()
            }
            if engine.curve != nil {
                if curvePanel.isShown { curvePanel.relayout() } else { curvePanel.show(.nearMouse) }
            } else {
                curvePanel.hide()
            }
            if engine.grade != nil {
                if gradePanel.isShown { gradePanel.relayout() } else { gradePanel.show(.nearMouse) }
            } else {
                gradePanel.hide()
            }
            if engine.keyMapVisible {
                if !keyMapPanel.isShown { keyMapPanel.show(.center) }
            } else {
                keyMapPanel.hide()
            }
            if engine.panelPinned && engine.profile.panel {
                if !panel.isShown { panel.show(.nearMouse) }
            } else if panel.isShown {
                armHideTimer()
            }
            if engine.wheelRole != shownRole { updateJogLEDs(); refreshMenu() }
            updateHUD()
            updateEntry()
        }
    }

    // MARK: LED, mini-HUD, saisie, vérification

    /// Allume les LED des touches tenues, de la couche Maj et de l'avance auto.
    func syncLEDs() {
        guard ledsReady, transport.isConnected else { return }
        var want = LEDs()
        for k in engine.activeLEDs() { if let l = k.led { want.insert(l) } }
        guard want != ledsShown else { return }
        do { try session.setLEDs(want); ledsShown = want } catch { ledsReady = false }
    }

    func updateHUD() {
        let mode = engine.config.hudMode
        let inApp = engine.profile.panel && !engine.profile.apps.isEmpty
        var want = false
        switch mode {
        case "always": want = inApp
        case "off": want = false
        default:
            if engine.profile.name != lastHUDProfile {
                lastHUDProfile = engine.profile.name
                if inApp {
                    hudUntil = Date().addingTimeInterval(3)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) { [weak self] in self?.updateHUD() }
                }
            }
            want = inApp && (engine.shiftIsLayer || hudUntil > Date())
        }
        if engine.keyMapVisible { want = false }
        if want {
            if hudPanel.isShown { hudPanel.relayout() } else { hudPanel.show(.bottomRight) }
        } else {
            hudPanel.hide(animated: true)
        }
    }

    func updateEntry() {
        if let e = engine.valueEntry {
            if !entryController.isShown { entryController.show(e) }
        } else {
            entryController.hide()
        }
    }

    @objc func checkParams() {
        guard engine.panel.connected else { showToast("Lightroom : plugin non connecté"); return }
        guard engine.panel.inDevelop else { showToast("Passez en Développement pour vérifier les réglages"); return }
        var ids: [String] = []
        for (_, params) in Catalog.known { for p in params where !ids.contains(p.id) { ids.append(p.id) } }
        for g in Catalog.masking { for p in g.params where !ids.contains(p.id) { ids.append(p.id) } }
        for w in Engine.GradeEditor.wheels { for id in [w.hue, w.sat, w.lum] where !ids.contains(id) { ids.append(id) } }
        _ = link.send(.check(ids))
        showToast("Vérification des réglages…")
    }

    func showCheckResult(found: Int, untested: Int, missing: [String]) {
        log("Vérification : \(found) trouvés, \(untested) locaux non testés, introuvables : \(missing.joined(separator: ", "))")
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = missing.isEmpty ? "Tous les réglages répondent" : "\(missing.count) réglage(s) introuvable(s)"
            var info = "\(found) réglages trouvés dans cette version de Lightroom."
            if !missing.isEmpty { info += "\n\nIntrouvables :\n" + missing.joined(separator: "\n") }
            if untested > 0 { info += "\n\n\(untested) réglages de masque non testés : ouvrez l'outil Masques avec un masque sélectionné, puis relancez la vérification." }
            alert.informativeText = info
            alert.runModal()
        }
    }

    func showToast(_ text: String) {
        log("→ \(text)")
        toastModel.text = text
        DispatchQueue.main.async { [self] in
            toastPanel.show(.topCenter)
            toastTimer?.invalidate()
            toastTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
                self?.toastPanel.hide(animated: true)
            }
        }
    }

    // MARK: Barre de menus

    func refreshMenu() {
        guard let statusItem else { return }
        let batteryText = battery.map { "\($0.level) %\($0.charging ? " ⚡︎" : "")" }
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "dial.medium", accessibilityDescription: "Speed Toolbox")
            button.imagePosition = .imageLeading
            button.title = batteryText.map { " \($0)" } ?? ""
            button.appearsDisabled = !transport.isConnected
        }

        let menu = NSMenu()
        func info(_ s: String) {
            let item = NSMenuItem(title: s, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        func command(_ title: String, _ action: Selector, _ key: String = "") {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
        }
        info(deviceText)
        if let b = battery { info("Batterie : \(b.level) %\(b.charging ? " (en charge)" : "")") }
        info(engine.panel.connected ? "Lightroom : plugin connecté" : "Lightroom : en attente du plugin")
        if engine.panel.connected { info("Module : \(moduleName(engine.panel.module))") }
        menu.addItem(.separator())
        info("Profil : \(engine.profile.name)")
        info(engine.wheelRole.label)
        if !poster.trusted { command("Autoriser les raccourcis (Accessibilité)…", #selector(askAccessibility)) }
        if !configProblems.isEmpty { info("Configuration : \(configProblems.count) problème(s)") }
        menu.addItem(.separator())
        info("Tenir FULL VIEW : carte des touches")
        if Bundle.main.bundlePath.hasSuffix(".app") {
            let item = NSMenuItem(title: "Lancer à l'ouverture de session", action: #selector(toggleLogin), keyEquivalent: "")
            item.target = self
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
            menu.addItem(item)
        }
        command("Réglages…", #selector(openSettings), ",")
        command("Vérifier les réglages Lightroom", #selector(checkParams))
        command("Ajouter les nouveautés par défaut", #selector(addDefaults))
        command("Ouvrir le fichier de configuration", #selector(openConfig))
        command("Recharger la configuration", #selector(reloadConfig), "r")
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quitter Speed Toolbox", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
