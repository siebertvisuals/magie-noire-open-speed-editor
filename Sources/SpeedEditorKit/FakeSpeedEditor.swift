/// Un faux Speed Editor en mémoire, pour tester sans appareil.
///
/// Il joue l'authentification comme l'appareil : tant qu'elle n'a pas réussi,
/// il n'envoie aucun rapport d'entrée.
public final class FakeSpeedEditor: SpeedEditorTransport {
    public var inputHandler: (([UInt8]) -> Void)?

    /// Le défi que l'appareil tire à chaque réinitialisation.
    public var nextChallenge: () -> UInt64 = { UInt64.random(in: .min ... .max) }
    /// Le délai d'authentification annoncé, en secondes.
    public var authTimeout: UInt16 = 600

    public private(set) var isAuthenticated = false
    /// Tous les rapports de sortie reçus (LED, mode molette).
    public private(set) var outputs: [[UInt8]] = []
    public private(set) var leds = LEDs()
    public private(set) var jogLEDs = JogLEDs()

    private enum Step { case idle, challengeReady, deviceResponseReady, statusReady }
    private var step = Step.idle
    private var challenge: UInt64 = 0
    private var held: [UInt16] = []

    public init() {}

    public func setFeatureReport(_ b: [UInt8]) throws {
        guard b.count == AuthReport.length, b[0] == AuthReport.id else { return }
        switch b[1] {
        case 0:
            isAuthenticated = false
            challenge = nextChallenge()
            step = .challengeReady
        case 1 where step == .challengeReady:
            step = .deviceResponseReady
        case 3 where step == .deviceResponseReady:
            isAuthenticated = le64(b, 2) == SpeedEditorAuth.response(to: challenge)
            step = .statusReady
        default:
            step = .idle
        }
    }

    public func getFeatureReport(id: UInt8, length: Int) throws -> [UInt8] {
        let zeros = [UInt8](repeating: 0, count: 8)
        switch step {
        case .challengeReady: return [6, 0] + le64Bytes(challenge)
        case .deviceResponseReady: return [6, 2] + zeros
        case .statusReady:
            let t = isAuthenticated ? authTimeout : 0
            return [6, 4, UInt8(t & 0xFF), UInt8(t >> 8)] + [UInt8](repeating: 0, count: 6)
        case .idle: return [6, 0xFF] + zeros
        }
    }

    public func setOutputReport(_ b: [UInt8]) throws {
        outputs.append(b)
        switch b.first {
        case 2 where b.count >= 5: leds = LEDs(rawValue: le32(b, 1))
        case 4 where b.count >= 2: jogLEDs = JogLEDs(rawValue: b[1])
        default: break
        }
    }

    // MARK: - Ce que fait l'utilisateur

    public func press(_ key: Key) { press(code: key.rawValue) }
    public func release(_ key: Key) { release(code: key.rawValue) }

    public func press(code: UInt16) {
        guard !held.contains(code), held.count < 6 else { return }
        held.append(code)
        sendKeys()
    }

    public func release(code: UInt16) {
        held.removeAll { $0 == code }
        sendKeys()
    }

    public func turn(_ value: Int32, mode: JogMode = .relative) {
        send([3, mode.rawValue] + le32Bytes(UInt32(bitPattern: value)) + [0])
    }

    public func battery(charging: Bool, level: Int) {
        send([7, charging ? 1 : 0, UInt8(clamping: level)])
    }

    private func sendKeys() {
        let codes = held + [UInt16](repeating: 0, count: 6 - held.count)
        send([4] + codes.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
    }

    private func send(_ report: [UInt8]) {
        guard isAuthenticated else { return }
        inputHandler?(report)
    }
}
