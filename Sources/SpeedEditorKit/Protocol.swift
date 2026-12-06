// Le protocole HID du Speed Editor : identifiants, touches, LED, rapports.
// Faits d'interopérabilité (voir NOTICE.md) ; code écrit de zéro.

public enum SpeedEditorIDs {
    public static let vendorID = 0x1EDB
    public static let productID = 0xDA0E
}

/// Une touche, par le code que l'appareil envoie.
public enum Key: UInt16, CaseIterable, Sendable {
    case smartInsert = 0x01, append = 0x02, rippleOverwrite = 0x03, closeUp = 0x04
    case placeOnTop = 0x05, sourceOverwrite = 0x06
    case markIn = 0x07, markOut = 0x08, trimIn = 0x09, trimOut = 0x0A, roll = 0x0B
    case slipSource = 0x0C, slipDestination = 0x0D, transitionDuration = 0x0E
    case cut = 0x0F, dissolve = 0x10, smoothCut = 0x11
    case source = 0x1A, timeline = 0x1B
    case shuttle = 0x1C, jog = 0x1D, scroll = 0x1E
    case syncBin = 0x1F, transition = 0x22, videoOnly = 0x25, audioOnly = 0x26
    case rippleDelete = 0x2B, audioLevel = 0x2C, fullView = 0x2D, snap = 0x2E, split = 0x2F
    case liveOverwrite = 0x30, escape = 0x31
    case cam1 = 0x33, cam2 = 0x34, cam3 = 0x35, cam4 = 0x36, cam5 = 0x37
    case cam6 = 0x38, cam7 = 0x39, cam8 = 0x3A, cam9 = 0x3B
    case stopPlay = 0x3C

    /// Le texte imprimé sur la touche.
    public var label: String {
        switch self {
        case .smartInsert: "SMART INSRT"
        case .append: "APPND"
        case .rippleOverwrite: "RIPL O/WR"
        case .closeUp: "CLOSE UP"
        case .placeOnTop: "PLACE ON TOP"
        case .sourceOverwrite: "SRC O/WR"
        case .markIn: "IN"
        case .markOut: "OUT"
        case .trimIn: "TRIM IN"
        case .trimOut: "TRIM OUT"
        case .roll: "ROLL"
        case .slipSource: "SLIP SRC"
        case .slipDestination: "SLIP DEST"
        case .transitionDuration: "TRANS DUR"
        case .cut: "CUT"
        case .dissolve: "DIS"
        case .smoothCut: "SMTH CUT"
        case .source: "SOURCE"
        case .timeline: "TIMELINE"
        case .shuttle: "SHTL"
        case .jog: "JOG"
        case .scroll: "SCRL"
        case .syncBin: "SYNC BIN"
        case .transition: "TRANS"
        case .videoOnly: "VIDEO ONLY"
        case .audioOnly: "AUDIO ONLY"
        case .rippleDelete: "RIPL DEL"
        case .audioLevel: "AUDIO LEVEL"
        case .fullView: "FULL VIEW"
        case .snap: "SNAP"
        case .split: "SPLIT"
        case .liveOverwrite: "LIVE O/WR"
        case .escape: "ESC"
        case .cam1: "CAM 1"
        case .cam2: "CAM 2"
        case .cam3: "CAM 3"
        case .cam4: "CAM 4"
        case .cam5: "CAM 5"
        case .cam6: "CAM 6"
        case .cam7: "CAM 7"
        case .cam8: "CAM 8"
        case .cam9: "CAM 9"
        case .stopPlay: "STOP/PLAY"
        }
    }

    /// La LED de la touche, si elle en a une.
    public var led: LEDs? {
        switch self {
        case .closeUp: .closeUp
        case .cut: .cut
        case .dissolve: .dissolve
        case .smoothCut: .smoothCut
        case .transition: .transition
        case .snap: .snap
        case .cam7: .cam7
        case .cam8: .cam8
        case .cam9: .cam9
        case .liveOverwrite: .liveOverwrite
        case .cam4: .cam4
        case .cam5: .cam5
        case .cam6: .cam6
        case .videoOnly: .videoOnly
        case .cam1: .cam1
        case .cam2: .cam2
        case .cam3: .cam3
        case .audioOnly: .audioOnly
        default: nil
        }
    }

    /// La LED de mode molette de la touche (SHTL, JOG, SCRL).
    public var jogLED: JogLEDs? {
        switch self {
        case .shuttle: .shuttle
        case .jog: .jog
        case .scroll: .scroll
        default: nil
        }
    }
}

