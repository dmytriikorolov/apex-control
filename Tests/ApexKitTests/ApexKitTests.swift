import Foundation
import Testing
@testable import ApexKit

struct ApexKitTests {
    @Test func oledPagePackingAndCommand() {
        var frame = OLED()
        frame[10, 0] = true
        frame[10, 7] = true
        frame[10, 8] = true
        #expect(frame.bytes[10] == 0x81)
        #expect(frame.bytes[138] == 1)
        frame[10, 0] = false
        #expect(frame.bytes[10] == 0x80)
        let report = Reports.oled(frame)
        #expect(report.count == 644)
        #expect(Array(report.prefix(2)) == [0x1f, 0x81])
        #expect(Array(report[2..<642]) == frame.bytes)
        #expect(Array(report.suffix(2)) == [0, 0])
        #expect(OLED.dashboard(language: "UA", right: "WORKING")[44, 10])
        #expect(OLED.dashboard(language: "UA", right: "WORKING") != OLED.dashboard(language: "RU", right: "^-^"))
    }

    @Test func oledRecoveryRefreshesUnchangedFramesButYieldsWhenPaused() {
        let idle = OLED.dashboard(language: "EN", right: "IDLE")
        let working = OLED.dashboard(language: "EN", right: "WORKING")
        var refresh = OLEDRefresh()
        #expect(refresh.update(for: idle, at: 0) == .show(idle))
        refresh.didSend(.show(idle), at: 0)
        #expect(refresh.update(for: idle, at: 7.9) == nil)
        #expect(refresh.update(for: idle, at: 8) == .show(idle))
        #expect(refresh.update(for: idle, at: 1, force: true) == .show(idle))
        #expect(refresh.update(for: working, at: 1) == .show(working))
        #expect(refresh.update(for: nil, at: 1) == .release)
        refresh.didSend(.release, at: 1)
        #expect(refresh.update(for: nil, at: 60, force: true) == nil)
        #expect(refresh.update(for: idle, at: 60) == .show(idle))
    }

    @Test func onboardImageRequiresMatchingSchemaAndChecksum() throws {
        var image = [UInt8](repeating: 0, count: OnboardConfiguration.imageLength)
        image[0] = 3
        image[1080] = 8
        image.replaceSubrange(4..<8, with: "Work".utf8)
        let crc = OnboardConfiguration.crc(image.prefix(OnboardConfiguration.bodyLength))
        for byte in 0..<4 {
            image[OnboardConfiguration.bodyLength + byte] = UInt8(truncatingIfNeeded: crc >> (byte * 8))
        }
        let decoded = try OnboardConfiguration(slot: 1, image: image)
        #expect(decoded.name == "Work")
        #expect(decoded.id == 1)
        #expect(decoded.bytes == Data(image))
        image[40] ^= 1
        #expect(throws: OnboardError.self) { try OnboardConfiguration(slot: 1, image: image) }

        let request = OnboardConfiguration.readRequest(slot: 4, offset: 12000, count: 324)
        #expect(Array(request.prefix(9)) == [0x83, 1, 0x84, 0x44, 1, 0xe0, 0x2e, 0, 0])
        #expect(request.count == 644)
    }

