import ApexKit
import Foundation
import IOKit.hid

// Observe only the Apex keyboard collection. Vendor, consumer and other keyboards
// are excluded, and only numeric key usages reach the lighting renderer.
@MainActor
final class ReactiveInput {
    enum Status {
        case inactive, needsPermission, unavailable, waitingForKeys, receivingKeys
    }

    private var manager: IOHIDManager?
    private var reports = KeyboardReports()
    private var gate = PressGate()
    var interfaceCount: Int {
        guard let manager, let devices = IOHIDManagerCopyDevices(manager) else { return 0 }
        return CFSetGetCount(devices)
    }
    private var receivedKey = false
    private let onPress: (UInt8, TimeInterval) -> Void

    init(onPress: @escaping (UInt8, TimeInterval) -> Void) {
        self.onPress = onPress
    }

    func start() -> Status {
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else {
            stop()
            return .needsPermission
        }
        if manager != nil { return receivedKey ? .receivingKeys : .waitingForKeys }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: 0x1038,
            kIOHIDProductIDKey: 0x1642,
            kIOHIDPrimaryUsagePageKey: 1,
            kIOHIDPrimaryUsageKey: 6
        ] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard result == kIOReturnSuccess, let context, IOHIDValueGetIntegerValue(value) == 1 else { return }
            let element = IOHIDValueGetElement(value)
            let usage = IOHIDElementGetUsage(element)
            guard IOHIDElementGetUsagePage(element) == 7, (4...240).contains(usage) else { return }
            let observer = Unmanaged<ReactiveInput>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { observer.emit(UInt8(usage)) }
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, result, _, type, id, bytes, length in
            guard result == kIOReturnSuccess, type == kIOHIDReportTypeInput,
                  let context else { return }
            let observer = Unmanaged<ReactiveInput>.fromOpaque(context).takeUnretainedValue()
            // The manager is scheduled only on the main run loop.
            MainActor.assumeIsolated {
                observer.receive(UnsafeBufferPointer(start: bytes, count: length), reportID: id)
            }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, _ in
            guard let context else { return }
            let observer = Unmanaged<ReactiveInput>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { observer.resetReports() }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), RunLoop.Mode.common.rawValue as CFString)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), RunLoop.Mode.common.rawValue as CFString)
            IOHIDManagerClose(manager, 0)
            return .unavailable
        }
        self.manager = manager
        return .waitingForKeys
    }

    func stop() {
        guard let manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), RunLoop.Mode.common.rawValue as CFString)
        IOHIDManagerClose(manager, 0)
        self.manager = nil
        resetReports()
    }

    private func resetReports() {
        gate = PressGate()
        reports = KeyboardReports()
        receivedKey = false
    }

    private func receive(_ report: UnsafeBufferPointer<UInt8>, reportID: UInt32) {
        let payload: UnsafeBufferPointer<UInt8>
        if (report.count == 9 || report.count == 33), report.first == UInt8(truncatingIfNeeded: reportID) {
            payload = UnsafeBufferPointer(rebasing: report.dropFirst())
        } else {
            payload = report
        }
        guard let presses = reports.presses(in: payload), !presses.isEmpty else { return }
        for key in presses { emit(key) }
    }

    private func emit(_ key: UInt8) {
        let now = ProcessInfo.processInfo.systemUptime
        guard gate.accept(key, at: now) else { return }
        receivedKey = true
        onPress(key, now)
    }
}
