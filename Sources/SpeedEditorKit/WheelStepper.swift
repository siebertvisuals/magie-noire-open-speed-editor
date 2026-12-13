/// Turns the wheel's raw values (relative mode) into whole steps.
///
/// Device measurements (README): one turn ≈ 1.47 million units, in
/// increments of 360; when turning slowly, isolated steps go in
/// the other direction. The stepper ignores a change of direction until it has
/// accumulated `reverseThreshold` units in the new direction.
public struct WheelStepper: Sendable {
    /// One measured turn, in raw units.
    public static let unitsPerTurn: Int64 = 1_470_000

    public var unitsPerStep: Int64
    public var reverseThreshold: Int64

    private var remainder: Int64 = 0
    private var direction: Int64 = 0
    private var pendingReverse: Int64 = 0

    /// `stepsPerTurn`: how many steps a full turn gives.
    public init(stepsPerTurn: Int = 64, reverseThreshold: Int64 = 3 * 360) {
        unitsPerStep = max(1, Self.unitsPerTurn / Int64(max(1, stepsPerTurn)))
        self.reverseThreshold = reverseThreshold
    }

    /// Adds a report; returns the number of whole steps to apply (signed).
    public mutating func feed(_ raw: Int32) -> Int {
        var value = Int64(raw)
        guard value != 0 else { return 0 }
        let sign: Int64 = value > 0 ? 1 : -1

        if direction != 0, sign != direction {
            pendingReverse += value
            guard abs(pendingReverse) >= reverseThreshold else { return 0 }
            value = pendingReverse
            remainder = 0
        }
        pendingReverse = 0
        direction = sign

        remainder += value
        let steps = remainder / unitsPerStep // truncates toward zero
        remainder -= steps * unitsPerStep
        return Int(steps)
    }

    /// Forgets the state (after a mode or setting change).
    public mutating func reset() {
        remainder = 0
        direction = 0
        pendingReverse = 0
    }
}