    @Test func schemaSevenProfilesUseTheShorterChecksumBoundary() throws {
        var bytes = [UInt8](repeating: 0, count: 12_272)
        bytes[0] = 3
        bytes[1080] = 7
        let size = try OnboardConfiguration.expectedLength(from: Array(bytes.prefix(1500)))
        #expect(size == bytes.count)
        let crc = OnboardConfiguration.crc(bytes.dropLast(4))
        for index in 0..<4 {
            bytes[size - 4 + index] = UInt8(truncatingIfNeeded: crc >> (index * 8))
        }
        let profile = try OnboardConfiguration(slot: 0, image: bytes)
        #expect(profile.bytes.count == 12_272)
        #expect(throws: OnboardError.self) {
            try OnboardConfiguration(slot: 0, image: bytes + Array(repeating: 0, count: 52))
        }
    }

    @Test func languageAliasesAndOverride() {
        #expect(InputLanguage.label(languages: ["uk-UA"], overrides: [:], sourceID: "A") == "UA")
        #expect(InputLanguage.label(languages: ["ru"], overrides: [:], sourceID: "B") == "RU")
        #expect(InputLanguage.label(languages: ["en-US"], overrides: ["C": "EN="], sourceID: "C") == "EN=")
        #expect(InputLanguage.label(languages: [], overrides: [:], sourceID: "") == "–")
    }

    @Test func agentLifecycle() throws {
        let now = Date()
        let lifecycle: [(String, AgentStatus)] = [
            ("SessionStart", .idle), ("UserPromptSubmit", .thinking), ("PreToolUse", .working),
            ("PostToolUse", .thinking), ("Stop", .done), ("SessionEnd", .idle)
        ]
        for agent in Agent.allCases {
            for (event, state) in lifecycle {
                let data = try JSONSerialization.data(withJSONObject: ["hook_event_name": event,
                                           "session_id": "s", "prompt": "private"])
                let decoded = try AgentEvent.hook(agent: agent, payload: data, date: now)
                let value = try #require(decoded)
                #expect(value.status == state)
                #expect(!String(decoding: try JSONEncoder().encode(value), as: UTF8.self).contains("private"))
            }
        }
        let thinking = AgentEvent(agent: .codex, session: "A", status: .thinking, date: now)
        let done = AgentEvent(agent: .claude, session: "B", status: .done, date: now + 2)
        #expect(AgentEvent.current(from: [thinking, done], now: now + 4) == done)
        #expect(AgentEvent.current(from: [thinking, done], now: now + 8) == thinking)
        #expect(AgentEvent.current(from: [thinking, done], now: now + 901) == nil)
    }

    @Test func sessionEventsReplaceAndRemainIndependent() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date()
        try AgentEvent(agent: .codex, session: "A", status: .thinking, date: now).save(to: directory)
        let working = AgentEvent(agent: .claude, session: "B", status: .working, date: now + 1)
        try working.save(to: directory)
        #expect(AgentEvent.current(in: directory, now: now + 1) == working)
        try AgentEvent(agent: .claude, session: "B", status: .idle, date: now + 2).save(to: directory)
        #expect(AgentEvent.current(in: directory, now: now + 2)?.agent == .codex)
    }

    @Test func lightingUsesHIDOrderAndIncludesBothLayouts() {
        let bytes = Reports.lighting([9: RGB(5,6,7), 4: RGB(2,3,4)])
        #expect(bytes.count == 644)
        #expect(Array(bytes.prefix(10)) == [0x40,2,4,2,3,4,9,5,6,7])
        #expect(Reports.output(0x1f, [0x82]).count == 64)
        var lighting = Lighting()
        lighting.effect = .perKey
        lighting.paint[4] = RGB(200, 0, 0)
        lighting.brightness = 0.5
        #expect(lighting.frame(keys: Key.ansi, elapsed: 0)[4] == RGB(100, 0, 0))
        #expect(Key.ansi.count == 85)
        #expect(Key.iso.count == 86)
        for keys in [Key.ansi, Key.iso] {
            lighting.paint[0xfb] = RGB(60, 100, 140)
            let colors = lighting.frame(keys: keys, elapsed: 0)
            #expect(colors[0xfb] == RGB(30, 50, 70))
            let report = Reports.lighting(colors)
            let offset = 2 + (colors.count - 1) * 4
            #expect(Array(report[offset..<(offset + 4)]) == [0xfb, 30, 50, 70])
        }
    }

    @Test func presetsPopulateEachLayoutAndHighlightMovementKeys() {
        for keys in [Key.ansi, Key.iso] {
            for preset in LightingPreset.allCases {
                let lighting = preset.lighting(keys: keys)
                #expect(lighting.frame(keys: keys, elapsed: 0).count == keys.count)
            }
            let movement = LightingPreset.wasd.lighting(keys: keys)
            #expect(Set(movement.paint.keys) == [4, 7, 22, 26, 79, 80, 81, 82])
            #expect(LightingPreset.wave.lighting(keys: keys).effect.animated)
        }
    }

    @Test func reactiveRipplesTravelAndThenFade() throws {
        var lighting = Lighting()
        lighting.effect = .ripple
        lighting.brightness = 1
        let keys = Key.ansi
        let pulse = LightingPulse(key: 4, time: 0)
        let rest = lighting.frame(keys: keys, elapsed: 0)
        let strike = lighting.frame(keys: keys, elapsed: 0, pulses: [pulse], at: 0)
        let ring = lighting.frame(keys: keys, elapsed: 0, pulses: [pulse], at: 3.0 / 14)
        #expect(strike[4] == lighting.color)
        let lit = try #require(ring[9])
        let dim = try #require(rest[9])
        #expect(lit.blue > dim.blue)
        #expect(lighting.frame(keys: keys, elapsed: 0, pulses: [pulse], at: 2) == rest)
        lighting.effect = .keyFade
        let fade = lighting.frame(keys: keys, elapsed: 0, pulses: [pulse], at: 0.1)
        #expect(fade[9] == rest[9])
        #expect(fade[4] != rest[4])
    }

    @Test func apexBootAndNKROReportsTriggerOnePulsePerPress() {
        var reports = KeyboardReports()
        var boot = [UInt8](repeating: 0, count: 8)
        var nkro = [UInt8](repeating: 0, count: 32)
        boot[0] = 2
        boot[2] = 4
        nkro[0] = 1 << 4
        nkro[28] = 1 << 1
        #expect(boot.withUnsafeBufferPointer { reports.presses(in: $0) } == [4, 225])
        #expect(nkro.withUnsafeBufferPointer { reports.presses(in: $0) } == [])

        var rollover = boot
        rollover[2] = 1
        #expect(rollover.withUnsafeBufferPointer { reports.presses(in: $0) } == [])
        #expect([UInt8(4)].withUnsafeBufferPointer { reports.presses(in: $0) } == nil)
        #expect(boot.withUnsafeBufferPointer { reports.presses(in: $0) } == [])

        let bootRelease = [UInt8](repeating: 0, count: 8)
        let nkroRelease = [UInt8](repeating: 0, count: 32)
        #expect(bootRelease.withUnsafeBufferPointer { reports.presses(in: $0) } == [])
        #expect(nkroRelease.withUnsafeBufferPointer { reports.presses(in: $0) } == [])
        #expect(nkro.withUnsafeBufferPointer { reports.presses(in: $0) } == [4, 225])
    }

    @Test func namedPresetSurvivesRelaunch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("presets.json")
        var lighting = Lighting()
        lighting.effect = .ripple
        lighting.paint[4] = RGB(0, 40, 200)
        let preset = try #require(SavedLightingPreset(name: "  Water  ", lighting: lighting))
        #expect(try SavedLightingPreset.load(from: url).isEmpty)
        try SavedLightingPreset.save([preset], to: url)
        #expect(try SavedLightingPreset.load(from: url) == [preset])
        #expect(preset.name == "Water")
        #expect(SavedLightingPreset(name: " ", lighting: lighting) == nil)
    }

    @Test func switchReportsAddressOnlyAdjustableKeys() throws {
        let packet = try KeyboardConfiguration.actuation(level: 18)
        #expect(KeyboardConfiguration.analogKeys.count == 68)
        #expect(Array(packet.prefix(10)) == [0x38, 0x61, 68, 0, 4, 40, 37, 5, 40, 37])
        #expect(packet.count == 644)
        #expect(Array(KeyboardConfiguration.rapidTrigger(true).prefix(7)) == [0x38, 0x62, 68, 4, 2, 5, 2])
        #expect(throws: KeyboardConfigurationError.self) { try KeyboardConfiguration.actuation(level: 0) }
    }

    @Test func bindingsRequireAllKeysAndPreserveOtherActions() throws {
        let keys = KeyboardConfiguration.baseKeys
        #expect(keys.count == 91)
        #expect(keys.contains(100))
        #expect(!keys.contains(0xfb))
        #expect(KeyboardConfiguration.readBindings().count == 644)
        let records = Dictionary(uniqueKeysWithValues: keys.map { ($0, [UInt8(0x51), $0, 0, 0, 0]) })
        let response: [UInt8] = [0xb6, 0, 0, 91] + keys.flatMap { key -> [UInt8] in
            [key, 0x51, key, 0, 0, 0]
        }
        #expect(try KeyboardConfiguration.decodeBindings(response) == records)
        #expect(throws: KeyboardConfigurationError.self) {
            try KeyboardConfiguration.decodeBindings(Array(response.dropLast()))
        }
        var changed = records
        changed[4] = [0x51, 7, 0, 0, 0]
        #expect(Array(try KeyboardConfiguration.writeBindings(changed).prefix(15)) ==
                [0x36, 0, 91, 4, 0x51, 7, 0, 0, 0, 5, 0x51, 5, 0, 0, 0])
    }

    @Test func profileImportGetsIndependentIdentity() throws {
        var profile = Profile()
        profile.lighting.effect = .wave
        profile.apps = ["example.bundle"]
        let decoded = try Profile.decode(profile.encode())
        #expect(decoded.id != profile.id)
        #expect(decoded.lighting == profile.lighting)
        #expect(decoded.apps == profile.apps)
    }

    @Test func hookMergeIsIdempotentAndPreservesOtherHooks() throws {
        let existing = Data(#"{"setting":true,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"keep"}]}]}}"#.utf8)
        let cli = URL(fileURLWithPath: "/Applications/Dima's Apex.app/Contents/MacOS/apexctl")
        let once = try HookSetup.merge(existing, agent: .codex, cli: cli, install: true)
        #expect(try HookSetup.merge(once, agent: .codex, cli: cli, install: true) == once)
        #expect(String(decoding: once, as: UTF8.self).contains("agent-event codex"))
        let removed = try HookSetup.merge(once, agent: .codex, cli: cli, install: false)
        let after = try JSONSerialization.jsonObject(with: removed) as? NSDictionary
        let before = try JSONSerialization.jsonObject(with: existing) as? NSDictionary
        #expect(after == before)
    }
}
