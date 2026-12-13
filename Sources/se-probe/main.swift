// se-probe: Speed Editor probe (milestone M0).
//
// Connects, authenticates, then logs every key, the wheel and the
// battery. Lights the LED of held keys that have one; SHTL, JOG and SCRL
// light their mode LED. Ctrl-C turns the LEDs off and quits.
//
//   swift run se-probe              runs until Ctrl-C
//   swift run se-probe --seconds 20 stops by itself after 20 s

import Foundation
import SpeedEditorKit

setvbuf(stdout, nil, _IOLBF, 0)

let args = CommandLine.arguments
/// --jog-mode 0|1|2|3: initial wheel mode (0 relative, 1 absolute, 2 relative bis, 3 absolute dead zone).
var startMode: JogMode = .relative
if let i = args.firstIndex(of: "--jog-mode"), i + 1 < args.count, let n = UInt8(args[i + 1]), let m = JogMode(rawValue: n) { startMode = m }
var runFor: TimeInterval? = nil
if let i = args.firstIndex(of: "--seconds"), i + 1 < args.count, let s = TimeInterval(args[i + 1]) { runFor = s }

let start = Date()
func log(_ s: String) {
    print(String(format: "[%7.2f] ", Date().timeIntervalSince(start)) + s)
}

func name(_ code: UInt16) -> String {
    if let k = Key(rawValue: code) { return "\(k.label) (0x\(String(format: "%02X", code)))" }
    return "UNKNOWN (0x\(String(format: "%02X", code)))"
}

let transport = IOKitSpeedEditorTransport()
let session = SpeedEditorSession(transport: transport)
var reauthTimer: Timer?
var jogTotal: Int64 = 0
var seenCodes = Set<UInt16>()

func authenticate() {
    do {
        let timeout = try session.authenticate()
        log("Authenticated. New authentication requested in \(Int(timeout)) s.")
        try session.setJogMode(startMode)
        try session.setJogLEDs(.shuttle)
        try session.setLEDs([])
        reauthTimer?.invalidate()
        let every = max(30, timeout * 0.8)
        reauthTimer = Timer.scheduledTimer(withTimeInterval: every, repeats: false) { _ in
            log("Renewing authentication…")
            authenticate()
        }
    } catch {
        log("Authentication failed: \(error)")
    }
}

func refreshLEDs() {
    let lit = session.held.compactMap { Key(rawValue: $0)?.led }.reduce(into: LEDs()) { $0.formUnion($1) }
    try? session.setLEDs(lit)
}

session.onEvent = { event in
    switch event {
    case .keyDown(let code):
        seenCodes.insert(code)
        let k = Key(rawValue: code)
        let extra = k?.led != nil ? "  · LED" : ""
        log("↓ \(name(code))\(extra)   held: \(session.held.map { Key(rawValue: $0)?.label ?? "?" }.joined(separator: " + "))")
        if let j = k?.jogLED { try? session.setJogLEDs(j) }
        refreshLEDs()
    case .keyUp(let code):
        log("↑ \(name(code))")
        refreshLEDs()
    case .jog(let mode, let value):
        jogTotal += Int64(value)
        log("wheel  mode \(mode)  value \(value)  total \(jogTotal)")
    case .battery(let charging, let level):
        log("battery \(level) %\(charging ? " (charging)" : "")")
    case .unknownReport(let id, let bytes):
        log("unknown report \(id): \(bytes.map { String(format: "%02x", $0) }.joined(separator: " "))")
    }
}

transport.onConnect = { t in
    log("Connected: \(t.productName ?? "?") via \(t.transportName ?? "?")")
    authenticate()
    log("Press keys, turn the wheel. Ctrl-C to quit.")
}
transport.onDisconnect = { _ in
    reauthTimer?.invalidate()
    session.forgetHeldKeys()
    log("Disconnected. Waiting for the device…")
}

func finish() -> Never {
    try? session.setLEDs([])
    try? session.setJogLEDs([])
    let known = Set(Key.allCases.map(\.rawValue))
    log("Keys seen: \(seenCodes.count) of \(known.count) known.")
    let missing = Key.allCases.filter { !seenCodes.contains($0.rawValue) }.map(\.label)
    if !missing.isEmpty { log("Never pressed: \(missing.joined(separator: ", "))") }
    let unknown = seenCodes.subtracting(known)
    if !unknown.isEmpty { log("Unknown codes: \(unknown.sorted().map { String(format: "0x%02X", $0) }.joined(separator: ", "))") }
    exit(0)
}

// MARK: - Guided wheel test (--wheel-test)

struct WheelStats {
    var reports = 0, sum: Int64 = 0, minV = Int32.max, maxV = Int32.min
    var values: [Int32: Int] = [:]
    mutating func add(_ v: Int32) {
        reports += 1; sum += Int64(v); minV = min(minV, v); maxV = max(maxV, v); values[v, default: 0] += 1
    }
    var summary: String {
        guard reports > 0 else { return "no report" }
        let common = values.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key)×\($0.value)" }.joined(separator: " ")
        return "\(reports) reports, sum \(sum), min \(minV), max \(maxV), frequent values: \(common)"
    }
}

let wheelPhases: [(String, TimeInterval)] = [
    ("Do NOT touch the wheel or the device.", 10),
    ("Turn SLOWLY exactly one full turn to the RIGHT, then let go.", 15),
    ("Turn SLOWLY exactly one full turn to the LEFT, then let go.", 15),
    ("Rest your hand aside and press a few keys, without touching the wheel.", 10),
    ("Spin the wheel hard to the right and let it stop by itself.", 10),
]
var wheelPhase = -1
var wheelStats = WheelStats()
var skipNextJog = false

func nextWheelPhase() {
    if wheelPhase >= 0 { log("  → \(wheelStats.summary)") }
    wheelPhase += 1
    wheelStats = WheelStats()
    guard wheelPhase < wheelPhases.count else { log("Wheel test finished."); finish() }
    let (text, secs) = wheelPhases[wheelPhase]
    log("STEP \(wheelPhase + 1)/\(wheelPhases.count) (\(Int(secs)) s): \(text)")
    Timer.scheduledTimer(withTimeInterval: secs, repeats: false) { _ in nextWheelPhase() }
}

if args.contains("--wheel-test") {
    let original = session.onEvent
    session.onEvent = { event in
        if case .jog(_, let v) = event {
            if skipNextJog { skipNextJog = false; log("(first report after the mode change ignored: \(v))"); return }
            if wheelPhase >= 0 { wheelStats.add(v) }
            return
        }
        original?(event)
    }
    let connect = transport.onConnect
    transport.onConnect = { t in
        skipNextJog = true
        connect?(t)
        log("Wheel test: follow the steps. Starting in 3 s.")
        Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in nextWheelPhase() }
    }
}

signal(SIGINT, SIG_IGN)
let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigint.setEventHandler { finish() }
sigint.resume()

let r = transport.start(on: .main)
if r != kIOReturnSuccess { log("IOHIDManagerOpen: 0x\(String(UInt32(bitPattern: r), radix: 16))") }
log("Looking for the Speed Editor (USB 1EDB:DA0E)…")
if let runFor {
    Timer.scheduledTimer(withTimeInterval: runFor, repeats: false) { _ in finish() }
}
RunLoop.main.run()
