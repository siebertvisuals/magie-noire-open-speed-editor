import Testing
@testable import SpeedEditorKit

private func connected() throws -> (FakeSpeedEditor, SpeedEditorSession, Box) {
    let fake = FakeSpeedEditor()
    let session = SpeedEditorSession(transport: fake)
    let box = Box()
    session.onEvent = { box.events.append($0) }
    try session.authenticate()
    return (fake, session, box)
}

private final class Box { var events: [SpeedEditorEvent] = [] }

@Test func authenticatesAndReportsTimeout() throws {
    let fake = FakeSpeedEditor()
    fake.authTimeout = 600
    fake.nextChallenge = { 0xdead_beef_cafe_babe }
    let timeout = try SpeedEditorSession(transport: fake).authenticate()
    #expect(fake.isAuthenticated)
    #expect(timeout == 600)
}

@Test func authenticatesWhateverTheChallenge() throws {
    let fake = FakeSpeedEditor()
    let session = SpeedEditorSession(transport: fake)
    for _ in 0..<200 {
        try session.authenticate()
        #expect(fake.isAuthenticated)
    }
}

@Test func deviceStaysSilentBeforeAuthentication() {
    let fake = FakeSpeedEditor()
    let session = SpeedEditorSession(transport: fake)
    let box = Box()
    session.onEvent = { box.events.append($0) }
    fake.press(.cut)
    #expect(box.events.isEmpty)
}

@Test func reportsUnexpectedAuthStep() {
    final class Broken: SpeedEditorTransport {
        var inputHandler: (([UInt8]) -> Void)?
        func setFeatureReport(_ bytes: [UInt8]) throws {}
        func getFeatureReport(id: UInt8, length: Int) throws -> [UInt8] { [6, 9, 0, 0, 0, 0, 0, 0, 0, 0] }
        func setOutputReport(_ bytes: [UInt8]) throws {}
    }
    #expect(throws: SessionError.self) { try SpeedEditorSession(transport: Broken()).authenticate() }
}

@Test func turnsHeldKeySetsIntoDownAndUpEvents() throws {
    let (fake, session, box) = try connected()
    fake.press(.trimIn)
    fake.press(.cam1)
    fake.release(.trimIn)
    fake.release(.cam1)
    #expect(box.events == [
        .keyDown(Key.trimIn.rawValue),
        .keyDown(Key.cam1.rawValue),
        .keyUp(Key.trimIn.rawValue),
        .keyUp(Key.cam1.rawValue),
    ])
    #expect(session.held.isEmpty)
}

@Test func keepsPressOrderForHeldKeys() throws {
    let (fake, session, _) = try connected()
    fake.press(.roll)
    fake.press(.cut)
    fake.press(.cam5)
    fake.release(.cut)
    #expect(session.held == [Key.roll.rawValue, Key.cam5.rawValue])
}

@Test func heldKeysAreUpToDateInsideTheEvent() throws {
    let fake = FakeSpeedEditor()
    let session = SpeedEditorSession(transport: fake)
    try session.authenticate()
    var seen: [[UInt16]] = []
    session.onEvent = { _ in seen.append(session.held) }
    fake.press(.roll)
    fake.press(.cut)
    fake.release(.roll)
    #expect(seen == [[Key.roll.rawValue], [Key.roll.rawValue, Key.cut.rawValue], [Key.cut.rawValue]])
}

@Test func forwardsJogAndBattery() throws {
    let (fake, session, box) = try connected()
    fake.turn(-3)
    fake.battery(charging: false, level: 42)
    withExtendedLifetime(session) {}
    #expect(box.events == [.jog(mode: 0, value: -3), .battery(charging: false, level: 42)])
}

@Test func drivesLEDs() throws {
    let (fake, session, _) = try connected()
    try session.setLEDs([.cam1, .cam2])
    try session.setJogLEDs(.scroll)
    #expect(fake.leds == [.cam1, .cam2])
    #expect(fake.jogLEDs == .scroll)
}