/// Les LED des touches (rapport de sortie 2).
public struct LEDs: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let closeUp = LEDs(rawValue: 1 << 0)
    public static let cut = LEDs(rawValue: 1 << 1)
    public static let dissolve = LEDs(rawValue: 1 << 2)
    public static let smoothCut = LEDs(rawValue: 1 << 3)
    public static let transition = LEDs(rawValue: 1 << 4)
    public static let snap = LEDs(rawValue: 1 << 5)
    public static let cam7 = LEDs(rawValue: 1 << 6)
    public static let cam8 = LEDs(rawValue: 1 << 7)
    public static let cam9 = LEDs(rawValue: 1 << 8)
    public static let liveOverwrite = LEDs(rawValue: 1 << 9)
    public static let cam4 = LEDs(rawValue: 1 << 10)
    public static let cam5 = LEDs(rawValue: 1 << 11)
    public static let cam6 = LEDs(rawValue: 1 << 12)
    public static let videoOnly = LEDs(rawValue: 1 << 13)
    public static let cam1 = LEDs(rawValue: 1 << 14)
    public static let cam2 = LEDs(rawValue: 1 << 15)
    public static let cam3 = LEDs(rawValue: 1 << 16)
    public static let audioOnly = LEDs(rawValue: 1 << 17)
}

/// Les LED des touches de mode molette (rapport de sortie 4).
public struct JogLEDs: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let jog = JogLEDs(rawValue: 1 << 0)
    public static let shuttle = JogLEDs(rawValue: 1 << 1)
    public static let scroll = JogLEDs(rawValue: 1 << 2)
}

/// Ce que la molette envoie (rapport de sortie 3 pour le choisir).
public enum JogMode: UInt8, Sendable {
    /// Écart depuis le rapport précédent.
    case relative = 0
    /// Position depuis le réglage du mode, environ -4096...4096 par demi-tour.
    case absolute = 1
    case relativeAlt = 2
    /// Comme `absolute`, avec une petite zone morte autour de zéro.
    case absoluteDeadZero = 3
}

/// Un rapport d'entrée décodé.
public enum InputReport: Equatable, Sendable {
    /// Les codes des touches enfoncées (au plus 6), dans l'ordre de l'appareil.
    case keys([UInt16])
    case jog(mode: UInt8, value: Int32)
    case battery(charging: Bool, level: Int)
    case unknown(id: UInt8, bytes: [UInt8])

    public static func parse(_ b: [UInt8]) -> InputReport? {
        guard let id = b.first else { return nil }
        switch id {
        case 3 where b.count >= 6:
            return .jog(mode: b[1], value: Int32(bitPattern: le32(b, 2)))
        case 4 where b.count >= 13:
            let codes = (0..<6).map { UInt16(b[1 + $0 * 2]) | UInt16(b[2 + $0 * 2]) << 8 }
            return .keys(codes.filter { $0 != 0 })
        case 7 where b.count >= 3:
            return .battery(charging: b[1] != 0, level: Int(b[2]))
        default:
            return .unknown(id: id, bytes: b)
        }
    }
}

/// Les rapports que l'app envoie.
public enum OutputReport {
    public static func leds(_ leds: LEDs) -> [UInt8] { [2] + le32Bytes(leds.rawValue) }
    public static func jogLEDs(_ leds: JogLEDs) -> [UInt8] { [4, leds.rawValue] }
    public static func jogMode(_ mode: JogMode) -> [UInt8] { [3, mode.rawValue, 0, 0, 0, 0, 255] }
}

/// Les rapports de fonctionnalité de l'authentification (ID 6, 10 octets).
public enum AuthReport {
    public static let id: UInt8 = 6
    public static let length = 10
    public static let reset: [UInt8] = [6, 0] + [UInt8](repeating: 0, count: 8)
    /// Notre défi à l'appareil : on ne vérifie pas l'appareil, donc zéro.
    public static let hostChallenge: [UInt8] = [6, 1] + [UInt8](repeating: 0, count: 8)
    public static func hostResponse(_ r: UInt64) -> [UInt8] { [6, 3] + le64Bytes(r) }
}

// MARK: - Petit-boutiste

func le32(_ b: [UInt8], _ at: Int) -> UInt32 {
    (0..<4).reduce(0) { $0 | UInt32(b[at + $1]) << (8 * UInt32($1)) }
}

func le64(_ b: [UInt8], _ at: Int) -> UInt64 {
    (0..<8).reduce(0) { $0 | UInt64(b[at + $1]) << (8 * UInt64($1)) }
}

func le32Bytes(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * UInt32($0))) } }
func le64Bytes(_ v: UInt64) -> [UInt8] { (0..<8).map { UInt8(truncatingIfNeeded: v >> (8 * UInt64($0))) } }
