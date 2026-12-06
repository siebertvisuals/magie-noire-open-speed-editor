import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ToolboxCore

/// Envoie raccourcis clavier et défilement au système (CGEvent).
/// Demande l'autorisation « Accessibilité » de macOS.
final class InputPoster {
    private var table: [String: (code: CGKeyCode, shift: Bool, option: Bool)] = [:]
    private var layoutID: String?
    private var warned = false
    var onMissingPermission: () -> Void = {}

    static let named: [String: CGKeyCode] = [
        "esc": CGKeyCode(kVK_Escape), "return": CGKeyCode(kVK_Return), "enter": CGKeyCode(kVK_Return),
        "tab": CGKeyCode(kVK_Tab), "space": CGKeyCode(kVK_Space), "delete": CGKeyCode(kVK_Delete),
        "←": CGKeyCode(kVK_LeftArrow), "→": CGKeyCode(kVK_RightArrow),
        "↑": CGKeyCode(kVK_UpArrow), "↓": CGKeyCode(kVK_DownArrow),
        "f1": CGKeyCode(kVK_F1), "f2": CGKeyCode(kVK_F2), "f3": CGKeyCode(kVK_F3), "f4": CGKeyCode(kVK_F4),
        "f5": CGKeyCode(kVK_F5), "f6": CGKeyCode(kVK_F6), "f7": CGKeyCode(kVK_F7), "f8": CGKeyCode(kVK_F8),
        "f9": CGKeyCode(kVK_F9), "f10": CGKeyCode(kVK_F10), "f11": CGKeyCode(kVK_F11), "f12": CGKeyCode(kVK_F12),
    ]

    var trusted: Bool { AXIsProcessTrusted() }

    func requestPermission() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    private func ensureTrusted() -> Bool {
        if trusted { return true }
        if !warned { warned = true; requestPermission() }
        onMissingPermission()
        return false
    }

    func post(_ s: Shortcut) {
        guard ensureTrusted() else { return }
        var code: CGKeyCode
        var shift = s.shift, option = s.option
        if let n = Self.named[s.key] {
            code = n
        } else if let found = lookup(s.key) {
            code = found.code
            shift = shift || found.shift
            option = option || found.option
        } else {
            log("Raccourci : caractère introuvable dans la disposition clavier : « \(s.key) »")
            return
        }
        var flags: CGEventFlags = []
        if s.command { flags.insert(.maskCommand) }
        if shift { flags.insert(.maskShift) }
        if option { flags.insert(.maskAlternate) }
        if s.control { flags.insert(.maskControl) }
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }

    func type(_ text: String) {
        guard ensureTrusted() else { return }
        let src = CGEventSource(stateID: .hidSystemState)
        for ch in text {
            let units = Array(String(ch).utf16)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)
                e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                e?.post(tap: .cghidEventTap)
            }
        }
    }

    func scroll(_ steps: Int) {
        guard ensureTrusted() else { return }
        // Molette vers la droite = descendre.
        let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                        wheel1: Int32(-steps * 14), wheel2: 0, wheel3: 0)
        e?.post(tap: .cghidEventTap)
    }

    /// Touche qui produit ce caractère dans la disposition active, sans
    /// modificateur, avec ⇧, ⌥ ou ⌥⇧ (AZERTY : « \ » = ⌥⇧ :).
    private func lookup(_ char: String) -> (code: CGKeyCode, shift: Bool, option: Bool)? {
        rebuildIfLayoutChanged()
        return table[char] ?? table[char.lowercased()]
    }

    private func rebuildIfLayoutChanged() {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return }
        let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
        let id = idPtr.map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String }
        if id == layoutID && !table.isEmpty { return }
        layoutID = id
        table = [:]
        guard let dataPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return }
        let data = Unmanaged<CFData>.fromOpaque(dataPtr).takeUnretainedValue() as Data
        data.withUnsafeBytes { raw in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
            // Ordre de préférence : sans modificateur d'abord.
            let mods: [(UInt32, Bool, Bool)] = [(0, false, false), (UInt32(shiftKey >> 8), true, false),
                                                (UInt32(optionKey >> 8), false, true),
                                                (UInt32((shiftKey | optionKey) >> 8), true, true)]
            for (m, shift, option) in mods {
                for code in 0..<128 where Self.named.values.contains(CGKeyCode(code)) == false {
                    var dead: UInt32 = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    var len = 0
                    let err = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), m,
                                             UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                             &dead, 4, &len, &chars)
                    guard err == noErr, len == 1 else { continue }
                    let s = String(utf16CodeUnits: chars, count: len)
                    // Pour une lettre, la version minuscule suffit : ⇧ vient du raccourci.
                    let key = s.lowercased()
                    if table[key] == nil {
                        table[key] = (CGKeyCode(code), shift && s == key, option)
                    }
                }
            }
        }
    }
}
