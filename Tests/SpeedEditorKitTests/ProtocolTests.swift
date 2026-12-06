import Testing
@testable import SpeedEditorKit

@Test func parsesKeysReportDroppingEmptySlots() {
    let r: [UInt8] = [4, 0x09, 0, 0x33, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    #expect(InputReport.parse(r) == .keys([0x09, 0x33]))
}

@Test func parsesNegativeJogValue() {
    let r: [UInt8] = [3, 0, 0xFE, 0xFF, 0xFF, 0xFF, 0]
    #expect(InputReport.parse(r) == .jog(mode: 0, value: -2))
}

@Test func parsesBattery() {
    #expect(InputReport.parse([7, 1, 78]) == .battery(charging: true, level: 78))
}

@Test func unknownAndTruncatedReportsAreKeptRaw() {
    #expect(InputReport.parse([9, 1]) == .unknown(id: 9, bytes: [9, 1]))
    #expect(InputReport.parse([4, 1]) == .unknown(id: 4, bytes: [4, 1]))
    #expect(InputReport.parse([]) == nil)
}

@Test func buildsOutputReports() {
    #expect(OutputReport.leds([.cam1, .cut]) == [2, 0x02, 0x40, 0x00, 0x00])
    #expect(OutputReport.jogLEDs([.shuttle]) == [4, 2])
    #expect(OutputReport.jogMode(.relative) == [3, 0, 0, 0, 0, 0, 255])
    #expect(AuthReport.hostResponse(0x0102_0304_0506_0708) == [6, 3, 8, 7, 6, 5, 4, 3, 2, 1])
}

@Test func keyCodesAndLEDsAreUnique() {
    #expect(Set(Key.allCases.map(\.rawValue)).count == Key.allCases.count)
    #expect(Set(Key.allCases.map(\.label)).count == Key.allCases.count)
    let leds = Key.allCases.compactMap(\.led)
    #expect(leds.count == 18)
    #expect(Set(leds.map(\.rawValue)).count == 18)
}
