import Foundation

public enum LightingPreset: String, CaseIterable, Identifiable, Sendable {
    case ocean = "Deep Ocean"
    case sakura = "Sakura"
    case cyber = "Cyberpunk"
    case north = "Northern Lights"
    case matrix = "Matrix"
    case nova = "Supernova"
    case night = "Midnight"
    case dracula = "Dracula"
    case competitive = "Competitive"
    case reading = "Reading"
    case studio = "Studio"
    case ember = "Ember"
    case ice = "Glacier"
    case neon = "Neon"
    case wasd = "WASD"
    case wave = "Rainbow"
    case ripple = "Lagoon"
    case keyFade = "Key glow"
    case comet = "Meteor"

    public var id: Self { self }

    public var swatches: [RGB] {
        switch self {
        case .ocean: return [RGB(25, 182, 255)]
        case .sakura: return [RGB(255, 155, 204)]
        case .cyber: return [RGB(255, 23, 163), RGB(0, 233, 255)]
        case .north: return [RGB(48, 255, 215)]
        case .matrix: return [RGB(44, 255, 99)]
        case .nova: return [RGB(255, 109, 12)]
        case .night: return [RGB(88, 98, 255)]
        case .dracula: return [RGB(111, 63, 180), RGB(255, 108, 182)]
        case .competitive: return [RGB(42, 64, 92), RGB(255, 183, 41)]
        case .reading: return [RGB(255, 192, 117)]
        case .studio: return [RGB(225, 215, 195)]
        case .ember: return [RGB(255, 90, 20), RGB(255, 150, 54)]
        case .ice: return [RGB(59, 108, 220), RGB(140, 232, 255)]
        case .neon: return [RGB(215, 40, 170), RGB(40, 220, 205)]
        case .wasd: return [RGB(33, 46, 71), RGB(65, 239, 152)]
        case .wave: return [RGB(250, 75, 91), RGB(82, 213, 130), RGB(83, 134, 247)]
        case .ripple: return [RGB(68, 190, 255)]
        case .keyFade: return [RGB(255, 190, 95)]
        case .comet: return [RGB(180, 95, 255)]
        }
    }

    public func lighting(keys: [Key]) -> Lighting {
        var design = Lighting()
        let colors = swatches
        design.color = colors[0]
        switch self {
        case .ocean:
            design.effect = .ripple
            design.duration = 2.4; design.speed = 0.7
        case .sakura:
            design.effect = .keyFade
            design.duration = 1.8
        case .cyber:
            design.effect = .perKey
            for key in keys {
                let t = key.x / 18.5
                design.paint[key.id] = RGB(UInt8(255 * (1-t)), UInt8(23 + 210*t), UInt8(163 + 92*t))
            }
        case .north:
            design.effect = .aurora
            design.speed = 0.5
        case .matrix:
            design.effect = .rain
            design.speed = 0.85
        case .nova:
            design.effect = .ripple
            design.speed = 1.6; design.width = 2.6
        case .night:
            design.effect = .keyFade
            design.background = 0.015
        case .dracula:
            design.effect = .perKey
            for key in keys where (224...231).contains(key.id) { design.paint[key.id] = colors[1] }
        case .competitive:
            design.effect = .perKey
            for key in keys where [4,7,22,26,20,8,21,44,225,224,79,80,81,82].contains(key.id) { design.paint[key.id] = colors[1] }
        case .reading:
            design.effect = .staticColor
            design.brightness = 0.18
        case .studio:
            design.brightness = 0.28
        case .ember:
            design.effect = .breathe
            design.brightness = 0.48
        case .wave:
            design.effect = .wave
            design.brightness = 0.62
        case .ripple:
            design.effect = .ripple
            design.brightness = 0.8
        case .keyFade:
            design.effect = .keyFade
            design.brightness = 0.8
        case .comet:
            design.effect = .comet
            design.brightness = 0.75
        case .ice, .neon, .wasd:
            design.effect = .perKey
            design.brightness = 0.63
            let movementKeys: Set<UInt8> = [4, 7, 22, 26, 79, 80, 81, 82]
            for key in keys {
                let highlighted: Bool
                switch self {
                case .ice: highlighted = key.y == 0 || key.x >= 15.5
                case .neon: highlighted = key.x >= 8
                case .wasd: highlighted = movementKeys.contains(key.id)
                default: highlighted = false
                }
                if highlighted { design.paint[key.id] = colors[1] }
            }
        }
        return design
    }
}

public struct SavedLightingPreset: Codable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let lighting: Lighting

    public init?(name: String, lighting: Lighting) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !name.isEmpty else { return nil }
        self.id = UUID()
        self.name = name
        self.lighting = lighting
    }

    private static let path = AppFiles.root.appendingPathComponent("lighting-presets.json")

    public static func load(from url: URL? = nil) throws -> [Self] {
        let url = url ?? path
        do {
            return try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    public static func save(_ presets: [Self], to url: URL? = nil) throws {
        let url = url ?? path
        try AppFiles.prepare(url.deletingLastPathComponent())
        try JSONEncoder().encode(presets).write(to: url, options: .atomic)
    }
}
