import Foundation
import SpeedEditorKit

/// Types d'appui sur une touche : simple, double, long.
///
/// - Une touche sans action « double » déclenche son appui simple dès le
///   relâchement (aucun délai).
/// - Avec une action « double », l'appui simple attend `doubleDelay` pour
///   savoir si un second appui suit.
/// - Avec une action « longue », tenir `longDelay` la déclenche pendant
///   l'appui ; le relâchement ne fait alors plus rien.
public struct PressDetector {
    public enum Gesture: Equatable, Sendable {
        case tap(Key), double(Key), long(Key)
    }

    public struct Needs: Equatable, Sendable {
        public var double: Bool
        public var long: Bool
        public init(double: Bool = false, long: Bool = false) { self.double = double; self.long = long }
    }

    public var doubleDelay: TimeInterval
    public var longDelay: TimeInterval

    private var downAt: [Key: TimeInterval] = [:]
    private var needs: [Key: Needs] = [:]
    private var spent: Set<Key> = []                 // appui long déjà déclenché, ou touche utilisée autrement
    private var waitingTap: [Key: TimeInterval] = [:] // relâché, en attente d'un éventuel second appui

    public init(doubleDelay: TimeInterval = 0.3, longDelay: TimeInterval = 0.45) {
        self.doubleDelay = doubleDelay
        self.longDelay = longDelay
    }

    public var isIdle: Bool { downAt.isEmpty && waitingTap.isEmpty }

    public mutating func down(_ key: Key, at t: TimeInterval, needs n: Needs) -> [Gesture] {
        var out: [Gesture] = []
        // Une autre touche en attente de double appui : son appui simple part tout de suite.
        for (k, _) in waitingTap where k != key {
            out.append(.tap(k))
            waitingTap[k] = nil
        }
        downAt[key] = t
        needs[key] = n
        spent.remove(key)
        return out
    }

    public mutating func up(_ key: Key, at t: TimeInterval) -> [Gesture] {
        guard let start = downAt.removeValue(forKey: key) else { return [] }
        let n = needs[key] ?? Needs()
        if spent.remove(key) != nil { return [] }
        if n.long && t - start >= longDelay { return [.long(key)] }
        guard n.double else { return [.tap(key)] }
        if let first = waitingTap.removeValue(forKey: key), t - first <= doubleDelay + longDelay {
            return [.double(key)]
        }
        waitingTap[key] = t
        return []
    }

    /// À appeler régulièrement (~16 ms) : appuis longs et appuis simples en attente.
    public mutating func tick(at t: TimeInterval) -> [Gesture] {
        var out: [Gesture] = []
        for (k, start) in downAt where !spent.contains(k) {
            if needs[k]?.long == true, t - start >= longDelay {
                spent.insert(k)
                waitingTap[k] = nil
                out.append(.long(k))
            }
        }
        for (k, released) in waitingTap where downAt[k] == nil && t - released > doubleDelay {
            waitingTap[k] = nil
            out.append(.tap(k))
        }
        return out
    }

    /// La touche a servi autrement (combinaison, molette) : son relâchement ne déclenche rien.
    public mutating func markUsed(_ key: Key) {
        if downAt[key] != nil { spent.insert(key) }
    }

    public mutating func reset() {
        downAt = [:]; needs = [:]; spent = []; waitingTap = [:]
    }
}
