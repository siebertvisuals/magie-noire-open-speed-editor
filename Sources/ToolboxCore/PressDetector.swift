import Foundation
import SpeedEditorKit

/// Press types on a key: single, double, long.
///
/// - A key without a "double" action fires its single press on
///   release (no delay).
/// - With a "double" action, the single press waits `doubleDelay` to
///   see whether a second press follows.
/// - With a "long" action, holding for `longDelay` fires it while
///   pressed; the release then does nothing.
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
    private var spent: Set<Key> = []                 // long press already fired, or key used otherwise
    private var waitingTap: [Key: TimeInterval] = [:] // released, waiting for a possible second press

    public init(doubleDelay: TimeInterval = 0.3, longDelay: TimeInterval = 0.45) {
        self.doubleDelay = doubleDelay
        self.longDelay = longDelay
    }

    public var isIdle: Bool { downAt.isEmpty && waitingTap.isEmpty }

    public mutating func down(_ key: Key, at t: TimeInterval, needs n: Needs) -> [Gesture] {
        var out: [Gesture] = []
        // Another key waiting for a double press: its single press fires right away.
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

    /// Call regularly (~16 ms): long presses and pending single presses.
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

    /// The key was used otherwise (combination, wheel): its release triggers nothing.
    public mutating func markUsed(_ key: Key) {
        if downAt[key] != nil { spent.insert(key) }
    }

    public mutating func reset() {
        downAt = [:]; needs = [:]; spent = []; waitingTap = [:]
    }
}
