import ApexKit
import AppKit
import Carbon
import Combine
import Foundation
import IOKit.hid

struct InputSource {
    let id: String
    let languages: [String]

    static var current: InputSource {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return InputSource(id: "", languages: [])
        }
        let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
            .map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? ""
        let languages = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages)
            .map { Unmanaged<CFArray>.fromOpaque($0).takeUnretainedValue() as? [String] ?? [] } ?? []
        return InputSource(id: id, languages: languages)
    }
}

@MainActor
final class Controller: ObservableObject {
    @Published var settings = Preferences.load() {
        didSet {
            do { try settings.save() } catch { notice = error.localizedDescription }
        }
    }
    @Published private(set) var frame = OLED()
    @Published private(set) var identity: String?
    @Published private(set) var connectionError: String?
    @Published private(set) var needsInputAccess = false
    @Published private(set) var language = "–"
    @Published private(set) var agentEvent: AgentEvent?
    @Published var notice: String?
    @Published var interfaces = 0
    @Published var frames = 0
    @Published var animatedFrames = 0
    @Published var ggRunning = false
    @Published var lightingDraft = Lighting()
    @Published private(set) var savedPresets: [SavedLightingPreset] = []
    @Published private(set) var lightingPulses: [LightingPulse] = []
    @Published private(set) var reactiveInputStatus: ReactiveInput.Status = .inactive
    @Published private(set) var usingKeyboardControls = false
    @Published private(set) var onboardConfiguration: OnboardConfiguration?
    @Published private(set) var onboardError: String?
    @Published private(set) var readingOnboard = false
    @Published private(set) var keyboardBindings: [UInt8: [UInt8]] = [:]
    @Published private(set) var keyboardBusy = false
    @Published private(set) var keyboardNotice: String?

    let macros = Macros()
    private let hardware = HardwareWriter()
    private lazy var reactiveInput = ReactiveInput { [weak self] key, time in
        if let self, self.typingEnabled, (4...56).contains(key) {
            self.pressCounts[Int(time), default: 0] += 1
        }
        self?.receiveLightingPulse(key: key, at: time, hardware: true)
    }
    private var track = ""
    private var lastLanguage = ""
    private var overlayUntil: TimeInterval = 0
    private let dashboard = Dashboard()
    private var pressCounts: [Int: Int] = [:]
    private var typingEnabled: Bool {
        guard settings.oledEnabled, !usingKeyboardControls else { return false }
        if settings.rotating { return settings.rotation?.contains(.typing) == true }
        return settings.display == .typing
    }
    @Published var focusStart: Date?
    private var previewingLighting = false
    private var hardwarePreview = LightingPreview()
    private var displayedSignature: [String] = []
    private var tokens: [AnyCancellable] = []
    @Published private var foregroundID: String?
    @Published private var appliedLightingProfile: UUID?
    private var inputs = InputSource.current

    var keys: [Key] { settings.iso ? Key.iso : Key.ansi }
    var profileID: UUID {
        settings.profiles.first { $0.id == settings.selectedProfile }?.id ?? settings.profiles[0].id
    }
    var profileIndex: Int { settings.profiles.firstIndex { $0.id == profileID } ?? 0 }
    private var linkedProfile: Profile? {
        guard let foregroundID else { return nil }
        return settings.profiles.first { $0.apps.contains(foregroundID) }
    }
    var activeProfile: Profile {
        settings.profiles.first { $0.id == appliedLightingProfile } ?? linkedProfile ?? settings.profiles[profileIndex]
    }
    var sourceOverride: String { settings.languageOverrides[inputs.id] ?? "" }
    var canOverride: Bool { !inputs.id.isEmpty }

