import Foundation

public struct RGB: Codable, Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(_ red: UInt8, _ green: UInt8, _ blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public func scaled(_ amount: Double) -> RGB {
        let amount = min(1, max(0, amount))
        return RGB(UInt8((Double(red) * amount).rounded()),
                   UInt8((Double(green) * amount).rounded()),
                   UInt8((Double(blue) * amount).rounded()))
    }

    static func hue(_ value: Double) -> RGB {
        let hue = (value - floor(value)) * 6
        let offset = UInt8((255 * (hue - floor(hue))).rounded())
        switch Int(hue) % 6 {
        case 0: return RGB(255, offset, 0)
        case 1: return RGB(255 - offset, 255, 0)
        case 2: return RGB(0, 255, offset)
        case 3: return RGB(0, 255 - offset, 255)
        case 4: return RGB(offset, 0, 255)
        default: return RGB(255, 0, 255 - offset)
        }
    }
}

public struct Key: Identifiable, Sendable {
    public let id: UInt8
    public let label: String
    public let x: Double
    public let y: Double
    public let width: Double

    public static let ansi: [Key] = makeLayout(iso: false)
    public static let iso: [Key] = makeLayout(iso: true)

    private static func makeLayout(iso: Bool) -> [Key] {
        var keys: [Key] = []
        func row(_ y: Double, _ entries: [(UInt8, String, Double)], start: Double = 0) {
            var x = start
            for (usage, label, width) in entries {
                keys.append(Key(id: usage, label: label, x: x, y: y, width: width))
                x += width
            }
        }
        row(0, [(41,"Esc",1)])
        for index in 0..<12 {
            row(0, [(UInt8(58 + index), "F\(index + 1)", 1)],
                start: 2 + Double(index) + Double(index / 4) * 0.5)
        }
        row(0, [(0xfb,"OLED",1)], start: 17.5)
        row(1.5, [(53,"`",1),(30,"1",1),(31,"2",1),(32,"3",1),(33,"4",1),(34,"5",1),
                  (35,"6",1),(36,"7",1),(37,"8",1),(38,"9",1),(39,"0",1),(45,"−",1),(46,"=",1),(42,"⌫",2)])
        row(2.5, [(43,"Tab",1.5),(20,"Q",1),(26,"W",1),(8,"E",1),(21,"R",1),(23,"T",1),
                  (28,"Y",1),(24,"U",1),(12,"I",1),(18,"O",1),(19,"P",1),(47,"[",1),(48,"]",1)]
                  + (iso ? [] : [(49,"\\",1.5)]))
        row(3.5, [(57,"Caps",1.75),(4,"A",1),(22,"S",1),(7,"D",1),(9,"F",1),(10,"G",1),
                  (11,"H",1),(13,"J",1),(14,"K",1),(15,"L",1),(51,";",1),(52,"’",1)]
                  + (iso ? [(50,"#",1),(40,"↵",1.25)] : [(40,"↵",2.25)]))
        row(4.5, (iso ? [(225,"⇧",1.25),(100,"\\",1)] : [(225,"⇧",2.25)])
                  + [(29,"Z",1),(27,"X",1),(6,"C",1),(25,"V",1),(5,"B",1),(17,"N",1),
                     (16,"M",1),(54,",",1),(55,".",1),(56,"/",1),(229,"⇧",2.75)])
        row(5.5, [(224,"Ctrl",1.25),(227,"⌘",1.25),(226,"⌥",1.25),(44,"Space",6.25),
                  (230,"⌥",1.25),(231,"⌘",1.25),(240,"Fn",1.25),(228,"Ctrl",1.25)])
        row(1.5, [(73,"Ins",1),(74,"Home",1),(75,"Pg↑",1)], start: 15.5)
        row(2.5, [(76,"Del",1),(77,"End",1),(78,"Pg↓",1)], start: 15.5)
        row(4.5, [(82,"↑",1)], start: 16.5)
        row(5.5, [(80,"←",1),(81,"↓",1),(79,"→",1)], start: 15.5)
        return keys
    }
}

public struct LightingPulse: Equatable, Sendable {
    public let key: UInt8
    public let time: TimeInterval
    public static let lifetime: TimeInterval = 1.2

    public init(key: UInt8, time: TimeInterval) {
        self.key = key
        self.time = time
    }
}

public struct Lighting: Codable, Equatable, Sendable {
    public enum Effect: String, Codable, CaseIterable, Sendable {
        case staticColor = "Static"
        case perKey = "Per key"
        case breathe = "Breathe"
        case spectrum = "Spectrum"
        case wave = "Rainbow wave"

        case aurora = "Aurora"
        case rain = "Digital rain"
        case comet = "Comet"
        case ripple = "Water ripple"
        case keyFade = "Key fade"

        public var reactive: Bool { self == .ripple || self == .keyFade }
        public var animated: Bool { self != .staticColor && self != .perKey }
    }

    public var effect: Effect = .staticColor
    public var color = RGB(103, 169, 255)
    public var brightness = 0.65
    public var background: Double?
    public var duration: Double?
    public var speed: Double?
    public var width: Double?
    public var lifetime: Double { min(4, max(0.3, duration ?? LightingPulse.lifetime)) }
    public var paint: [UInt8: RGB] = [:]

    public init() {}

