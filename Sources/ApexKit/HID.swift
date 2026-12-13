import Foundation
import IOKit
import IOKit.hid

public enum ApexError: LocalizedError {
    case disconnected, multipleDevices, inUse, inputAccess
    case io(String, IOReturn)

    public var errorDescription: String? {
        switch self {
        case .disconnected: return "Connect the wired Apex Pro TKL Gen 3 over USB."
        case .multipleDevices: return "Connect one Apex Pro TKL Gen 3 at a time."
        case .inUse: return "Another Apex Control process is using the keyboard."
        case .inputAccess: return "macOS denied access to the keyboard."
        case let .io(action, code):
            return "\(action) returned \(String(format: "0x%08X", UInt32(bitPattern: code)))."
        }
    }
}

public enum Reports {
    // IOKit takes the report ID separately. This device uses unnumbered reports.
    public static func oled(_ frame: OLED) -> [UInt8] {
        [0x1f, 0x81] + frame.bytes + [0, 0]
    }

    public static func output(_ command: UInt8, _ arguments: [UInt8] = []) -> [UInt8] {
        padded([command] + arguments, to: 64)
    }

    public static func lighting(_ entries: [UInt8: RGB]) -> [UInt8] {
        let entries = entries.sorted { $0.key < $1.key }.prefix(160)
        var bytes: [UInt8] = [0x40, UInt8(entries.count)]
        for (key, color) in entries { bytes += [key, color.red, color.green, color.blue] }
        return padded(bytes, to: 644)
    }

    static func padded(_ bytes: [UInt8], to length: Int) -> [UInt8] {
        precondition(bytes.count <= length)
        return bytes + Array(repeating: 0, count: length - bytes.count)
    }
}

public final class ApexHID {
    private let manager: IOHIDManager
    private let device: IOHIDDevice
    private let lock: Int32

