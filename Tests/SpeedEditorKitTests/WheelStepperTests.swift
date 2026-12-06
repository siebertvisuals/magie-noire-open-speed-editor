import Testing
@testable import SpeedEditorKit

@Test func oneMeasuredTurnGivesTheRequestedSteps() {
    var s = WheelStepper(stepsPerTurn: 64)
    // Un tour lent mesuré : +1 474 806 en rapports d'environ 4 680.
    var total = 0
    var left: Int64 = 1_474_806
    while left > 0 {
        let v = Int32(min(left, 4_680))
        total += s.feed(v)
        left -= Int64(v)
    }
    #expect(total == 64)
}

@Test func isolatedBackwardTicksAreIgnoredWhileTurningSlowly() {
    var s = WheelStepper(stepsPerTurn: 64)
    var steps: [Int] = []
    for i in 0..<600 {
        steps.append(s.feed(i % 7 == 3 ? -360 : 7_200))
    }
    #expect(steps.allSatisfy { $0 >= 0 })
    #expect(steps.reduce(0, +) > 0)
}

@Test func aRealReversalIsFollowedAfterTheThreshold() {
    var s = WheelStepper(stepsPerTurn: 64)
    _ = s.feed(30_000)
    #expect(s.feed(-360) == 0)
    var back = 0
    for _ in 0..<20 { back += s.feed(-4_680) }
    #expect(back < 0)
}

@Test func fastSpinsGiveManyStepsAtOnce() {
    var s = WheelStepper(stepsPerTurn: 64)
    #expect(s.feed(167_800) == 7)
}

@Test func resetForgetsTheRemainder() {
    var s = WheelStepper(stepsPerTurn: 64)
    _ = s.feed(20_000)
    s.reset()
    #expect(s.feed(5_000) == 0)
}
