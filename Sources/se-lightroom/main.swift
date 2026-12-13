// se-lightroom: milestone M1 demo.
//
// The Speed Editor wheel adjusts a Lightroom Classic setting (Develop
// module) through the Speed Toolbox plugin; the value read back is shown.
//
//   wheel       adjust (64 steps per turn)
//   ROLL held   fine adjustment (step ÷ 4)
//   TRIM IN     next setting (Exposure → Contrast → …)
//   CUT         reset the setting
//   Ctrl-C      quit

import Foundation
import LightroomKit
import SpeedEditorKit

setvbuf(stdout, nil, _IOLBF, 0)
let start = Date()
func log(_ s: String) { print(String(format: "[%7.2f] ", Date().timeIntervalSince(start)) + s) }

struct Param { let id: String; let name: String; let step: Double; let decimals: Int }
let params = [
    Param(id: "Exposure2012", name: "Exposure", step: 0.05, decimals: 2),
    Param(id: "Contrast2012", name: "Contrast", step: 1, decimals: 0),
    Param(id: "Highlights2012", name: "Highlights", step: 1, decimals: 0),
    Param(id: "Shadows2012", name: "Shadows", step: 1, decimals: 0),
    Param(id: "Whites2012", name: "Whites", step: 1, decimals: 0),
    Param(id: "Blacks2012", name: "Blacks", step: 1, decimals: 0),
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
        line += String(format: "   (round trip %.0f ms)", ms)
        sentAt = nil
    }
    log(line)
}

func selectParam(_ i: Int) {
    current = i % params.count
    stepper.reset()
    pendingSteps = 0
    log("→ active setting: \(param.name)")
    link.send(.get(param.id))
}

// Wheel notches are grouped and sent at most every 16 ms.
Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { _ in
    guard pendingSteps != 0, link.isConnected else { return }
    let delta = pendingSteps * param.step
    pendingSteps = 0
    if sentAt == nil { sentAt = Date() }
    link.send(.add(param.id, delta))
}

link.onConnectionChange = { up in
    log(up ? "Lightroom: plugin connected." : "Lightroom: waiting for the plugin (Lightroom open, plugin enabled?)…")
    if up { link.send(.get(param.id)) }
}
link.onMessage = { msg in
    switch msg {
    case .value(let id, let v): show(v, for: id)
    case .module(let m):
        module = m
        log("Lightroom: module \(m)\(m == "develop" ? "" : " (switch to Develop to adjust)")")
        if m == "develop" { link.send(.get(param.id)) }
    case .pong, .presets, .presetNames, .curve, .tool, .range, .check, .previewDone: break
    case .error(let e): log("Lightroom: error \(e)"); sentAt = nil
    case .unknown(let l): log("Lightroom: unknown message \"\(l)\"")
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
        log("Speed Editor ready.")
        reauthTimer?.invalidate()
        reauthTimer = Timer.scheduledTimer(withTimeInterval: max(30, timeout * 0.8), repeats: false) { _ in authenticate() }
    } catch {
        log("Speed Editor: authentication failed: \(error)")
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
        case .roll: log("fine mode")
        default: break
        }
    case .keyUp(let code):
        if Key(rawValue: code) == .roll { log("normal mode") }
    case .battery(let charging, let level):
        log("battery \(level) %\(charging ? " (charging)" : "")")
    case .unknownReport: break
    }
}

transport.onConnect = { t in
    log("Speed Editor connected via \(t.transportName ?? "?").")
    authenticate()
}
transport.onDisconnect = { _ in
    reauthTimer?.invalidate()
    session.forgetHeldKeys()
    log("Speed Editor disconnected.")
}

signal(SIGINT, SIG_IGN)
let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigint.setEventHandler {
    try? session.setLEDs([])
    try? session.setJogLEDs([])
    if !latencies.isEmpty {
        let sorted = latencies.sorted()
        log(String(format: "Round trip: median %.0f ms, 90 %% under %.0f ms, over %d measurements.",
                   sorted[sorted.count / 2], sorted[Int(Double(sorted.count - 1) * 0.9)], sorted.count))
    }
    exit(0)
}
sigint.resume()

log("Wheel = adjust · ROLL held = fine · TRIM IN = next setting · CUT = reset · Ctrl-C = quit")
transport.start(on: .main)
link.start()
RunLoop.main.run()
