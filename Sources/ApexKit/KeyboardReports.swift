import Foundation

/// Tracks new presses from the wired Gen 3's unnumbered boot and NKRO reports.
public struct KeyboardReports {
    private var bootKeys: Set<UInt8> = []
    private var nkroKeys: Set<UInt8> = []

    public init() {}

    /// Returns nil for an unsupported report and an empty array for a valid
    /// report without a new press.
    public mutating func presses(in report: UnsafeBufferPointer<UInt8>) -> [UInt8]? {
        let previouslyHeld = bootKeys.union(nkroKeys)
        switch report.count {
        case 8:
            // The first byte contains modifiers, followed by a reserved byte
            // and six usage slots. Usages 1–3 indicate a boot report error.
            let slots = report.dropFirst(2)
            guard !slots.contains(where: { (1...3).contains($0) }) else { return [] }
            bootKeys = Set(slots.filter { (4...240).contains($0) })
            for bit in 0..<8 where report[0] & (1 << bit) != 0 {
                bootKeys.insert(224 + UInt8(bit))
            }
        case 32:
            // Each bit is indexed by its keyboard usage, including modifiers.
            nkroKeys = Set((UInt8(4)...240).filter { usage in
                report[Int(usage) / 8] & (1 << (usage % 8)) != 0
            })
        default:
            return nil
        }
        return bootKeys.union(nkroKeys).subtracting(previouslyHeld).sorted()
    }
}

/// HID values and raw reports can arrive in either order for the same press.
public struct PressGate {
    private var recent: [UInt8: TimeInterval] = [:]
    public init() {}

    public mutating func accept(_ usage: UInt8, at now: TimeInterval) -> Bool {
        recent = recent.filter { now - $0.value < 0.012 }
        guard recent[usage] == nil else { return false }
        recent[usage] = now
        return true
    }
}
