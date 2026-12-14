import Foundation
import Testing
@testable import ApexKit

struct UpgradeTests {
    @Test func duplicateCallbacksAndChords() {
        var gate = PressGate()
        #expect(gate.accept(4, at: 1) == true)
        #expect(!gate.accept(4, at: 1.004) == true)
        #expect(gate.accept(7, at: 1.004) == true)
        #expect(gate.accept(4, at: 1.030) == true)
    }

    @Test func legacyLightingAndExtendedFade() throws {
        let data = Data(#"{"effect":"Key fade","brightness":1,"color":{"red":255,"green":0,"blue":0},"paint":[]}"#.utf8)
        var design = try JSONDecoder().decode(Lighting.self, from: data)
        #expect(design.lifetime == 1.2)
        design.duration = 3
        design.background = 0
        let pulses = [LightingPulse(key: 4, time: 0), LightingPulse(key: 7, time: 1)]
        let lit = design.frame(keys: Key.ansi, elapsed: 2, pulses: pulses, at: 2)
        #expect(lit[4] != RGB(0,0,0))
        #expect(lit[7] != lit[4])
        #expect(lit[5] == RGB(0,0,0))
        #expect(design.frame(keys: Key.ansi, elapsed: 4, pulses: pulses, at: 4)[7] == RGB(0,0,0))
    }

    @Test func completeFramesAndPresets() throws {
        for keys in [Key.ansi, Key.iso] {
            for preset in LightingPreset.allCases {
                let design = preset.lighting(keys: keys)
                #expect(try JSONDecoder().decode(Lighting.self, from: JSONEncoder().encode(design)) == design)
                let colors = design.frame(keys: keys, elapsed: 0.4)
                #expect(colors.count == keys.count)
                #expect(Reports.lighting(colors).count == 644)
            }
        }
    }

    @Test func rotationAndAnimation() throws {
        var settings = Preferences()
        #expect(settings.widget(at: 200) == .agent)
        settings.rotation = [.clock, .system]
        settings.interval = 5
        #expect(settings.widget(at: 4.9) == .clock)
        #expect(settings.widget(at: 5) == .system)
        #expect(settings.widget(at: 10) == .clock)
        #expect(OLED.wave(at: 0) != OLED.wave(at: 1))
        #expect(OLED.wave(at: 1).bytes.count == 640)
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(settings)) == settings)
    }

    @Test func switchOverrides() throws {
        let custom = try KeyboardConfiguration.actuation(level: 18, overrides: [4: 1])
        let original = try KeyboardConfiguration.actuation(level: 18)
        #expect(custom[7...] == original[7...])
        #expect(Array(custom[4...6]) == [4,4,4])
        #expect(throws: KeyboardConfigurationError.self) { try KeyboardConfiguration.actuation(level: 18, overrides: [70: 1]) }
        #expect(throws: KeyboardConfigurationError.self) { try KeyboardConfiguration.sensitivity(0) }
        #expect(Array(try KeyboardConfiguration.sensitivity(2).prefix(5)) == [0x38,0x65,68,4,2])
        #expect(Array(KeyboardConfiguration.rapidTrigger(false, overrides: [4:true]).prefix(7)) == [0x38,0x62,68,4,2,5,0])
    }
}

extension UpgradeTests {
    @Test func previewClicksReachRGBAndRestoreTheProfile() throws {
        for preset in [LightingPreset.ocean, .keyFade] {
            var preview = LightingPreview()
            let applied = LightingPreset.studio.lighting(keys: Key.ansi)
            let draft = preset.lighting(keys: Key.ansi)
            preview.click(draft, at: 2)
            let resolved = preview.resolve(applied: applied, at: 2)
            let design = try #require(resolved)
            #expect(design == draft)
            let pulse = LightingPulse(key: 4, time: 2)
            let start = design.frame(keys: Key.ansi, elapsed: 0, pulses: [pulse], at: 2)
            let next = design.frame(keys: Key.ansi, elapsed: 0.25, pulses: [pulse], at: 2.25)
            #expect(Reports.lighting(start) != Reports.lighting(next))
            preview.click(draft, at: 2.5)
            let active = preview.resolve(applied: applied, at: 2 + draft.lifetime)
            #expect(active == draft)
            let restored = preview.resolve(applied: applied, at: 2.5 + draft.lifetime)
            #expect(restored == applied)
            preview.click(draft, at: 8)
            let paused = preview.resolve(applied: nil, at: 8)
            let resumed = preview.resolve(applied: applied, at: 8.1)
            #expect(paused == nil)
            #expect(resumed == applied)
        }
    }
}

extension UpgradeTests {
    @Test func fixedImagePausesRotationWithoutChangingHardwarePreferences() throws {
        var settings = Preferences()
        settings.rotation = [.agent]
        settings.oledEnabled = false
        settings.animation = [OLED().bytes, OLED().bytes]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("image.bmp")
        // A 2 × 1 white/black, uncompressed 24-bit BMP with row padding.
        let bmp: [UInt8] = [
            66,77,62,0,0,0, 0,0,0,0,54,0,0,0, 40,0,0,0,2,0,0,0,1,0,0,0,1,0,24,0,
            0,0,0,0,8,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
            255,255,255,0,0,0,0,0
        ]
        try Data(bmp).write(to: url)
        try settings.importImage(at: url)
        #expect(settings.animation == nil)
        #expect(!settings.oledEnabled)
        #expect(settings.rotation == [.agent])
        let image = try #require(settings.image.flatMap(OLED.init(bytes:)))
        #expect(image[40, 20])
        #expect(!image[90, 20])
        let saved = folder.appendingPathComponent("prefs.json")
        try settings.save(to: saved)
        var loaded = Preferences.load(from: saved)
        #expect(loaded.widget(at: 120) == .image)
        loaded.rotationPaused = false
        #expect(loaded.widget(at: 120) == .agent)
        loaded.selectDisplay(.image)
        #expect(loaded.widget(at: 121) == .image)
        let previous = loaded
        do {
            try loaded.importImage(at: folder.appendingPathComponent("missing.png"))
            Issue.record("Missing image was accepted")
        } catch { #expect(loaded == previous) }
    }
}