    public init() throws {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: 0x1038,
            kIOHIDProductIDKey: 0x1642,
            kIOHIDPrimaryUsagePageKey: 0xffc0,
            kIOHIDPrimaryUsageKey: 1
        ] as CFDictionary)
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        guard let device = devices.first else { throw ApexError.disconnected }
        guard devices.count == 1 else { throw ApexError.multipleDevices }

        try AppFiles.prepare(AppFiles.root)
        let lock = open(AppFiles.hardwareLock.path, O_WRONLY | O_CREAT | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw POSIXError(.EACCES) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            close(lock)
            throw ApexError.inUse
        }
        let result = IOHIDDeviceOpen(device, 0)
        guard result == kIOReturnSuccess else {
            close(lock)
            if result == kIOReturnNotPermitted { throw ApexError.inputAccess }
            throw ApexError.io("Opening keyboard", result)
        }
        self.manager = manager
        self.device = device
        self.lock = lock
    }

    deinit {
        IOHIDDeviceClose(device, 0)
        close(lock)
    }

    public var isAttached: Bool {
        let service = IOHIDDeviceGetService(device)
        guard service != 0 else { return false }
        var parent: io_registry_entry_t = 0
        let status = IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent)
        if status == KERN_SUCCESS { IOObjectRelease(parent) }
        return status == KERN_SUCCESS
    }

    public var identity: String {
        let version = IOHIDDeviceGetProperty(device, kIOHIDVersionNumberKey as CFString) as? Int
        return "1038:1642 · USB revision " + (version.map { String(format: "%04X", $0) } ?? "unknown")
    }

    public func show(_ frame: OLED) throws { try send(Reports.oled(frame), as: kIOHIDReportTypeFeature) }
    public func releaseOLED() throws { try output(0x1f, [0x82]) }
    public func beginLighting() throws { try output(0x4b) }
    public func releaseLighting() throws { try output(0x41) }
    public func light(_ entries: [UInt8: RGB]) throws {
        try send(Reports.lighting(entries), as: kIOHIDReportTypeFeature)
    }

    public func readConfiguration(slot: Int) throws -> OnboardConfiguration {
        guard OnboardConfiguration.slots.contains(slot) else { throw OnboardError.unsupportedReply }
        var image: [UInt8] = []
        var length: Int?
        while image.count < (length ?? OnboardConfiguration.imageLength) {
            let count = min(500, (length ?? OnboardConfiguration.imageLength) - image.count)
            let request = OnboardConfiguration.readRequest(slot: slot, offset: image.count, count: count)
            try send(request, as: kIOHIDReportTypeFeature)
            var chunk: ArraySlice<UInt8>?
            for _ in 0..<3 {
                Thread.sleep(forTimeInterval: 0.02)
                let reply = try featureReply()
                if reply.count >= count + 2, reply[0] == 0x83, reply[1] == 0 {
                    chunk = reply[2..<(count + 2)]
                    break
                }
            }
            guard let chunk else { throw OnboardError.unsupportedReply }
            image.append(contentsOf: chunk)
            if length == nil, image.count >= 1084 { length = try OnboardConfiguration.expectedLength(from: image) }
        }
        return try OnboardConfiguration(slot: slot, image: image)
    }

    public func setActuation(level: Int, overrides: [UInt8: Int] = [:]) throws {
        try send(KeyboardConfiguration.actuation(level: level, overrides: overrides), as: kIOHIDReportTypeFeature)
    }

    public func setRapidTrigger(_ enabled: Bool, overrides: [UInt8: Bool] = [:]) throws {
        try send(KeyboardConfiguration.rapidTrigger(enabled, overrides: overrides), as: kIOHIDReportTypeFeature)
    }

    public func setSensitivity(_ level: Int) throws {
        try send(KeyboardConfiguration.sensitivity(level), as: kIOHIDReportTypeFeature)
    }

    public func setRapidTap(_ enabled: Bool) throws {
        try output(0x38, [0x66, enabled ? 1 : 0])
    }

    public func readBindings() throws -> [UInt8: [UInt8]] {
        for attempt in 0..<3 {
            if attempt != 0 { Thread.sleep(forTimeInterval: 0.02) }
            try send(KeyboardConfiguration.readBindings(), as: kIOHIDReportTypeFeature)
            Thread.sleep(forTimeInterval: 0.015)
            if let bindings = try? KeyboardConfiguration.decodeBindings(featureReply()) { return bindings }
        }
        throw KeyboardConfigurationError.bindingReply
    }

    public func remapKey(_ source: UInt8, target: UInt8, expected: [UInt8]) throws -> [UInt8: [UInt8]] {
        guard source != 240, KeyboardConfiguration.baseKeys.contains(source),
              target != 240, KeyboardConfiguration.baseKeys.contains(target)
        else { throw KeyboardConfigurationError.invalidValue }
        var bindings = try readBindings()
        guard bindings[source] == expected else { throw KeyboardConfigurationError.bindingReply }
        let value: [UInt8] = [0x51, target, 0, 0, 0]
        if bindings[source] == value { return bindings }
        bindings[source] = value
        try send(KeyboardConfiguration.writeBindings(bindings), as: kIOHIDReportTypeFeature)
        guard let actual = try? readBindings(), actual == bindings else { throw KeyboardConfigurationError.verification }
        return actual
    }

    private func featureReply() throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 644)
        var length = bytes.count
        let result = bytes.withUnsafeMutableBufferPointer {
            IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, $0.baseAddress!, &length)
        }
        guard result == kIOReturnSuccess else { throw ApexError.io("Reading configuration", result) }
        return Array(bytes.prefix(length))
    }

    private func output(_ command: UInt8, _ arguments: [UInt8] = []) throws {
        try send(Reports.output(command, arguments), as: kIOHIDReportTypeOutput)
    }

    private func send(_ bytes: [UInt8], as type: IOHIDReportType) throws {
        let result = bytes.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device, type, 0, $0.baseAddress!, $0.count)
        }
        if result != kIOReturnSuccess {
            throw ApexError.io(String(format: "HID command %02X", bytes[0]), result)
        }
    }
}
