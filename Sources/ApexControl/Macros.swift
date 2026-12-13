import ApexKit
import AppKit
import Carbon
import SwiftUI

struct KeyMacro: Codable, Identifiable {
    struct Stroke: Codable, Identifiable {
        var id = UUID()
        let key: UInt16
        let flags: UInt64
        let label: String
        var delay: Int
    }

    let slot: Int
    var name: String
    var strokes: [Stroke]
    var id: Int { slot }
}

@MainActor
final class Macros: ObservableObject {
    @Published private(set) var entries: [KeyMacro] = []
    @Published private(set) var unavailable: Set<Int> = []
    @Published private(set) var issue: String?
    @Published private(set) var recording = false
    @Published var draft: [KeyMacro.Stroke] = []
    private var hotkeys: [Int: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private var monitor: Any?
    private var lastStroke: TimeInterval?
    private var playback: Task<Void, Never>?
    private let url = AppFiles.root.appendingPathComponent("macros.json")
    private let numberKeys: [UInt32] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    init() {
        if let data = try? Data(contentsOf: url) {
            var seen = Set<Int>()
            entries = ((try? JSONDecoder().decode([KeyMacro].self, from: data)) ?? [])
                .filter { (1...numberKeys.count).contains($0.slot) && seen.insert($0.slot).inserted }
        }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotkey = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkey)
            guard result == noErr, hotkey.signature == 0x41505843 else { return OSStatus(eventNotHandledErr) }
            let macros = Unmanaged<Macros>.fromOpaque(context).takeUnretainedValue()
            let slot = Int(hotkey.id)
            DispatchQueue.main.async { macros.play(slot: slot) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        registerShortcuts()
    }

    deinit {
        if let handler { RemoveEventHandler(handler) }
        for reference in hotkeys.values { UnregisterEventHotKey(reference) }
        if let monitor { NSEvent.removeMonitor(monitor) }
        playback?.cancel()
    }

    func startRecording() {
        guard !recording else { return }
        draft = []
        lastStroke = nil
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording else { return event }
            if event.keyCode == 53 { self.stopRecording(); return nil }
            guard !event.isARepeat, self.draft.count < 100 else { return nil }
            let flags = event.modifierFlags.intersection([.shift, .control, .option, .command])
            let delay = self.lastStroke.map { Int(min(5, max(0, event.timestamp - $0)) * 1000) } ?? 0
            self.lastStroke = event.timestamp
            let modifierLabel = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { flags.contains($0.0) }.map(\.1).joined()
            let character = event.charactersIgnoringModifiers ?? ""
            let label = character.unicodeScalars.allSatisfy { !CharacterSet.alphanumerics.contains($0) }
                ? "Key \(event.keyCode)" : character.uppercased()
            self.draft.append(.init(key: event.keyCode, flags: UInt64(flags.rawValue),
                                    label: modifierLabel + label, delay: delay))
            return nil
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    func load(slot: Int) -> String {
        let macro = entries.first { $0.slot == slot }
        draft = macro?.strokes ?? []
        return macro?.name ?? ""
    }

    func save(slot: Int, name: String) {
        guard (1...numberKeys.count).contains(slot), !draft.isEmpty else { return }
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        replace(slot: slot, with: KeyMacro(slot: slot, name: title.isEmpty ? "Macro \(slot)" : title, strokes: draft))
    }

    func remove(slot: Int) {
        replace(slot: slot, with: nil)
        if !entries.contains(where: { $0.slot == slot }) { draft = [] }
    }

    func requestPermission() {
        if !CGRequestPostEventAccess() {
            issue = "Allow Apex Control in System Settings → Privacy & Security → Accessibility."
        } else { issue = nil }
    }

    private func replace(slot: Int, with macro: KeyMacro?) {
        let revised = entries.filter { $0.slot != slot } + (macro.map { [$0] } ?? [])
        do {
            try AppFiles.prepare(AppFiles.root)
            try JSONEncoder().encode(revised).write(to: url, options: .atomic)
            entries = revised
            registerShortcuts()
            issue = nil
        } catch { issue = error.localizedDescription }
    }

    private func registerShortcuts() {
        for reference in hotkeys.values { UnregisterEventHotKey(reference) }
        hotkeys = [:]
        unavailable = []
        for entry in entries {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x41505843, id: UInt32(entry.slot))
            let status = RegisterEventHotKey(numberKeys[entry.slot - 1], UInt32(controlKey | optionKey),
                                             id, GetApplicationEventTarget(), 0, &reference)
            if status == noErr, let reference { hotkeys[entry.slot] = reference }
            else { unavailable.insert(entry.slot) }
        }
    }

    private func play(slot: Int) {
        guard !recording, playback == nil, let macro = entries.first(where: { $0.slot == slot }),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        guard CGPreflightPostEventAccess() else {
            issue = "Enable playback in Macros before using this shortcut."
            return
        }
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let target = app.processIdentifier
        // Strip any unexpected flag bits from a persisted file.
        let allowed = CGEventFlags.maskShift.rawValue | CGEventFlags.maskControl.rawValue |
                      CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskCommand.rawValue
        playback = Task {
            defer { playback = nil }
            for (index, stroke) in macro.strokes.prefix(100).enumerated() {
                let delay = index == 0 ? 0 : min(5_000, max(0, stroke.delay))
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == target,
                      let down = CGEvent(keyboardEventSource: source, virtualKey: stroke.key, keyDown: true),
                      let up = CGEvent(keyboardEventSource: source, virtualKey: stroke.key, keyDown: false) else { return }
                down.flags = CGEventFlags(rawValue: stroke.flags & allowed)
                up.flags = down.flags
                down.postToPid(target)
                up.postToPid(target)
            }
        }
    }
}

struct MacroControls: View {
    @ObservedObject var macros: Macros
    @State private var slot = 1
    @State private var name = ""
    @State private var deleting = false

