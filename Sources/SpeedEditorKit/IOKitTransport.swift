#if os(macOS)
import Foundation
import IOKit.hid

/// The real transport: finds the Speed Editor with IOKit, opens it and relays its reports.
///
/// Callbacks arrive on the run loop passed to `start(on:)`.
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

    /// Starts looking for the device. Returns an IOKit code (0 = success).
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

    /// Releases the device without closing the manager: `resume()` finds it again right away.
    /// (Closing then reopening the manager did not list the already plugged-in device again.)
    public func pause() {
        paused = true
        if let device { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        device = nil
    }

    /// Takes the device back: rereads those already there, USB before Bluetooth.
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

    /// A Speed Editor appears. We hold only one: USB comes before
    /// Bluetooth (plugged in over USB, the device can stay visible on both sides for a while).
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
            FileHandle.standardError.write("Unable to open the Speed Editor (IOKit 0x\(String(UInt32(bitPattern: r), radix: 16))). Is DaVinci Resolve using it?\n".data(using: .utf8)!)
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
            // Depending on the IOKit path, the ID may be missing at the front: put it back.
            if bytes.first != UInt8(truncatingIfNeeded: reportID) { bytes.insert(UInt8(truncatingIfNeeded: reportID), at: 0) }
            me.inputHandler?(bytes)
        }, ctx)
        onConnect?(self)
    }

    /// The held device disappears: take the other one if it is still there
    /// (its appearance was ignored while the first was held).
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
