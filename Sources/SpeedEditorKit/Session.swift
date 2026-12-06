import Foundation

/// Ce qui relie une session à un appareil : le vrai (IOKit) ou le faux (tests).
/// Tous les tableaux d'octets commencent par l'ID du rapport.
public protocol SpeedEditorTransport: AnyObject {
    func setFeatureReport(_ bytes: [UInt8]) throws
    func getFeatureReport(id: UInt8, length: Int) throws -> [UInt8]
    func setOutputReport(_ bytes: [UInt8]) throws
    /// Appelé pour chaque rapport d'entrée reçu.
    var inputHandler: (([UInt8]) -> Void)? { get set }
}

public enum TransportError: Error, Equatable {
    case notConnected
    case io(String, code: Int32)
}

public enum SessionError: Error, Equatable {
    /// L'appareil n'a pas répondu comme prévu à une étape de l'authentification.
    case authStep(String, got: [UInt8])
}

/// Un événement de l'appareil, déjà dédoublonné.
public enum SpeedEditorEvent: Equatable, Sendable {
    case keyDown(UInt16)
    case keyUp(UInt16)
    case jog(mode: UInt8, value: Int32)
    case battery(charging: Bool, level: Int)
    case unknownReport(id: UInt8, bytes: [UInt8])
}

/// Une connexion authentifiée à un Speed Editor.
///
/// Elle transforme les rapports « touches enfoncées » en appuis et relâchements,
/// et pilote les LED et le mode de la molette.
public final class SpeedEditorSession {
    public let transport: SpeedEditorTransport
    public var onEvent: ((SpeedEditorEvent) -> Void)?
    /// Touches enfoncées, dans l'ordre d'appui.
    public private(set) var held: [UInt16] = []

    public init(transport: SpeedEditorTransport) {
        self.transport = transport
        transport.inputHandler = { [weak self] in self?.handle(report: $0) }
    }

    /// Authentifie l'appareil. Renvoie le délai, en secondes, avant de devoir recommencer.
    @discardableResult
    public func authenticate() throws -> TimeInterval {
        try transport.setFeatureReport(AuthReport.reset)
        let challengeReport = try expect("défi de l'appareil", step: 0)
        let challenge = le64(challengeReport, 2)

        try transport.setFeatureReport(AuthReport.hostChallenge)
        _ = try expect("réponse de l'appareil", step: 2)

        try transport.setFeatureReport(AuthReport.hostResponse(SpeedEditorAuth.response(to: challenge)))
        let status = try expect("statut", step: 4)
        return TimeInterval(UInt16(status[2]) | UInt16(status[3]) << 8)
    }

    private func expect(_ name: String, step: UInt8) throws -> [UInt8] {
        let r = try transport.getFeatureReport(id: AuthReport.id, length: AuthReport.length)
        guard r.count >= AuthReport.length, r[0] == AuthReport.id, r[1] == step else {
            throw SessionError.authStep(name, got: r)
        }
        return r
    }

    public func setLEDs(_ leds: LEDs) throws { try transport.setOutputReport(OutputReport.leds(leds)) }
    public func setJogLEDs(_ leds: JogLEDs) throws { try transport.setOutputReport(OutputReport.jogLEDs(leds)) }
    public func setJogMode(_ mode: JogMode) throws { try transport.setOutputReport(OutputReport.jogMode(mode)) }

    /// Traite un rapport d'entrée brut (appelé par le transport).
    public func handle(report: [UInt8]) {
        guard let parsed = InputReport.parse(report) else { return }
        switch parsed {
        case .keys(let now):
            // `held` est à jour avant les événements : un gestionnaire voit
            // déjà la touche qu'on vient d'appuyer parmi les touches tenues.
            let released = held.filter { !now.contains($0) }
            let pressed = now.filter { !held.contains($0) }
            held = held.filter { now.contains($0) } + pressed
            for code in released { onEvent?(.keyUp(code)) }
            for code in pressed { onEvent?(.keyDown(code)) }
        case .jog(let mode, let value):
            onEvent?(.jog(mode: mode, value: value))
        case .battery(let charging, let level):
            onEvent?(.battery(charging: charging, level: level))
        case .unknown(let id, let bytes):
            onEvent?(.unknownReport(id: id, bytes: bytes))
        }
    }

    /// Oublie les touches tenues (après une déconnexion), sans émettre d'événement.
    public func forgetHeldKeys() { held = [] }
}