    public func frame(keys: [Key], elapsed: TimeInterval, pulses: [LightingPulse] = [],
                      at uptime: TimeInterval = 0) -> [UInt8: RGB] {
        let rate = min(3, max(0.25, speed ?? 1))
        let elapsed = elapsed * rate
        let band = min(4, max(0.5, width ?? 1.7))
        let base = min(0.8, max(0, background ?? 0.08))
        let origins: [(key: Key, age: TimeInterval)] = effect.reactive ? pulses.compactMap { pulse in
            let age = uptime - pulse.time
            guard age >= 0, age < lifetime,
                  let origin = keys.first(where: { $0.id == pulse.key }) else { return nil }
            return (origin, age)
        } : []
        let intensity = brightness.isFinite ? min(1, max(0, brightness)) : 0
        return Dictionary(uniqueKeysWithValues: keys.map { key in
            let value: RGB
            switch effect {
            case .staticColor: value = color
            case .perKey: value = paint[key.id] ?? color
            case .breathe: value = color.scaled(0.25 + 0.75 * (1 + cos(elapsed * .pi / 2)) / 2)
            case .spectrum: value = .hue(elapsed / 6)
            case .wave: value = .hue(key.x / 18.5 - elapsed / 4)
            case .aurora:
                let phase = key.x * 0.23 + key.y * 0.45 + elapsed * 0.8
                let glow = (sin(phase) + 1) * 0.5
                value = RGB.hue(0.47 + glow * 0.24).scaled(0.35 + glow * 0.65)
            case .rain:
                let column = floor(key.x + key.width / 2)
                let head = elapsed * (3 + column.truncatingRemainder(dividingBy: 4)) + column * 7
                let trail = (head - key.y + 12).truncatingRemainder(dividingBy: 12)
                value = color.scaled(0.04 + 0.96 * max(0, 1 - trail / 4))
            case .comet:
                let position = (elapsed * 8).truncatingRemainder(dividingBy: 27) - 4
                let trail = position - (key.x + key.width / 2)
                let glow = trail < 0 ? max(0, 1 + trail / 1.5) : max(0, 1 - trail / 7)
                value = color.scaled(0.08 + 0.92 * glow)
            case .ripple, .keyFade:
                var glow = 0.0
                for (origin, age) in origins {
                    let fade = 1 - age / lifetime
                    if effect == .keyFade {
                        if origin.id == key.id { glow = max(glow, fade * fade) }
                    } else {
                        let distance = hypot(key.x + key.width / 2 - origin.x - origin.width / 2,
                                             key.y - origin.y)
                        let first = max(0, 1 - abs(distance - age * rate * 14) / band)
                        let second = max(0, 1 - abs(distance - (age * rate * 14 - 2.6)) / (band * 0.7))
                        glow = max(glow, max(first, age * rate > 0.18 ? second * 0.55 : 0) * fade)
                    }
                }
                value = color.scaled(base + (1 - base) * glow)
            }
            return (key.id, value.scaled(intensity))
        })
    }
}

public struct Profile: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name = "Default"
    public var apps: [String] = []
    public var lighting = Lighting()
    public init() {}

    public func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Profile {
        var profile = try JSONDecoder().decode(Profile.self, from: data)
        profile.id = UUID()
        profile.name = String(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        if profile.name.isEmpty { profile.name = "Imported profile" }
        profile.lighting.brightness = min(1, max(0, profile.lighting.brightness))
        return profile
    }
}

public struct Preferences: Codable, Equatable {
    public enum Display: String, Codable, CaseIterable {
        case music = "Now Playing"
        case clock = "Clock"
        case date = "Calendar"
        case focus = "Focus timer"
        case profile = "Active profile"
        case system = "CPU / RAM"
        case battery = "Battery"
        case orbit = "Pixel wave"
        case typing = "Typing rate"
        case agent = "Agent status"
        case text = "Custom text"
        case image = "Static image"
    }

    public var rotation: [Display]?
    public var rotationPaused: Bool?

    public var rotating: Bool {
        rotationPaused != true && rotation?.isEmpty == false
    }

    public mutating func selectDisplay(_ mode: Display) {
        display = mode
        if rotating { rotationPaused = true }
    }

    public mutating func importImage(at url: URL) throws {
        let frames = try OLED.images(at: url).map(\.bytes)
        image = frames.first
        animation = frames.count > 1 ? frames : nil
        selectDisplay(.image)
    }

    public var interval: Int?
    public var overlays: Bool?
    public var idleBlank: Bool?

    public func widget(at uptime: TimeInterval) -> Display {
        guard rotating, let rotation else { return display }
        return rotation[Int(max(0, uptime)) / min(60, max(3, interval ?? 10)) % rotation.count]
    }

    public var favorites: Set<String>?
    public var display: Display = .agent
    public var text = "^-^"
    public var animation: [[UInt8]]?
    public var image: [UInt8]?
    public var languageOverrides: [String: String] = [:]
    public var showEqualSign = false
    public var oledEnabled = true
    public var lightingEnabled = false
    public var iso = false
    public var profiles = [Profile()]
    public var selectedProfile: UUID?
    public init() {}

    public static func load(from url: URL = AppFiles.settings) -> Preferences {
        guard let data = try? Data(contentsOf: url),
              var settings = try? JSONDecoder().decode(Preferences.self, from: data) else {
            return Preferences()
        }
        if settings.profiles.isEmpty { settings.profiles = [Profile()] }
        return settings
    }

    public func save(to url: URL = AppFiles.settings) throws {
        try AppFiles.prepare(url.deletingLastPathComponent())
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

/// Only an explicit preview click may temporarily replace the applied RGB design.
public struct LightingPreview {
    private var temporary: Lighting?
    private var expires: TimeInterval = 0

    public init() {}

    public mutating func click(_ draft: Lighting, at now: TimeInterval) {
        guard draft.effect.reactive else { return }
        temporary = draft
        expires = now + draft.lifetime
    }

    public mutating func resolve(applied: Lighting?, at now: TimeInterval) -> Lighting? {
        if applied == nil || now >= expires { temporary = nil }
        return temporary ?? applied
    }
}