    init() {
        lightingDraft = settings.profiles[profileIndex].lighting
        do { savedPresets = try SavedLightingPreset.load() }
        catch { notice = error.localizedDescription }
        foregroundID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let id = app?.bundleIdentifier
                guard let self, let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      id != self.foregroundID else { return }
                self.foregroundID = id
                self.appliedLightingProfile = nil
            }.store(in: &tokens)
        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.reactiveInput.stop(); self?.hardware.reset() }.store(in: &tokens)
        DistributedNotificationCenter.default()
            .publisher(for: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &tokens)
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            DistributedNotificationCenter.default().publisher(for: Notification.Name(name))
                .receive(on: RunLoop.main)
                .sink { [weak self] notification in
                    guard let self, self.settings.oledEnabled, !self.usingKeyboardControls,
                          (self.settings.rotating ? self.settings.rotation?.contains(.music) == true : self.settings.display == .music),
                          let info = notification.userInfo else { return }
                    self.track = info["Player State"] as? String == "Playing" ?
                        String((info["Name"] as? String ?? "").prefix(80)) : ""
                }.store(in: &tokens)
        }
        Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.refresh() }.store(in: &tokens)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                self?.reactiveInput.stop()
                self?.hardware.shutdown()
            }.store(in: &tokens)
        refresh()
        if CommandLine.arguments.contains("--diagnose-lighting") {
            diagnoseLighting()
        }
    }

    /// Opt-in, bounded diagnostics. Never print key usages, profile names or typed text.
    private func diagnoseLighting() {
        for delay in [1, 4, 8, 15, 30, 60, 90, 120] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delay)) { [weak self] in
                guard let self else { return }
                let line = "USB=\(self.identity != nil) input=\(self.reactiveInputStatus) " +
                    "interfaces=\(self.interfaces) writes=\(self.frames) pulseFrames=\(self.animatedFrames)\n"
                FileHandle.standardOutput.write(Data(line.utf8))
                if delay == 1, self.settings.lightingEnabled, self.activeProfile.lighting.effect.reactive {
                    self.hardware.lightKey(4)
                }
            }
        }
    }

    func requestInputAccess() {
        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        notice = "In System Settings, open Privacy & Security → Input Monitoring and enable Apex Control. Reopen the app if macOS asks."
    }

    func setOverride(_ value: String) {
        guard canOverride else { return }
        settings.languageOverrides[inputs.id] = value.isEmpty ? nil : String(value.prefix(4))
    }

    func select(_ id: UUID) {
        settings.selectedProfile = id
        lightingDraft = settings.profiles[profileIndex].lighting
    }

    func addProfile() {
        var profile = Profile()
        profile.name = "Profile \(settings.profiles.count + 1)"
        settings.profiles.append(profile)
        select(profile.id)
    }

    func removeProfile() {
        guard settings.profiles.count > 1 else { return }
        let index = profileIndex
        settings.profiles.remove(at: index)
        select(settings.profiles[min(index, settings.profiles.count - 1)].id)
    }

    func saveLightingPreset(name: String) {
        guard let preset = SavedLightingPreset(name: name, lighting: lightingDraft) else { return }
        persistPresets(savedPresets + [preset])
    }

    func removeLightingPreset(_ id: UUID) {
        persistPresets(savedPresets.filter { $0.id != id })
    }

    private func persistPresets(_ presets: [SavedLightingPreset]) {
        do {
            try SavedLightingPreset.save(presets)
            savedPresets = presets
        } catch { notice = error.localizedDescription }
    }

    func setLightingPreview(_ showing: Bool) {
        previewingLighting = showing
        if !showing {
            lightingPulses = []
            hardwarePreview = LightingPreview()
        }
        updateReactiveInput()
    }

    func previewLightingKey(_ key: UInt8) {
        let now = ProcessInfo.processInfo.systemUptime
        let live = settings.lightingEnabled && !usingKeyboardControls && identity != nil
        if live {
            hardwarePreview.click(lightingDraft, at: now)
            // Queue the draft before its first pulse. Polls keep the same design
            // until the last click expires, then restore the active profile.
            refresh()
        }
        receiveLightingPulse(key: key, at: now, hardware: live)
    }

    func testReactiveLighting() {
        guard !usingKeyboardControls, identity != nil, lightingDraft.effect.reactive else { return }
        applyLighting()
        receiveLightingPulse(key: 4, at: ProcessInfo.processInfo.systemUptime, hardware: true)
    }

    func enableReactiveInput() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        updateReactiveInput()
        if reactiveInputStatus == .needsPermission {
            notice = "Enable Apex Control in System Settings → Privacy & Security → Input Monitoring, then reopen it if macOS asks."
        }
    }

    private func receiveLightingPulse(key: UInt8, at time: TimeInterval, hardware sendToHardware: Bool) {
        let pulse = LightingPulse(key: key, time: time)
        if previewingLighting && lightingDraft.effect.reactive {
            var active = lightingPulses.filter { time - $0.time < lightingDraft.lifetime }
            active.append(pulse)
            lightingPulses = Array(active.suffix(24))
        }
        if sendToHardware { hardware.lightKey(key) }
    }

    private func updateReactiveInput() {
        let active = !usingKeyboardControls &&
            (typingEnabled || previewingLighting && lightingDraft.effect.reactive ||
             settings.lightingEnabled && activeProfile.lighting.effect.reactive)
        let status: ReactiveInput.Status
        if active { status = reactiveInput.start() }
        else {
            reactiveInput.stop()
            status = .inactive
        }
        let count = reactiveInput.interfaceCount
        if count != interfaces { interfaces = count }
        let conflict = active && !NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.steelseries.SteelSeries-GG").isEmpty
        if conflict != ggRunning { ggRunning = conflict }
        if status != reactiveInputStatus { reactiveInputStatus = status }
    }

    func applyLighting() {
        guard !usingKeyboardControls else { return }
        let index = profileIndex
        var updated = settings
        updated.profiles[index].lighting = lightingDraft
        updated.lightingEnabled = true
        if let linkedProfile, linkedProfile.id != updated.profiles[index].id {
            appliedLightingProfile = updated.profiles[index].id
        } else {
            appliedLightingProfile = nil
        }
        hardwarePreview = LightingPreview()
        settings = updated
        refresh(restoreOverrides: true)
    }

    func selectDisplay(_ mode: Preferences.Display) {
        settings.selectDisplay(mode)
        overlayUntil = 0
        refresh()
    }

    func importImage(_ url: URL) {
        do {
            var updated = settings
            try updated.importImage(at: url)
            settings = updated
            overlayUntil = 0
            refresh()
        } catch { notice = "Couldn't load the OLED image. " + error.localizedDescription }
    }

    func importProfile(_ url: URL) {
        do {
            let profile = try Profile.decode(Data(contentsOf: url))
            settings.profiles.append(profile)
            select(profile.id)
        } catch { notice = error.localizedDescription }
    }

    func exportProfile(_ url: URL) {
        do { try settings.profiles[profileIndex].encode().write(to: url, options: .atomic) }
        catch { notice = error.localizedDescription }
    }

    func setHook(_ agent: Agent, install: Bool) {
        let cli = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/apexctl")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            notice = "Open the packaged Apex Control app to set up hooks."
            return
        }
        do {
            try HookSetup.apply(agent, cli: cli, install: install)
            if !install { notice = "\(agent.name) hook removed." }
            else if agent == .codex { notice = "Codex hook installed. Review and trust it in Codex Hooks settings or run /hooks in the CLI." }
            else { notice = "Claude Code hook installed. Reload Claude Code to activate it." }
        } catch { notice = "\(agent.name): \(error.localizedDescription)" }
    }

    func setActuation(level: Int, overrides: [UInt8: Int] = [:]) {
        sendKeyboardSetting { try $0.setActuation(level: level, overrides: overrides) }
    }

    func setRapidTrigger(_ enabled: Bool, overrides: [UInt8: Bool] = [:]) {
        sendKeyboardSetting { try $0.setRapidTrigger(enabled, overrides: overrides) }
    }

    func setSensitivity(_ level: Int) {
        sendKeyboardSetting { try $0.setSensitivity(level) }
    }

    func setRapidTap(_ enabled: Bool) {
        sendKeyboardSetting { try $0.setRapidTap(enabled) }
    }

    private func sendKeyboardSetting(_ operation: @escaping (ApexHID) throws -> Void) {
        guard !usingKeyboardControls, !keyboardBusy else { return }
        keyboardBusy = true
        keyboardNotice = nil
        hardware.withDevice(operation) { [weak self] result in
            self?.keyboardBusy = false
            switch result {
            case .success: self?.keyboardNotice = "Sent to the keyboard. Test the setting before relying on it."
            case .failure(let error): self?.keyboardNotice = error.localizedDescription
            }
        }
    }

    func readKeyboardBindings() {
        performBindingOperation { try $0.readBindings() }
    }

    func remapKey(_ source: UInt8, to target: UInt8) {
        guard let current = keyboardBindings[source] else { return }
        performBindingOperation { try $0.remapKey(source, target: target, expected: current) }
    }

    private func performBindingOperation(_ operation: @escaping (ApexHID) throws -> [UInt8: [UInt8]]) {
        guard !usingKeyboardControls, !keyboardBusy else { return }
        keyboardBusy = true
        keyboardNotice = nil
        hardware.withDevice(operation) { [weak self] result in
            self?.keyboardBusy = false
            switch result {
            case .success(let bindings):
                self?.keyboardBindings = bindings
                self?.keyboardNotice = "Base-layer bindings read back from the keyboard."
            case .failure(let error):
                self?.keyboardBindings = [:]
                self?.keyboardNotice = error.localizedDescription
            }
        }
    }

    func readOnboardConfiguration(slot: Int) {
        guard !usingKeyboardControls else { return }
        onboardConfiguration = nil
        onboardError = nil
        readingOnboard = true
        hardware.readConfiguration(slot: slot) { [weak self] result in
            guard let self else { return }
            self.readingOnboard = false
            switch result {
            case .success(let configuration): self.onboardConfiguration = configuration
            case .failure(let error): self.onboardError = error.localizedDescription
            }
        }
    }

    func toggleKeyboardControls() {
        usingKeyboardControls.toggle()
        refresh(restoreOverrides: !usingKeyboardControls)
    }

    func restoreDashboard() {
        usingKeyboardControls = false
        if !settings.oledEnabled { settings.oledEnabled = true }
        refresh(restoreOverrides: true)
    }

    private func refresh(restoreOverrides: Bool = false) {
        // Poll too, in case a source switches during wake without delivering the notification.
        inputs = .current
        let label = InputLanguage.label(languages: inputs.languages, overrides: settings.languageOverrides, sourceID: inputs.id)
        let formatted = label == "EN" && settings.showEqualSign ? "EN=" : label
        if formatted != language { language = formatted }
        let now = ProcessInfo.processInfo.systemUptime
        if language != lastLanguage {
            if !lastLanguage.isEmpty && settings.overlays == true { overlayUntil = now + 2 }
            lastLanguage = language
        }
        let display: Preferences.Display = now < overlayUntil ? .agent : settings.widget(at: now)
        let event = display == .agent ? AgentEvent.current() : nil
        if event != agentEvent { agentEvent = event }
        if typingEnabled { pressCounts = pressCounts.filter { Int(now) - $0.key < 60 } }
        else { pressCounts.removeAll() }
        var left = language
        let right: String
        switch display {
        case .music:
            left = "♫"
            let loop = Array(track + "   " + track)
            let start = Int(now * 2) % (track.count + 3)
            right = track.isEmpty ? "Idle" : track.count <= 12 ? track : String(loop.dropFirst(start).prefix(12))
        case .agent:
            right = (event?.status ?? .idle).rawValue.uppercased()
        case .text: right = settings.text
        case .clock: right = Date().formatted(date: .omitted, time: .shortened)
        case .date: right = Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .profile: right = String(activeProfile.name.prefix(14))
        case .battery, .system:
            left = display == .battery ? "BAT" : "C/M"
            right = dashboard.sample(display, second: Int(now))
        case .typing:
            left = "WPM"
            right = reactiveInputStatus == .needsPermission ? "Allow" : String(pressCounts.values.reduce(0,+) / 5)
        case .focus:
            let elapsed = max(0, Int(-(focusStart ?? Date()).timeIntervalSinceNow))
            let remaining = max(0, (elapsed < 1500 ? 1500 : 1800) - elapsed)
            left = elapsed < 1500 ? "GO" : "REST"
            right = elapsed >= 1800 ? "DONE" : String(format: "%02d:%02d", remaining / 60, remaining % 60)
        case .image, .orbit: right = ""
        }
        let signature = [left, right, display.rawValue]
        let nextFrame: OLED
        if display == .orbit {
            nextFrame = .wave(at: now)
        } else if display == .image {
            if let frames = settings.animation, !frames.isEmpty {
                nextFrame = OLED(bytes: frames[Int(now * 4) % frames.count]) ?? OLED()
            } else { nextFrame = settings.image.flatMap(OLED.init(bytes:)) ?? OLED() }
        } else if signature != displayedSignature {
            nextFrame = .dashboard(language: left, right: right)
        } else {
            nextFrame = frame
        }
        displayedSignature = signature
        if nextFrame != frame { frame = nextFrame }
        updateReactiveInput()
        let blank = settings.idleBlank == true &&
            min(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)) > 300
        let lighting = hardwarePreview.resolve(
            applied: settings.lightingEnabled && !usingKeyboardControls ? activeProfile.lighting : nil, at: now)
        hardware.update(oled: settings.oledEnabled && !usingKeyboardControls ? (blank ? OLED() : frame) : nil,
                        lighting: lighting,
                        keys: keys, keyboardControls: usingKeyboardControls,
                        restoreOverrides: restoreOverrides) { [weak self] result in
            if self?.animatedFrames != result.animatedFrames { self?.animatedFrames = result.animatedFrames }
            if self?.frames != result.frames { self?.frames = result.frames }
            if result.identity != self?.identity {
                self?.identity = result.identity
                if result.identity == nil { self?.keyboardBindings = [:] }
            }
            if result.error != self?.connectionError { self?.connectionError = result.error }
            if result.needsInputAccess != self?.needsInputAccess {
                self?.needsInputAccess = result.needsInputAccess
            }
        }
    }
}
