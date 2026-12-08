#if os(macOS)
import Foundation
import IOKit.hid

/// Le transport réel : trouve le Speed Editor avec IOKit, l'ouvre et relaie ses rapports.
///
/// Les rappels arrivent sur la boucle d'exécution passée à `start(on:)`.
public final class IOKitSpeedEditorTransport: SpeedEditorTransport {
    public var inputHandler: (([UInt8]) -> Void)?
    public var onConnect: ((IOKitSpeedEditorTransport) -> Void)?
    public var onDisconnect: ((IOKitSpeedEditorTransport) -> Void)?

    public private(set) var productName: String?
    public private(set) var transportName: String?
    public var isConnected: Bool { device != nil }

    private let manager: IOHIDManager
    private var started = false
    private var paused = false
    private var device: IOHIDDevice?
    private let bufferSize = 64
    private let inputBuffer: UnsafeMutablePointer<UInt8>

    public init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        inputBuffer = .allocate(capacity: bufferSize)
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: SpeedEditorIDs.vendorID,
            kIOHIDProductIDKey as String: SpeedEditorIDs.productID,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
    }

    deinit {
        stop()
        inputBuffer.deallocate()
    }

    /// Commence à chercher l'appareil. Renvoie un code IOKit (0 = succès).
    @discardableResult
    public func start(on runLoop: RunLoop = .current) -> IOReturn {
        started = true
        paused = false
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<IOKitSpeedEditorTransport>.fromOpaque(ctx).takeUnretainedValue().attach(dev)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<IOKitSpeedEditorTransport>.fromOpaque(ctx).takeUnretainedValue().detach(dev)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, runLoop.getCFRunLoop(), CFRunLoopMode.defaultMode.rawValue)
        return IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Libère l'appareil sans fermer le gestionnaire : `resume()` le retrouve tout de suite.
    /// (Fermer puis rouvrir le gestionnaire ne relistait pas l'appareil déjà branché.)
    public func pause() {
        paused = true
        if let device { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        device = nil
    }

    /// Reprend l'appareil : relit ceux qui sont déjà là, l'USB avant le Bluetooth.
    public func resume() {
        paused = false
        guard started, device == nil else { return }
        let found = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? [])
            .sorted { Self.isUSB($0) && !Self.isUSB($1) }
        if let first = found.first { attach(first) }
    }

    public func stop() {
        if let device { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        device = nil
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private static func transport(of dev: IOHIDDevice) -> String? {
        IOHIDDeviceGetProperty(dev, kIOHIDTransportKey as CFString) as? String
    }

    private static func isUSB(_ dev: IOHIDDevice) -> Bool {
        transport(of: dev) == "USB"
    }

    /// Un Speed Editor apparaît. On n'en tient qu'un : l'USB passe avant le
    /// Bluetooth (branché en USB, l'appareil peut rester un moment visible des deux côtés).
    private func attach(_ dev: IOHIDDevice) {
        if paused { return }
        if let current = device {
            guard !CFEqual(current, dev), Self.isUSB(dev), !Self.isUSB(current) else { return }
            IOHIDDeviceClose(current, IOOptionBits(kIOHIDOptionsTypeNone))
            device = nil
            onDisconnect?(self)
        }
        let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else {
            FileHandle.standardError.write("Impossible d'ouvrir le Speed Editor (IOKit 0x\(String(UInt32(bitPattern: r), radix: 16))). Est-il utilisé par DaVinci Resolve ?\n".data(using: .utf8)!)
            return
        }
        device = dev
        productName = IOHIDDeviceGetProperty(dev, kIOHIDProductKey as CFString) as? String
        transportName = Self.transport(of: dev)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(dev, inputBuffer, bufferSize, { ctx, result, _, _, reportID, report, length in
            guard let ctx, result == kIOReturnSuccess else { return }
            let me = Unmanaged<IOKitSpeedEditorTransport>.fromOpaque(ctx).takeUnretainedValue()
            var bytes = Array(UnsafeBufferPointer(start: report, count: length))
            // Selon le chemin IOKit, l'ID peut manquer en tête : on le remet.
            if bytes.first != UInt8(truncatingIfNeeded: reportID) { bytes.insert(UInt8(truncatingIfNeeded: reportID), at: 0) }
            me.inputHandler?(bytes)
        }, ctx)
        onConnect?(self)
    }

    /// L'appareil tenu disparaît : on prend l'autre s'il est encore là
    /// (son apparition avait été ignorée tant que le premier était tenu).
    private func detach(_ dev: IOHIDDevice) {
        guard let device, CFEqual(device, dev) else { return }
        self.device = nil
        onDisconnect?(self)
        let others = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? [])
            .filter { !CFEqual($0, dev) }
            .sorted { Self.isUSB($0) && !Self.isUSB($1) }
        if let next = others.first { attach(next) }
    }

    // MARK: - SpeedEditorTransport

    public func setFeatureReport(_ bytes: [UInt8]) throws {
        try set(bytes, type: kIOHIDReportTypeFeature, what: "SetReport feature")
    }

    public func setOutputReport(_ bytes: [UInt8]) throws {
        try set(bytes, type: kIOHIDReportTypeOutput, what: "SetReport output")
    }

    public func getFeatureReport(id: UInt8, length: Int) throws -> [UInt8] {
        guard let device else { throw TransportError.notConnected }
        var buf = [UInt8](repeating: 0, count: length)
        buf[0] = id
        var len = CFIndex(length)
        let r = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, CFIndex(id), &buf, &len)
        guard r == kIOReturnSuccess else { throw TransportError.io("GetReport feature", code: r) }
        var out = Array(buf.prefix(len))
        if out.first != id { out.insert(id, at: 0) }
        return out
    }

    private func set(_ bytes: [UInt8], type: IOHIDReportType, what: String) throws {
        guard let device else { throw TransportError.notConnected }
        guard let id = bytes.first else { return }
        let r = bytes.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device, type, CFIndex(id), $0.baseAddress!, $0.count)
        }
        guard r == kIOReturnSuccess else { throw TransportError.io(what, code: r) }
    }
}
#endif
