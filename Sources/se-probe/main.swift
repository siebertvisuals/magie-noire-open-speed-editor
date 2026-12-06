// se-probe : sonde du Speed Editor (jalon M0).
//
// Se connecte, s'authentifie, puis journalise chaque touche, la molette et la
// batterie. Allume la LED des touches tenues qui en ont une ; SHTL, JOG et SCRL
// allument leur LED de mode. Ctrl-C éteint les LED et quitte.
//
//   swift run se-probe              tourne jusqu'à Ctrl-C
//   swift run se-probe --seconds 20 s'arrête seul après 20 s

import Foundation
import SpeedEditorKit

setvbuf(stdout, nil, _IOLBF, 0)

let args = CommandLine.arguments
/// --jog-mode 0|1|2|3 : mode de la molette au départ (0 relatif, 1 absolu, 2 relatif bis, 3 absolu zone morte).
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
    return "INCONNUE (0x\(String(format: "%02X", code)))"
}

let transport = IOKitSpeedEditorTransport()
let session = SpeedEditorSession(transport: transport)
var reauthTimer: Timer?
var jogTotal: Int64 = 0
var seenCodes = Set<UInt16>()

func authenticate() {
    do {
        let timeout = try session.authenticate()
        log("Authentifié. Nouvelle authentification demandée dans \(Int(timeout)) s.")
        try session.setJogMode(startMode)
        try session.setJogLEDs(.shuttle)
        try session.setLEDs([])
        reauthTimer?.invalidate()
        let every = max(30, timeout * 0.8)
        reauthTimer = Timer.scheduledTimer(withTimeInterval: every, repeats: false) { _ in
            log("Renouvellement de l'authentification…")
            authenticate()
        }
    } catch {
        log("Échec de l'authentification : \(error)")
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
        log("↓ \(name(code))\(extra)   tenues : \(session.held.map { Key(rawValue: $0)?.label ?? "?" }.joined(separator: " + "))")
        if let j = k?.jogLED { try? session.setJogLEDs(j) }
        refreshLEDs()
    case .keyUp(let code):
        log("↑ \(name(code))")
        refreshLEDs()
    case .jog(let mode, let value):
        jogTotal += Int64(value)
        log("molette  mode \(mode)  valeur \(value)  cumul \(jogTotal)")
    case .battery(let charging, let level):
        log("batterie \(level) %\(charging ? " (en charge)" : "")")
    case .unknownReport(let id, let bytes):
        log("rapport inconnu \(id) : \(bytes.map { String(format: "%02x", $0) }.joined(separator: " "))")
    }
}

transport.onConnect = { t in
    log("Connecté : \(t.productName ?? "?") via \(t.transportName ?? "?")")
    authenticate()
    log("Appuyez sur les touches, tournez la molette. Ctrl-C pour quitter.")
}
transport.onDisconnect = { _ in
    reauthTimer?.invalidate()
    session.forgetHeldKeys()
    log("Déconnecté. En attente de l'appareil…")
}

func finish() -> Never {
    try? session.setLEDs([])
    try? session.setJogLEDs([])
    let known = Set(Key.allCases.map(\.rawValue))
    log("Touches vues : \(seenCodes.count) sur \(known.count) connues.")
    let missing = Key.allCases.filter { !seenCodes.contains($0.rawValue) }.map(\.label)
    if !missing.isEmpty { log("Jamais pressées : \(missing.joined(separator: ", "))") }
    let unknown = seenCodes.subtracting(known)
    if !unknown.isEmpty { log("Codes inconnus : \(unknown.sorted().map { String(format: "0x%02X", $0) }.joined(separator: ", "))") }
    exit(0)
}

// MARK: - Test guidé de la molette (--wheel-test)

struct WheelStats {
    var reports = 0, sum: Int64 = 0, minV = Int32.max, maxV = Int32.min
    var values: [Int32: Int] = [:]
    mutating func add(_ v: Int32) {
        reports += 1; sum += Int64(v); minV = min(minV, v); maxV = max(maxV, v); values[v, default: 0] += 1
    }
    var summary: String {
        guard reports > 0 else { return "aucun rapport" }
        let common = values.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key)×\($0.value)" }.joined(separator: " ")
        return "\(reports) rapports, somme \(sum), min \(minV), max \(maxV), valeurs fréquentes : \(common)"
    }
}

let wheelPhases: [(String, TimeInterval)] = [
    ("Ne touchez PAS la molette, ni l'appareil.", 10),
    ("Tournez LENTEMENT exactement un tour complet vers la DROITE, puis lâchez.", 15),
    ("Tournez LENTEMENT exactement un tour complet vers la GAUCHE, puis lâchez.", 15),
    ("Posez la main à côté et appuyez sur quelques touches, sans toucher la molette.", 10),
    ("Lancez la molette fort vers la droite et laissez-la s'arrêter seule.", 10),
]
var wheelPhase = -1
var wheelStats = WheelStats()
var skipNextJog = false

func nextWheelPhase() {
    if wheelPhase >= 0 { log("  → \(wheelStats.summary)") }
    wheelPhase += 1
    wheelStats = WheelStats()
    guard wheelPhase < wheelPhases.count else { log("Test de la molette terminé."); finish() }
    let (text, secs) = wheelPhases[wheelPhase]
    log("ÉTAPE \(wheelPhase + 1)/\(wheelPhases.count) (\(Int(secs)) s) : \(text)")
    Timer.scheduledTimer(withTimeInterval: secs, repeats: false) { _ in nextWheelPhase() }
}

if args.contains("--wheel-test") {
    let original = session.onEvent
    session.onEvent = { event in
        if case .jog(_, let v) = event {
            if skipNextJog { skipNextJog = false; log("(premier rapport après changement de mode ignoré : \(v))"); return }
            if wheelPhase >= 0 { wheelStats.add(v) }
            return
        }
        original?(event)
    }
    let connect = transport.onConnect
    transport.onConnect = { t in
        skipNextJog = true
        connect?(t)
        log("Test de la molette : suivez les étapes. Départ dans 3 s.")
        Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in nextWheelPhase() }
    }
}

signal(SIGINT, SIG_IGN)
let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigint.setEventHandler { finish() }
sigint.resume()

let r = transport.start(on: .main)
if r != kIOReturnSuccess { log("IOHIDManagerOpen : 0x\(String(UInt32(bitPattern: r), radix: 16))") }
log("Recherche du Speed Editor (USB 1EDB:DA0E)…")
if let runFor {
    Timer.scheduledTimer(withTimeInterval: runFor, repeats: false) { _ in finish() }
}
RunLoop.main.run()