    var body: some View {
        Card {
            Text("Mac shortcuts").font(.headline)
            Text("Record a sequence here, then press its shortcut in another app. Playback requires Accessibility permission.")
                .foregroundStyle(.secondary)
            SettingRow("Shortcut") {
                Picker("Shortcut", selection: $slot) {
                    ForEach(1...9, id: \.self) { index in
                        Text("⌃⌥\(index)" + (macros.entries.first { $0.slot == index }.map { "  \($0.name)" } ?? ""))
                            .tag(index)
                    }
                }.labelsHidden().frame(width: 220).disabled(macros.recording)
            }
            SettingRow("Name") {
                TextField("Macro name", text: $name).frame(width: 220).disabled(macros.recording)
            }
            if macros.unavailable.contains(slot) {
                Text("This shortcut is already in use. Choose another slot.").foregroundStyle(.orange)
            }
            if let issue = macros.issue { Text(issue).foregroundStyle(.orange) }
            Divider()
            HStack {
                Button(macros.recording ? "Stop Recording" : "Record Keystrokes") {
                    if macros.recording { macros.stopRecording() } else { macros.startRecording() }
                }
                Button("Enable Playback…") { macros.requestPermission() }.disabled(macros.recording)
                Spacer()
                Button("Delete…", role: .destructive) { deleting = true }
                    .disabled(macros.recording || !macros.entries.contains { $0.slot == slot })
                Button("Save Macro") { macros.save(slot: slot, name: name) }
                    .buttonStyle(.borderedProminent)
                    .disabled(macros.recording || macros.draft.isEmpty)
            }
            if macros.recording { Text("Recording. Press Esc to stop.").foregroundStyle(.orange) }
            ForEach($macros.draft) { $stroke in
                HStack {
                    Text(stroke.label).monospaced()
                    Spacer()
                    Stepper("\(stroke.delay) ms", value: $stroke.delay, in: 0...5000, step: 25)
                        .fixedSize()
                    Button {
                        let id = stroke.id
                        macros.draft.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "xmark.circle")
                    }.accessibilityLabel("Remove keystroke \(stroke.label)")
                }.disabled(macros.recording)
            }
        }
        .confirmationDialog("Delete this macro?", isPresented: $deleting) {
            Button("Delete Macro", role: .destructive) {
                macros.remove(slot: slot)
                name = macros.load(slot: slot)
            }
        }
        .onAppear { name = macros.load(slot: slot) }
        .onChange(of: slot) { name = macros.load(slot: slot) }
        .onDisappear { macros.stopRecording() }
    }
}
