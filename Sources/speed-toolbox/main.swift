// speed-toolbox: the app (milestones M2 and M3).
//
// Menu bar icon, Floating Panel, Quick Menu, Key Map
// and notifications, above apps even in full screen, without taking
// their focus. The keys' behavior comes from the active profile
// (~/Library/Application Support/SpeedToolbox/config.json).

import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import LightroomKit
import SpeedEditorKit
import ToolboxCore

setvbuf(stdout, nil, _IOLBF, 0)
let start = Date()
/// Code of the key that produces this letter in the current keyboard layout
/// (AZERTY: Z is not in the same place as in QWERTY, and Cmd+W or Cmd+Q must never be sent by mistake).
func keyCodeForLetter(_ letter: Character) -> CGKeyCode? {
    guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
    let layout = unsafeBitCast(raw, to: CFData.self)
    let ptr = unsafeBitCast(CFDataGetBytePtr(layout), to: UnsafePointer<UCKeyboardLayout>.self)
    for code in 0..<128 {
        var dead: UInt32 = 0
        var len = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let r = UCKeyTranslate(ptr, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        if r == noErr, len == 1, let u = Unicode.Scalar(chars[0]), Character(u) == letter { return CGKeyCode(code) }
    }
    return nil
}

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
    var transportOn = false
    var transportStarted = false
    let menuModel = MenuBarModel()
    let popover = NSPopover()
    var lastBattery: Int?

    var deviceText = "Speed Editor: not connected"
    var battery: (charging: Bool, level: Int)?
    var configProblems: [String] = []

    var statusItem: NSStatusItem!
    var panel: OverlayPanel<PanelView>!
    var menuPanel: OverlayPanel<QuickMenuView>!
    var keyMapPanel: OverlayPanel<KeyMapView>!
    var presetPanel: OverlayPanel<PresetBrowserView>!
    var curvePanel: OverlayPanel<CurveView>!
    var gradePanel: OverlayPanel<GradeView>!
    var composePanel: OverlayPanel<ComposeView>!
    var fullPanelWindow: OverlayPanel<FullPanelView>!
    let fullHover = FullHoverMap()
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
        panel = OverlayPanel(PanelView(c: engine.panel, hover: hoverMap, hints: { [unowned self] in self.engine.comboHints(forGroup: $0) }), id: "params")
        menuPanel = OverlayPanel(QuickMenuView(engine: engine), id: "menu")
        keyMapPanel = OverlayPanel(KeyMapView(engine: engine))
        presetPanel = OverlayPanel(PresetBrowserView(engine: engine, hover: presetHover), id: "presets")
        curvePanel = OverlayPanel(CurveView(engine: engine), id: "curve")
        gradePanel = OverlayPanel(GradeView(engine: engine, hover: gradeHover), id: "grade")
        gradePanel.interactive = true
        composePanel = OverlayPanel(ComposeView(engine: engine), id: "compose")
        fullPanelWindow = OverlayPanel(FullPanelView(engine: engine, hover: fullHover), id: "full")
        toastPanel = OverlayPanel(ToastView(model: toastModel))
        hudPanel = OverlayPanel(LayerHUDView(engine: engine))
        entryController = ValueEntryController(engine: engine)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setupPopover()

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
                    // "Safari", "Photoshop"…: an app's name.
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    p.arguments = ["-a", target]
                    try? p.run()
                }
            }
        }
        engine.onFavoritesChange = { [weak self] _ in self?.saveFavorites() }
        engine.runLightroomMenu = { LightroomMenus.press($0) }
        // Preset preview: Cmd+Z undoes the preview (a single transaction). Only if
        // Lightroom is the frontmost app, to never undo anything else elsewhere.
        engine.undoLightroomEdit = { done in
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Config.lightroomBundleID else {
                log("Preview: Lightroom is not frontmost, undo ignored")
                done(); return
            }
            let src = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: keyCodeForLetter("z") ?? 6, keyDown: down)
                e?.flags = .maskCommand
                e?.post(tap: .cghidEventTap)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { done() }
        }
        ActionLibrarySource.shared.fetchPresets = { [weak self] in _ = self?.link.send(.presetNames) }
        engine.toast = { [weak self] t in self?.showToast(t) }
        engine.onPanelActivity = { [weak self] in self?.panelActivity() }
        engine.isPanelShown = { [weak self] in self?.panel.isShown ?? false }
        engine.onOverlayChange = { [weak self] in self?.overlaysChanged() }
        poster.onMissingPermission = { [weak self] in
            self?.showToast("Allow accessibility for shortcuts (System Settings)")
        }

        link.onConnectionChange = { [weak self] up in
            log(up ? "Lightroom: plugin connected." : "Lightroom: waiting for the plugin.")
            self?.engine.panel.connectionChanged(up)
            self?.refreshMenu()
        }
        link.onMessage = { [weak self] msg in
            guard let self else { return }
            switch msg {
            case .error(let e): log("Lightroom: error \(e)")
            case .module(let m): log("Lightroom: module \(m)")
            case .check(let f, let u, let miss): showCheckResult(found: f, untested: u, missing: miss)
            case .presetNames(let n): ActionLibrarySource.shared.presetNames = n
            default: break
            }
            engine.receive(msg)
            if case .module = msg { refreshMenu(); panel.relayout() }
        }

        session.onEvent = { [weak self] e in self?.handle(e) }
        transport.onConnect = { [weak self] t in
            self?.authAttempts = 0
            self?.deviceText = "Speed Editor: connected (\(t.transportName ?? "?"))"
            log("Speed Editor connected via \(t.transportName ?? "?").")
            self?.authenticate()
            self?.refreshMenu()
        }
        transport.onDisconnect = { [weak self] _ in
            guard let self else { return }
            reauthTimer?.invalidate()
            session.forgetHeldKeys()
            ledsReady = false
            deviceText = "Speed Editor: not connected"
            battery = nil
            log("Speed Editor disconnected.")
            refreshMenu()
        }

        // Every 16 ms: grouped wheel notches, long and double presses.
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
            if let id = app?.bundleIdentifier { self?.runningAppsChanged(adding: id) }
            self?.frontAppChanged(app?.bundleIdentifier)
        }
        ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == resolveBundleID { self?.resolveChanged(running: true) }
            // The list of open apps does not include the app that is starting yet: we add it by hand.
            if let id = app?.bundleIdentifier { self?.runningAppsChanged(adding: id) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.runningAppsChanged() }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == resolveBundleID { self?.resolveChanged(running: false) }
            // The list of open apps is not up to date in the notification yet.
            DispatchQueue.main.async { self?.runningAppsChanged() }
        }

        engine.keepAwakeApps = [resolveBundleID]
        frontAppChanged(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        let resolveRuns = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == resolveBundleID }
        pausedForResolve = resolveRuns && engine.config.pauseWhenResolveRuns
        runningAppsChanged()
        link.start()
        if !poster.trusted { log("Shortcuts and scrolling: \"Accessibility\" permission required.") }
        log("Speed Toolbox started. Profile: \(engine.profile.name). Hold FULL VIEW = key map.")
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
                log("Configuration read: \(url.path)")
            } catch {
                log("Unreadable configuration, default settings used: \(error)")
                showToast("Unreadable configuration: default settings")
            }
        } else {
            do {
                config.language = Language.systemDefault.rawValue   // first run: follow the Mac's language
                try config.save(to: url)
                log("Default configuration written: \(url.path)")
            } catch {
                log("Unable to write the configuration: \(error)")
            }
        }
        configProblems = config.problems()
        for p in configProblems { log("Configuration: \(p)") }
        engine.apply(config)
        PanelScale.shared.k = CGFloat(min(max(config.panelScale, 0.5), 1.2))
        overlayPlacementMode = config.panelPlacement
        if transportOn || pausedForResolve || engine.asleep { updateDevicePower() }
        refreshMenu()
    }

    func saveFavorites() {
        do { try engine.config.save(to: Self.configURL) } catch { log("Favorites not saved: \(error)") }
    }

    @objc func reloadConfig() {
        loadConfig()
        showToast(configProblems.isEmpty ? "Configuration reloaded" : "Configuration: \(configProblems.count) problem(s), see the terminal")
    }

    @objc func openSettings() {
        settingsModel.load(engine.config)
        settingsModel.onSave = { [weak self] config in
            guard let self else { return }
            do {
                try config.save(to: Self.configURL)
                loadConfig()
                settingsModel.load(engine.config)
                showToast(configProblems.isEmpty ? "Settings saved" : "Settings saved: \(configProblems.count) problem(s)")
            } catch {
                showToast("Unable to save: \(error.localizedDescription)")
            }
        }
        engine.onSuspendedKey = { [weak self] key in
            DispatchQueue.main.async { self?.settingsModel.selectedKey = key }
        }
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 840),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = tr("Speed Toolbox: settings")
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
        guard added > 0 else { showToast("Nothing to add: everything is already there"); return }
        do {
            try merged.save(to: Self.configURL)
            loadConfig()
            showToast("\(added) default setting(s) added")
        } catch {
            showToast("Unable to save: \(error.localizedDescription)")
        }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
            showToast(SMAppService.mainApp.status == .enabled ? "Launch at login enabled" : "Launch at login disabled")
        } catch {
            showToast("Launch at login failed: \(error.localizedDescription)")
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
        if !engine.profile.panel || engine.asleep { panel.hide() }
        updateJogLEDs()
        refreshMenu()
    }

    /// DaVinci Resolve wants the device for itself: we leave it to it.
    func resolveChanged(running: Bool) {
        guard engine.config.pauseWhenResolveRuns else { return }
        if running != pausedForResolve {
            pausedForResolve = running
            log(running ? "DaVinci Resolve is open: Speed Toolbox releases the device."
                        : "DaVinci Resolve closed: Speed Toolbox takes the device back.")
            if running { showToast("Speed Editor left to DaVinci Resolve") }
        }
        updateDevicePower()
    }

    /// Open apps (not only the frontmost): used for full sleep.
    func runningAppsChanged(adding extra: String? = nil) {
        var ids = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if let extra { ids.insert(extra) }
        let was = engine.asleep
        engine.setRunningApps(ids)
        if was != engine.asleep { log("Sleep: \(engine.asleep ? "yes" : "no") (open apps with a profile: \(ids.intersection(Set(engine.config.profiles.flatMap(\.apps))).sorted()))") }
        updateDevicePower()
    }

    /// Releases or resumes the link with the device: Resolve open, or full sleep.
    func updateDevicePower() {
        let release = pausedForResolve || engine.asleep
        log("Link: release=\(release) (resolve=\(pausedForResolve), sleep=\(engine.asleep)) active=\(transportOn) connected=\(transport.isConnected)")
        if release && transportOn {
            transportOn = false
            reauthTimer?.invalidate()
            if transport.isConnected { try? session.setLEDs([]); try? session.setJogLEDs([]) }
            transport.pause()
            session.forgetHeldKeys()
            ledsReady = false
            battery = nil
            if !pausedForResolve { log("No app with a profile is open: Speed Toolbox releases the device (sleep).") }
        } else if !release && !transportOn {
            transportOn = true
            log("Resuming the device.")
            if transportStarted { transport.resume() } else { transportStarted = true; _ = transport.start(on: .main) }
            // If the device has not come back after 3 s, we reopen the link.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, transportOn, !transport.isConnected else { return }
                log("Device absent after resuming: trying again.")
                transport.resume()
            }
        }
        deviceText = pausedForResolve ? "Speed Editor: left to DaVinci Resolve"
            : engine.asleep ? "Speed Editor: asleep" : (transport.isConnected ? deviceText : "Speed Editor: not connected")
        refreshMenu()
    }

    // MARK: Device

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
            log("Speed Editor ready.")
            authAttempts = 0
            reauthTimer?.invalidate()
            reauthTimer = Timer.scheduledTimer(withTimeInterval: max(30, timeout * 0.8), repeats: false) { [weak self] _ in
                self?.authenticate()
            }
        } catch {
            // Over Bluetooth, the first attempt sometimes fails right after connecting.
            authAttempts += 1
            log("Speed Editor: authentication failed (attempt \(authAttempts)): \(error)")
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
            log("key \(k.label) · profile \(engine.profile.name)")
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
    var shownAsleep = false

    func updateJogLEDs() {
        let role = engine.wheelRole
        guard transport.isConnected else { return }
        let awake: JogLEDs = switch role {
        case .adjust: .shuttle
        case .navigate: .jog
        case .scroll: .scroll
        }
        let leds: JogLEDs = engine.asleep ? [] : awake
        shownAsleep = engine.asleep
        try? session.setJogLEDs(leds)
        shownRole = role
    }

    // MARK: Affichages

    /// When the mouse moves over the panel, the hovered row becomes the adjusted slider.
    func hoverTick() {
        let m = NSEvent.mouseLocation
        guard m != lastMouse else { return }
        lastMouse = m
        if fullPanelWindow.isShown, engine.fullPanel {
            let ff = fullPanelWindow.panel.frame
            var overPoint: Int?
            if ff.contains(m) {
                let k = PanelScale.shared.k
                let p = CGPoint(x: (m.x - ff.minX) / k, y: (ff.maxY - m.y) / k)
                if let u = fullHover.curveUnits(p) {
                    overPoint = engine.fullCurveNearest(x: u.x, y: u.y, radius: fullHover.hitRadius)
                } else if let id = fullHover.target(at: p) { engine.hoverFull(id) }
            }
            engine.hoverFullCurvePoint(overPoint)
            return
        }
        if gradePanel.isShown, engine.grade != nil {
            let gf = gradePanel.panel.frame
            if gf.contains(m) {
                let p = CGPoint(x: (m.x - gf.minX) / PanelScale.shared.k, y: (gf.maxY - m.y) / PanelScale.shared.k)
                if !engine.gradeDragging, let i = gradeHover.rows.first(where: { $0.value.contains(p) })?.key { engine.selectWheel(i) }
            }
            return
        }
        if presetPanel.isShown, engine.presets != nil {
            let pf = presetPanel.panel.frame
            if pf.contains(m) {
                let p = CGPoint(x: (m.x - pf.minX) / PanelScale.shared.k, y: (pf.maxY - m.y) / PanelScale.shared.k)
                if let row = presetHover.rows.first(where: { $0.value.contains(p) })?.key { engine.hoverPreset(row) }
            }
            return
        }
        let f = panel.panel.frame
        guard panel.isShown, engine.panel.inDevelop, !engine.panel.isChoosing, f.contains(m) else { return }
        let p = CGPoint(x: (m.x - f.minX) / PanelScale.shared.k, y: (f.maxY - m.y) / PanelScale.shared.k)
        let c = engine.panel
        let t = hoverMap.target(at: p, in: c)
        if let t {
            c.hover(group: t.group, param: t.param ?? c.lastUsed[t.group])
        }
    }

    func panelActivity() {
        if engine.fullPanel { return }   // the full panel replaces the small panel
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
            if engine.compose != nil {
                if composePanel.isShown { composePanel.relayout() } else { composePanel.show(.nearMouse) }
            } else {
                composePanel.hide()
            }
            if engine.fullPanel {
                if fullPanelWindow.isShown { fullPanelWindow.relayout() } else { fullPanelWindow.show(.nearMouse) }
            } else {
                fullPanelWindow.hide()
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
            if engine.wheelRole != shownRole || engine.asleep != shownAsleep { updateJogLEDs(); refreshMenu() }
            updateHUD()
            updateEntry()
        }
    }

    // MARK: LEDs, mini-HUD, entry, check

    /// Lights the LEDs of held keys, of the Shift layer and of auto-advance.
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
        if engine.keyMapVisible || engine.asleep { want = false }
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
        guard engine.panel.connected else { showToast("Lightroom: plugin not connected"); return }
        guard engine.panel.inDevelop else { showToast("Switch to Develop to check the settings"); return }
        var ids: [String] = []
        for (_, params) in Catalog.known { for p in params where !ids.contains(p.id) { ids.append(p.id) } }
        for g in Catalog.masking { for p in g.params where !ids.contains(p.id) { ids.append(p.id) } }
        for w in Engine.GradeEditor.wheels { for id in [w.hue, w.sat, w.lum] where !ids.contains(id) { ids.append(id) } }
        _ = link.send(.check(ids))
        showToast("Checking the settings…")
    }

    func showCheckResult(found: Int, untested: Int, missing: [String]) {
        log("Check: \(found) found, \(untested) local not tested, not found: \(missing.joined(separator: ", "))")
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = missing.isEmpty ? tr("All settings respond") : tr("\(missing.count) setting(s) not found")
            var info = tr("\(found) settings found in this version of Lightroom.")
            if !missing.isEmpty { info += "\n\n" + tr("Not found:") + "\n" + missing.joined(separator: "\n") }
            if untested > 0 { info += "\n\n" + tr("\(untested) mask settings not tested: open the Masking tool with a mask selected, then run the check again.") }
            alert.informativeText = info
            alert.runModal()
        }
    }

    func showToast(_ message: String) {
        let text = tr(message)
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

    // MARK: Menu bar

    func refreshMenu() {
        guard let statusItem else { return }
        if let b = battery { lastBattery = b.level }
        let batteryText = battery.map { "\($0.level) %\($0.charging ? " ⚡︎" : "")" }
        if let button = statusItem.button {
            let asleep = engine.asleep && !pausedForResolve
            button.image = NSImage(systemSymbolName: asleep ? "moon" : "dial.medium", accessibilityDescription: "Speed Toolbox")
            button.imagePosition = .imageLeading
            button.title = batteryText.map { " \($0)" } ?? ""
            button.appearsDisabled = !transport.isConnected
            button.target = self
            button.action = #selector(togglePopover)
        }
        statusItem.menu = nil

        let m = menuModel
        m.link = pausedForResolve ? .resolve : engine.asleep ? .asleep : transport.isConnected ? .active : .searching
        m.transportName = transport.transportName ?? ""
        m.battery = battery
        m.lastBattery = lastBattery
        m.lightroomUp = engine.panel.connected
        m.module = moduleName(engine.panel.module)
        m.profile = engine.profile.name
        m.wheel = engine.wheelRole.label
        m.showLogin = Bundle.main.bundlePath.hasSuffix(".app")
        m.loginOn = SMAppService.mainApp.status == .enabled
        m.accessibilityOK = poster.trusted
        m.problems = configProblems.count
    }

    func setupPopover() {
        let m = menuModel
        func act(_ f: @escaping () -> Void) -> () -> Void { { [weak self] in self?.popover.performClose(nil); f() } }
        m.actions = [
            "settings": act { [unowned self] in openSettings() },
            "check": act { [unowned self] in checkParams() },
            "defaults": act { [unowned self] in addDefaults() },
            "openConfig": act { [unowned self] in openConfig() },
            "reload": act { [unowned self] in reloadConfig() },
            "access": act { [unowned self] in askAccessibility() },
            "quit": act { NSApp.terminate(nil) },
            "login": { [unowned self] in toggleLogin(); refreshMenu() },
        ]
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MenuBarView(m: m))
    }

    @objc func togglePopover() {
        if popover.isShown { popover.performClose(nil); return }
        refreshMenu()
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
