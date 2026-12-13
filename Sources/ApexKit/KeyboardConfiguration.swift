import Foundation

public enum KeyboardConfigurationError: LocalizedError {
    case invalidValue, bindingReply, verification

    public var errorDescription: String? {
        switch self {
        case .invalidValue: return "This setting is outside the supported keyboard range."
        case .bindingReply: return "The keyboard did not return a complete key map. No bindings were written."
        case .verification: return "The binding write could not be confirmed. Reload the onboard profile to restore its saved bindings."
        }
    }
}

public enum KeyboardConfiguration {
    public static let analogKeys: [UInt8] = {
        var keys = Array(UInt8(4)...40)
        keys.append(contentsOf: 42...57)
        keys.append(100)
        keys.append(contentsOf: 135...139)
        keys.append(contentsOf: 224...231)
        keys.append(240)
        return keys
    }()

    static let baseKeys: [UInt8] = {
        var keys = analogKeys
        keys.append(41)
        keys.append(contentsOf: 58...69)
        keys.append(contentsOf: 73...82)
        return keys.sorted()
    }()

    // These are raw Hall threshold pairs for the wired Gen 3. The HID report
    // orders the high threshold before the low threshold.
    private static let primary: [(low: UInt8, high: UInt8)] = [
        (4,4),(3,4),(4,5),(5,7),(7,8),(8,10),(10,11),(11,13),(13,15),(15,17),
        (17,19),(19,22),(22,24),(24,27),(27,30),(30,34),(34,37),(37,40),(40,44),(44,49),
        (49,54),(54,59),(59,65),(65,72),(72,79),(79,86),(86,94),(94,103),(103,113),(113,124),
        (124,136),(136,148),(148,164),(164,180),(180,189),(189,199),(199,209),(209,219),(211,219),(213,219)
    ]

    static func actuation(level: Int, overrides: [UInt8: Int] = [:]) throws -> [UInt8] {
        guard (1...primary.count).contains(level) else { throw KeyboardConfigurationError.invalidValue }
        guard overrides.allSatisfy({ analogKeys.contains($0.key) && (1...40).contains($0.value) })
        else { throw KeyboardConfigurationError.invalidValue }
        var packet: [UInt8] = [0x38, 0x61, UInt8(analogKeys.count), 0]
        for key in analogKeys {
            let pair = primary[(overrides[key] ?? level) - 1]
            packet += [key, pair.high, pair.low]
        }
        return Reports.padded(packet, to: 644)
    }

    static func rapidTrigger(_ enabled: Bool, overrides: [UInt8: Bool] = [:]) -> [UInt8] {
        Reports.padded([0x38, 0x62, UInt8(analogKeys.count)] +
                       analogKeys.flatMap { [$0, (overrides[$0] ?? enabled) ? 2 : 0] }, to: 644)
    }

    static func sensitivity(_ level: Int) throws -> [UInt8] {
        guard (1...10).contains(level) else { throw KeyboardConfigurationError.invalidValue }
        return Reports.padded([0x38, 0x65, UInt8(analogKeys.count)] +
            analogKeys.flatMap { [$0, UInt8(level)] }, to: 644)
    }

    static func readBindings() -> [UInt8] {
        Reports.padded([0xb6, 0, UInt8(baseKeys.count)] + baseKeys.flatMap { [$0, 0, 0, 0, 0, 0] }, to: 644)
    }

    static func decodeBindings(_ report: [UInt8]) throws -> [UInt8: [UInt8]] {
        guard report.count >= 4 + baseKeys.count * 6,
              Array(report.prefix(4)) == [0xb6, 0, 0, UInt8(baseKeys.count)]
        else { throw KeyboardConfigurationError.bindingReply }
        var result: [UInt8: [UInt8]] = [:]
        for offset in stride(from: 4, to: 4 + baseKeys.count * 6, by: 6) {
            let key = report[offset]
            guard baseKeys.contains(key), result[key] == nil else { throw KeyboardConfigurationError.bindingReply }
            result[key] = Array(report[(offset + 1)..<(offset + 6)])
        }
        return result
    }

    static func writeBindings(_ bindings: [UInt8: [UInt8]]) throws -> [UInt8] {
        guard bindings.count == baseKeys.count, baseKeys.allSatisfy({ bindings[$0]?.count == 5 })
        else { throw KeyboardConfigurationError.invalidValue }
        return Reports.padded([0x36, 0, UInt8(baseKeys.count)] + baseKeys.flatMap { [$0] + (bindings[$0] ?? []) },
                              to: 644)
    }
}
