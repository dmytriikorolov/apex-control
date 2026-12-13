import Foundation

public enum OnboardError: LocalizedError {
    case unsupportedReply, invalidImage

    public var errorDescription: String? {
        switch self {
        case .unsupportedReply: return "The keyboard did not return a supported configuration reply."
        case .invalidImage: return "The configuration schema or checksum could not be verified."
        }
    }
}

public struct OnboardConfiguration: Identifiable, Sendable {
    public static let slots = 0..<5
    static let bodyLength = 12_320
    static let imageLength = bodyLength + 4
    public let id: Int
    public let name: String
    public let bytes: Data

    init(slot: Int, image: [UInt8]) throws {
        let length = try Self.expectedLength(from: image)
        let checksumOffset = length - 4
        guard Self.slots.contains(slot), image.count == length,
              Self.crc(image.prefix(checksumOffset)) == Self.word(image, at: checksumOffset)
        else { throw OnboardError.invalidImage }
        id = slot
        let label = String(decoding: image[4..<28].prefix(while: { $0 != 0 }), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        name = label.isEmpty ? "Config \(slot + 1)" : label
        bytes = Data(image)
    }

    static func expectedLength(from prefix: [UInt8]) throws -> Int {
        guard prefix.count >= 1084, word(prefix, at: 0) == 3 else { throw OnboardError.invalidImage }
        switch word(prefix, at: 1080) {
        case 7: return 12_272
        case 8: return imageLength
        default: throw OnboardError.invalidImage
        }
    }

    static func readRequest(slot: Int, offset: Int, count: Int) -> [UInt8] {
        func bytes(_ value: Int, width: Int) -> [UInt8] {
            (0..<width).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        return Reports.padded([0x83, 0x01, UInt8(0x80 + slot)] +
                              bytes(count, width: 2) + bytes(offset, width: 4), to: 644)
    }

    static func crc(_ bytes: ArraySlice<UInt8>) -> UInt32 {
        var crc: UInt32 = .max
        let array = Array(bytes)
        for offset in stride(from: 0, to: array.count, by: 4) {
            crc ^= word(array, at: offset)
            for _ in 0..<32 {
                let polynomial: UInt32 = crc & 0x8000_0000 == 0 ? 0 : 0x04c1_1db7
                crc = (crc << 1) ^ polynomial
            }
        }
        return crc
    }

    private static func word(_ bytes: [UInt8], at index: Int) -> UInt32 {
        UInt32(bytes[index]) | UInt32(bytes[index + 1]) << 8 |
        UInt32(bytes[index + 2]) << 16 | UInt32(bytes[index + 3]) << 24
    }
}
