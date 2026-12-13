import ApexKit
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())

func run() throws {
    switch arguments {
    case ["probe"]:
        let keyboard = try ApexHID()
        print(keyboard.identity)
    case ["oled-test"]:
        let keyboard = try ApexHID()
        try keyboard.show(.dashboard(language: "EN", right: "^-^"))
        print("OLED test frame accepted by macOS for \(keyboard.identity)")
    case ["oled-release"]:
        try ApexHID().releaseOLED()
        print("OLED release report accepted by macOS")
    case ["reactive-test"]:
        let keyboard = try ApexHID()
        try keyboard.beginLighting()
        defer { try? keyboard.releaseLighting() }
        for preset in [LightingPreset.ripple, .keyFade] {
            let lighting = preset.lighting(keys: Key.ansi)
            let pulses = [LightingPulse(key: 4, time: 0), LightingPulse(key: 13, time: 0.4)]
            for index in 0...42 {
                let t = Double(index) / 25
                try keyboard.light(lighting.frame(keys: Key.ansi, elapsed: t, pulses: pulses, at: t))
                Thread.sleep(forTimeInterval: 0.04)
            }
            print("43 synthetic frames accepted for \(lighting.effect.rawValue)")
        }
    case ["lighting-test"]:
        let keyboard = try ApexHID()
        try keyboard.beginLighting()
        defer { try? keyboard.releaseLighting() }
        try keyboard.light(Lighting().frame(keys: Key.ansi, elapsed: 0))
        print("RGB frame accepted by macOS for \(keyboard.identity)")
        Thread.sleep(forTimeInterval: 2)
    default:
        if arguments.count == 2, arguments[0] == "agent-event", let agent = Agent(rawValue: arguments[1]) {
            // Hooks are pass-through. A missing app or inaccessible event directory must not block a turn.
            let data = FileHandle.standardInput.readDataToEndOfFile()
            if let event = try? AgentEvent.hook(agent: agent, payload: data) { try? event.save() }
        } else {
            print("Usage: apexctl probe | oled-test | oled-release | lighting-test | reactive-test | agent-event codex|claude")
        }
    }
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
