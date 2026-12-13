import Foundation

/// What links a session to a device: the real one (IOKit) or the fake (tests).
/// All byte arrays start with the report ID.
public protocol SpeedEditorTransport: AnyObject {
    func setFeatureReport(_ bytes: [UInt8]) throws
    func getFeatureReport(id: UInt8, length: Int) throws -> [UInt8]
    func setOutputReport(_ bytes: [UInt8]) throws
    /// Called for each input report received.
    var inputHandler: (([UInt8]) -> Void)? { get set }
}

public enum TransportError: Error, Equatable {
    case notConnected
    case io(String, code: Int32)
}

public enum SessionError: Error, Equatable {
    /// The device did not answer as expected at an authentication step.
    case authStep(String, got: [UInt8])
}

/// A device event, already deduplicated.
public enum SpeedEditorEvent: Equatable, Sendable {
    case keyDown(UInt16)
    case keyUp(UInt16)
    case jog(mode: UInt8, value: Int32)
    case battery(charging: Bool, level: Int)
    case unknownReport(id: UInt8, bytes: [UInt8])
}

/// An authenticated connection to a Speed Editor.
///
/// It turns "keys down" reports into presses and releases,
/// and drives the LEDs and the wheel mode.
public final class SpeedEditorSession {
    public let transport: SpeedEditorTransport
    public var onEvent: ((SpeedEditorEvent) -> Void)?
    /// Keys down, in order of pressing.
    public private(set) var held: [UInt16] = []

    public init(transport: SpeedEditorTransport) {
        self.transport = transport
        transport.inputHandler = { [weak self] in self?.handle(report: $0) }
    }

    /// Authenticates the device. Returns the delay, in seconds, before it must be redone.
    @discardableResult
    public func authenticate() throws -> TimeInterval {
        try transport.setFeatureReport(AuthReport.reset)
        let challengeReport = try expect("device challenge", step: 0)
        let challenge = le64(challengeReport, 2)

        try transport.setFeatureReport(AuthReport.hostChallenge)
        _ = try expect("device response", step: 2)

        try transport.setFeatureReport(AuthReport.hostResponse(SpeedEditorAuth.response(to: challenge)))
        let status = try expect("status", step: 4)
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

    /// Processes a raw input report (called by the transport).
    public func handle(report: [UInt8]) {
        guard let parsed = InputReport.parse(report) else { return }
        switch parsed {
        case .keys(let now):
            // `held` is up to date before the events: a handler
            // already sees the key just pressed among the held keys.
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

    /// Forgets the held keys (after a disconnect), without emitting an event.
    public func forgetHeldKeys() { held = [] }
}
