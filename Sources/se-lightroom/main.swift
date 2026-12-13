// se-lightroom : démo du jalon M1.
//
// La molette du Speed Editor règle un réglage de Lightroom Classic (module
// Développement) via le plugin Speed Toolbox ; la valeur relue s'affiche.
//
//   molette      régler (64 pas par tour)
//   ROLL tenu    réglage précis (pas ÷ 4)
//   TRIM IN      réglage suivant (Exposition → Contraste → …)
//   CUT          réinitialiser le réglage
//   Ctrl-C       quitter

import Foundation
import LightroomKit
import SpeedEditorKit

setvbuf(stdout, nil, _IOLBF, 0)
let start = Date()
func log(_ s: String) { print(String(format: "[%7.2f] ", Date().timeIntervalSince(start)) + s) }

struct Param { let id: String; let name: String; let step: Double; let decimals: Int }
let params = [
    Param(id: "Exposure2012", name: "Exposition", step: 0.05, decimals: 2),
    Param(id: "Contrast2012", name: "Contraste", step: 1, decimals: 0),
    Param(id: "Highlights2012", name: "Hautes lumières", step: 1, decimals: 0),
    Param(id: "Shadows2012", name: "Ombres", step: 1, decimals: 0),
    Param(id: "Whites2012", name: "Blancs", step: 1, decimals: 0),
    Param(id: "Blacks2012", name: "Noirs", step: 1, decimals: 0),
]
var current = 0
var param: Param { params[current] }

let transport = IOKitSpeedEditorTransport()
let session = SpeedEditorSession(transport: transport)
let link = LightroomLink()
var stepper = WheelStepper(stepsPerTurn: 64)
var skipFirstJog = true
var pendingSteps = 0.0
var sentAt: Date?
var latencies: [Double] = []
var reauthTimer: Timer?
var module = "?"

var fine: Bool { session.held.contains(Key.roll.rawValue) }

func show(_ v: Double, for id: String) {
    guard let p = params.first(where: { $0.id == id }) else { return }
    var line = "\(p.name) = " + String(format: "%.\(p.decimals)f", v)
    if let t = sentAt {
        let ms = Date().timeIntervalSince(t) * 1000
        latencies.append(ms)
        line += String(format: "   (aller-retour %.0f ms)", ms)
        sentAt = nil
    }
    log(line)
}

func selectParam(_ i: Int) {
    current = i % params.count
    stepper.reset()
    pendingSteps = 0
    log("→ réglage actif : \(param.name)")
    link.send(.get(param.id))
}

// Les crans de molette sont regroupés et envoyés au plus toutes les 16 ms.
Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { _ in
    guard pendingSteps != 0, link.isConnected else { return }
    let delta = pendingSteps * param.step
    pendingSteps = 0
    if sentAt == nil { sentAt = Date() }
    link.send(.add(param.id, delta))
}

link.onConnectionChange = { up in
    log(up ? "Lightroom : plugin connecté." : "Lightroom : en attente du plugin (Lightroom ouvert, plugin activé ?)…")
    if up { link.send(.get(param.id)) }
}
link.onMessage = { msg in
    switch msg {
    case .value(let id, let v): show(v, for: id)
    case .module(let m):
        module = m
        log("Lightroom : module \(m)\(m == "develop" ? "" : " (passez en Développement pour régler)")")
        if m == "develop" { link.send(.get(param.id)) }
    case .pong, .presets, .presetNames, .curve, .tool, .range, .check, .previewDone: break
    case .error(let e): log("Lightroom : erreur \(e)"); sentAt = nil
    case .unknown(let l): log("Lightroom : message inconnu « \(l) »")
    }
}

func authenticate() {
    do {
        let timeout = try session.authenticate()
        try session.setJogMode(.relative)
        try session.setJogLEDs(.shuttle)
        try session.setLEDs([])
        skipFirstJog = true
        stepper.reset()
        log("Speed Editor prêt.")
        reauthTimer?.invalidate()
        reauthTimer = Timer.scheduledTimer(withTimeInterval: max(30, timeout * 0.8), repeats: false) { _ in authenticate() }
    } catch {
        log("Speed Editor : échec de l'authentification : \(error)")
    }
}

session.onEvent = { event in
    switch event {
    case .jog(_, let v):
        if skipFirstJog { skipFirstJog = false; return }
        let steps = stepper.feed(v)
        if steps != 0 { pendingSteps += Double(steps) * (fine ? 0.25 : 1) }
    case .keyDown(let code):
        switch Key(rawValue: code) {
        case .trimIn: selectParam(current + 1)
        case .cut:
            sentAt = Date()
            link.send(.reset(param.id))
        case .roll: log("mode précis")
        default: break
        }
    case .keyUp(let code):
        if Key(rawValue: code) == .roll { log("mode normal") }
    case .battery(let charging, let level):
        log("batterie \(level) %\(charging ? " (en charge)" : "")")
    case .unknownReport: break
    }
}

transport.onConnect = { t in
    log("Speed Editor connecté via \(t.transportName ?? "?").")
    authenticate()
}
transport.onDisconnect = { _ in
    reauthTimer?.invalidate()
    session.forgetHeldKeys()
    log("Speed Editor déconnecté.")
}

signal(SIGINT, SIG_IGN)
let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigint.setEventHandler {
    try? session.setLEDs([])
    try? session.setJogLEDs([])
    if !latencies.isEmpty {
        let sorted = latencies.sorted()
        log(String(format: "Aller-retour : médiane %.0f ms, 90 %% sous %.0f ms, sur %d mesures.",
                   sorted[sorted.count / 2], sorted[Int(Double(sorted.count - 1) * 0.9)], sorted.count))
    }
    exit(0)
}
sigint.resume()

log("Molette = régler · ROLL tenu = précis · TRIM IN = réglage suivant · CUT = réinitialiser · Ctrl-C = quitter")
transport.start(on: .main)
link.start()
RunLoop.main.run()
