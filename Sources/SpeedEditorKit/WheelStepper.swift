/// Transforme les valeurs brutes de la molette (mode relatif) en pas entiers.
///
/// Mesures sur l'appareil (README) : un tour ≈ 1,47 million d'unités, par
/// incréments de 360 ; en tournant lentement, des pas isolés partent dans
/// l'autre sens. Le stepper ignore un changement de sens tant qu'il n'a pas
/// cumulé `reverseThreshold` unités dans le nouveau sens.
public struct WheelStepper: Sendable {
    /// Un tour mesuré, en unités brutes.
    public static let unitsPerTurn: Int64 = 1_470_000

    public var unitsPerStep: Int64
    public var reverseThreshold: Int64

    private var remainder: Int64 = 0
    private var direction: Int64 = 0
    private var pendingReverse: Int64 = 0

    /// `stepsPerTurn` : combien de pas donne un tour complet.
    public init(stepsPerTurn: Int = 64, reverseThreshold: Int64 = 3 * 360) {
        unitsPerStep = max(1, Self.unitsPerTurn / Int64(max(1, stepsPerTurn)))
        self.reverseThreshold = reverseThreshold
    }

    /// Ajoute un rapport ; renvoie le nombre de pas entiers à appliquer (signé).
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
        let steps = remainder / unitsPerStep // tronque vers zéro
        remainder -= steps * unitsPerStep
        return Int(steps)
    }

    /// Oublie l'état (après un changement de mode ou de réglage).
    public mutating func reset() {
        remainder = 0
        direction = 0
        pendingReverse = 0
    }
}
