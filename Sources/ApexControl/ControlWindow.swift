import ApexKit
import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

private let ink = Color(red: 0.055, green: 0.060, blue: 0.070)
private let sidebar = Color(red: 0.075, green: 0.081, blue: 0.093)
private let surface = Color(red: 0.100, green: 0.108, blue: 0.125)
private let line = Color.white.opacity(0.10)
private let muted = Color(red: 0.62, green: 0.66, blue: 0.73)
private let accent = Color(red: 0.54, green: 0.72, blue: 1.0)

struct ControlWindow: View {
    enum Page: String, CaseIterable {
        case oled = "OLED", lighting = "Lighting", keyboard = "Keyboard", profiles = "Profiles", macros = "Macros", integrations = "Integrations"
        var icon: String {
            switch self {
            case .oled: return "rectangle.on.rectangle"
            case .lighting: return "lightbulb"
            case .keyboard: return "keyboard.badge.ellipsis"
            case .profiles: return "square.stack"
            case .macros: return "command"
            case .integrations: return "point.3.connected.trianglepath.dotted"
            }
        }
    }

    @ObservedObject var model: Controller
    @State private var page: Page = .oled

    var body: some View {
        HStack(spacing: 0) {
            navigation
            Rectangle().fill(line).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text(page.rawValue).font(.system(size: 33, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        if page == .oled {
                            Toggle("Live display", isOn: $model.settings.oledEnabled).toggleStyle(.switch)
                                .disabled(model.usingKeyboardControls)
                        }
                        if page == .lighting {
                            Button("Use Onboard Lighting") { model.settings.lightingEnabled = false }
                                .disabled(!model.settings.lightingEnabled)
                            Button("Apply Lighting") { model.applyLighting() }.buttonStyle(.borderedProminent)
                                .disabled(model.usingKeyboardControls)
                        }
                    }
                    switch page {
                    case .oled: OLEDControls(model: model)
                    case .lighting: LightingControls(model: model)
                    case .keyboard: KeyboardControls(model: model)
                    case .profiles:
                        OnboardControls(model: model)
                        ProfileControls(model: model)
                    case .macros: MacroControls(macros: model.macros)
                    case .integrations: IntegrationControls(model: model)
                    }
                }
                .frame(maxWidth: page == .lighting ? 1080 : 890, alignment: .leading)
                .padding(30)
                .frame(maxWidth: .infinity)
            }
            .background(ink)
        }
        .tint(accent)
        .alert("Apex Control", isPresented: Binding(get: { model.notice != nil },
                                                     set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: {
            Text(model.notice ?? "")
        }
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image(systemName: "keyboard")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 33, height: 33)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Apex Control").font(.system(size: 15, weight: .semibold))
                    Text("Pro TKL Gen 3").font(.system(size: 11)).foregroundStyle(muted)
                }
            }
            .padding(.bottom, 25)
            ForEach(Page.allCases, id: \.self) { item in
                Button {
                    page = item
                } label: {
                    Label(item.rawValue, systemImage: item.icon)
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: 13, weight: page == item ? .semibold : .regular))
                        .foregroundStyle(page == item ? Color.white : muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(page == item ? surface : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer()
            Rectangle().fill(line).frame(height: 1).padding(.bottom, 7)
            HStack(spacing: 7) {
                Circle().fill(model.usingKeyboardControls ? muted : model.identity == nil ? .orange : .green)
                    .frame(width: 6, height: 6)
                Text(model.usingKeyboardControls ? "Keyboard in control" :
                        model.identity == nil ? "Keyboard offline" : "USB connected")
                    .font(.system(size: 12, weight: .medium))
            }
            Text(model.usingKeyboardControls
                 ? model.connectionError ?? "USB control paused"
                 : model.identity ?? model.connectionError ?? "Checking USB…")
                .font(.system(size: 10)).foregroundStyle(muted)
                .fixedSize(horizontal: false, vertical: true)
            if model.needsInputAccess {
                Button("Allow Keyboard Access…") { model.requestInputAccess() }
                    .font(.system(size: 11))
            }
        }
        .padding(17)
        .frame(width: 185)
        .background(sidebar)
    }
}

private struct OLEDControls: View {
    @ObservedObject var model: Controller

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Card {
                HStack {
                    Label("Display preview", systemImage: "rectangle")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("128 × 40").font(.system(size: 11, design: .monospaced)).foregroundStyle(muted)
                }
                OLEDPreview(frame: model.frame)
                    .frame(width: 320, height: 100)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(.black, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.11)))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }

            Card {
                SettingRow("Keyboard controls", detail: model.usingKeyboardControls
                           ? "Tap the button under the wheel to back out of each menu level, then resume."
                           : "Pause the dashboard and app lighting while using the onboard menu.") {
                    Button(model.usingKeyboardControls ? "Resume Apex Control" : "Use Keyboard Controls") {
                        model.toggleKeyboardControls()
                    }
                    Button("Restore Dashboard") { model.restoreDashboard() }
                        .help("Exit the onboard menu with the keyboard button first.")
                }
                Divider()
                SettingRow("Display mode") {
                    Picker("Display mode", selection: Binding(
                        get: { model.settings.display }, set: model.selectDisplay)) {
                        ForEach(Preferences.Display.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width: 180)
                }
                SettingRow("OLED image", detail: imageHint) {
                    Button("Choose Image…") { chooseImage() }
                    if model.settings.image != nil && (model.settings.display != .image || model.settings.rotating) {
                        Button("Show Image") { model.selectDisplay(.image) }
                    }
                }
                if model.settings.display == .focus {
                    SettingRow("25 min focus · 5 min break") {
                        Button(model.focusStart == nil ? "Start" : "Restart") { model.focusStart = Date() }
                        Button("Reset") { model.focusStart = nil }
                    }
                }
                if model.settings.display == .typing || model.settings.rotation?.contains(.typing) == true {
                    SettingRow("Estimated WPM", detail: "Counts Apex typing keys over the last minute in memory. Requires Input Monitoring.") {
                        Button("Enable Input…") { model.enableReactiveInput() }
                    }
                }
                if model.settings.display == .music {
                    Text("Shows track changes broadcast by Spotify or Music. Start a new track to refresh.").foregroundStyle(muted)
                }
                Toggle("Show language and agent status for 2 seconds after layout changes", isOn: Binding(
                    get: { model.settings.overlays ?? false }, set: { model.settings.overlays = $0 }))
                Toggle("Blank after 5 minutes without typing or pointer movement", isOn: Binding(
                    get: { model.settings.idleBlank ?? false }, set: { model.settings.idleBlank = $0 }))
                rotation
                if model.settings.display != .image {
                    Divider()
                    SettingRow("Input language", detail: "Follows the active macOS input source.") {
                        Text(model.language).font(.system(.body, design: .monospaced))
                            .foregroundStyle(accent)
                    }
                    Divider()
                    SettingRow("Label for this input source") {
                        TextField("Automatic", text: Binding(get: { model.sourceOverride }, set: model.setOverride))
                            .frame(width: 110).disabled(!model.canOverride)
                            .accessibilityLabel("Label for this input source")
                    }
                    SettingRow("Show English as EN=") {
                        Toggle("Show English as EN=", isOn: $model.settings.showEqualSign).labelsHidden()
                    }
                    if model.settings.display == .text {
                        Divider()
                        SettingRow("Right side") {
                            TextField("Right side", text: Binding(
                                get: { model.settings.text },
                                set: { model.settings.text = String($0.prefix(32)) }
                            )).frame(width: 180)
                        }
                    }
                    if model.settings.display == .agent {
                        Divider()
                        SettingRow("Agent") {
                            Text(model.agentEvent?.agent.name ?? "Idle").foregroundStyle(muted)
                        }
                    }
                }
            }
        }
    }

    private var imageHint: String {
        if model.usingKeyboardControls { return "Resume Apex Control to show the image on the keyboard." }
        if !model.settings.oledEnabled { return "Turn on Live display to show the image on the keyboard." }
        if model.settings.rotating { return "Choosing an image pauses rotation and keeps your widget list." }
        return "Images fit the 128 × 40 monochrome display."
    }

    private var rotation: some View {
        let widgets = model.settings.rotation ?? []
        let label = model.settings.rotating ? "Rotation active" : "Rotation paused"
        return DisclosureGroup(widgets.isEmpty ? "Rotate widgets" : "\(label) · \(widgets.count) selected") {
            VStack(alignment: .leading) {
                if !widgets.isEmpty {
                    Button(model.settings.rotating ? "Pause Rotation" : "Resume Rotation") {
                        model.settings.rotationPaused = model.settings.rotating
                    }
                }
                Text("Choosing a fixed display mode pauses rotation.").foregroundStyle(muted)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)]) {
                    ForEach(Preferences.Display.allCases, id: \.self) { widget in
                        Toggle(widget.rawValue, isOn: Binding(get: { widgets.contains(widget) }, set: { on in
                            if widgets.isEmpty { model.settings.rotationPaused = false }
                            model.settings.rotation = on ? widgets + [widget] : widgets.filter { $0 != widget }
                        }))
                    }
                }
                Stepper("Switch every \(model.settings.interval ?? 10) seconds", value: Binding(
                    get: { model.settings.interval ?? 10 }, set: { model.settings.interval = $0 }), in: 3...60)
            }.padding(.top, 8)
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { model.importImage(url) }
    }
}

private struct OLEDPreview: View {
    let frame: OLED

    var body: some View {
        Canvas { context, size in
            let scale = floor(min(size.width / 128, size.height / 40))
            let inset = CGPoint(x: (size.width - scale * 128) / 2, y: (size.height - scale * 40) / 2)
            var dots = Path()
            for y in 0..<40 {
                for x in 0..<128 where frame[x, y] {
                    dots.addRect(CGRect(x: inset.x + CGFloat(x) * scale, y: inset.y + CGFloat(y) * scale,
                                        width: scale, height: scale))
                }
            }
            context.fill(dots, with: .color(Color(red: 0.85, green: 0.92, blue: 1)))
        }
        .accessibilityLabel("Monochrome OLED preview")
    }
}

private struct LightingControls: View {
    @ObservedObject var model: Controller
    @State private var selectedKey: UInt8?
    @State private var swatch = Color(red: 0.4, green: 0.66, blue: 1)
    @State private var preset: LightingPreset?
    @State private var savePreset = false
    @State private var previous: Lighting?
    @State private var presetName = ""
    @State private var removePreset: SavedLightingPreset?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                HStack {
                    Text("Presets").font(.system(size: 13, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Menu("Share") {
                        Button("Import Design…") { transferDesign(importing: true) }
                        Button("Export Design…") { transferDesign(importing: false) }
                    }.fixedSize()
                    Button("Save Preset…") { presetName = ""; savePreset = true }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104))]) {
                    ForEach(orderedPresets) { item in
                        Button {
                            model.lightingDraft = item.lighting(keys: model.keys)
                            selectedKey = nil
                            preset = item
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 3) {
                                    ForEach(item.swatches, id: \.self) { value in
                                        Capsule().fill(color(value)).frame(width: 12, height: 4)
                                    }
                                }
                                Text((isFavorite(item) ? "★ " : "") + item.rawValue).font(.system(size: 12, weight: .medium))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(ink, in: RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(
                                preset == item && model.lightingDraft == item.lighting(keys: model.keys) ? accent : line
                            ))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(isFavorite(item) ? "Remove Favorite" : "Add Favorite") {
                                var set = model.settings.favorites ?? []
                                if isFavorite(item) { set.remove(item.rawValue) } else { set.insert(item.rawValue) }
                                model.settings.favorites = set
                            }
                        }
                        .help("Preview \(item.rawValue)")
                    }
                }
                if !model.savedPresets.isEmpty {
                    Divider()
                    SettingRow("Saved presets") {
                        Menu("Load Preset") {
                            ForEach(model.savedPresets) { saved in
                                Button(saved.name) {
                                    preset = nil
                                    selectedKey = nil
                                    model.lightingDraft = saved.lighting
                                }
                            }
                        }.fixedSize()
                        Menu("Delete Preset") {
                            ForEach(model.savedPresets) { saved in
                                Button(saved.name, role: .destructive) { removePreset = saved }
                            }
                        }.fixedSize()
                    }
                }
            }
            editor
        }
        .onChange(of: model.lightingDraft) { old, _ in previous = old }
        .onChange(of: model.profileIndex) { previous = nil }
        .onAppear { model.setLightingPreview(true) }
        .onDisappear { model.setLightingPreview(false) }
        .alert("Save Lighting Preset", isPresented: $savePreset) {
            TextField("Preset name", text: $presetName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.saveLightingPreset(name: presetName) }
                .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Delete saved preset?", isPresented: Binding(
            get: { removePreset != nil }, set: { if !$0 { removePreset = nil } }
        ), presenting: removePreset) { saved in
            Button("Delete " + saved.name, role: .destructive) {
                model.removeLightingPreset(saved.id)
                removePreset = nil
            }
        }
    }

    private func transferDesign(importing: Bool) {
        do {
            if importing {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                var design = try JSONDecoder().decode(Lighting.self, from: Data(contentsOf: url))
                design.brightness = min(1, max(0, design.brightness))
                model.lightingDraft = design
                preset = nil
            } else {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "Lighting.json"
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try JSONEncoder().encode(model.lightingDraft).write(to: url, options: .atomic)
            }
        } catch { model.notice = error.localizedDescription }
    }

    private func isFavorite(_ preset: LightingPreset) -> Bool {
        model.settings.favorites?.contains(preset.rawValue) == true
    }

    private var orderedPresets: [LightingPreset] {
        LightingPreset.allCases.sorted { isFavorite($0) && !isFavorite($1) }
    }

    private func adjustment(_ name: String, _ path: WritableKeyPath<Lighting, Double?>,
                            _ fallback: Double, _ range: ClosedRange<Double>) -> some View {
        let binding = Binding(get: { model.lightingDraft[keyPath: path] ?? fallback },
                              set: { model.lightingDraft[keyPath: path] = $0 })
        return HStack {
            Text(name).frame(width: 110, alignment: .leading)
            Slider(value: binding, in: range)
            Text(String(format: "%.2f", binding.wrappedValue)).monospacedDigit()
        }
    }

    private var editor: some View {
        Card {
            HStack {
                let saved = model.settings.profiles[model.profileIndex]
                Text(saved.name).bold()
                if saved.lighting != model.lightingDraft { Text("Unsaved edits").foregroundStyle(.orange) }
                Spacer()
                Button("Undo") { if let previous { model.lightingDraft = previous } }.disabled(previous == nil)
                Button("Reset") { model.lightingDraft = saved.lighting }
            }
            LabeledContent("Active lighting", value: activeLighting)
            if model.lightingDraft.effect.reactive {
                Text(model.settings.lightingEnabled && !model.usingKeyboardControls && model.identity != nil
                     ? "Click a key to test on the keyboard. Apply to keep the effect for typing."
                     : "Preview only. Enable app lighting and connect the keyboard to test the LEDs.")
                    .foregroundStyle(muted)
                if model.ggRunning {
                    Label("SteelSeries GG is running. If the LEDs stay still, quit GG and apply again.",
                          systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                HStack {
                    Button("Apply & Test on Keyboard") { model.testReactiveLighting() }
                        .disabled(model.usingKeyboardControls || model.identity == nil)
                    Spacer()
                    Text("\(model.interfaces) inputs · \(model.animatedFrames) pulse frames · \(model.frames) writes")
                        .foregroundStyle(muted).monospacedDigit()
                }
                SettingRow("Reactive input", detail: reactiveInputDetail) {
                    if model.reactiveInputStatus == .needsPermission {
                        Button("Enable Keyboard Input…") { model.enableReactiveInput() }
                    }
                }
            }
            HStack {
                Picker("Effect", selection: $model.lightingDraft.effect) {
                    ForEach(Lighting.Effect.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(width: 220)
                Spacer()
                Picker("Layout", selection: $model.settings.iso) {
                    Text("ANSI").tag(false)
                    Text("ISO").tag(true)
                }.frame(width: 135)
            }
            TimelineView(.animation(minimumInterval: 0.04, paused: !model.lightingDraft.effect.animated)) { timeline in
                keyboard(colors: model.lightingDraft.frame(keys: model.keys,
                    elapsed: timeline.date.timeIntervalSinceReferenceDate, pulses: model.lightingPulses,
                    at: ProcessInfo.processInfo.systemUptime))
            }
            .padding(.vertical, 12)
            HStack(spacing: 16) {
                ColorPicker("Base color", selection: Binding(get: { color(model.lightingDraft.color) },
                                                               set: { model.lightingDraft.color = rgb($0) }),
                            supportsOpacity: false).fixedSize()
                Slider(value: $model.lightingDraft.brightness, in: 0...1) { Text("Brightness") }
                Text(model.lightingDraft.brightness, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(muted).frame(width: 44, alignment: .trailing)
            }
            if model.lightingDraft.effect.reactive {
                Divider()
                adjustment("Background", \.background, 0.08, 0...0.8)
                adjustment("Fade (sec)", \.duration, 1.2, 0.3...4)
                if model.lightingDraft.effect == .ripple { adjustment("Ring width", \.width, 1.7, 0.5...4) }
            }
            if model.lightingDraft.effect.animated && model.lightingDraft.effect != .keyFade {
                adjustment("Speed", \.speed, 1, 0.25...3)
            }
            if model.lightingDraft.effect == .perKey {
                Divider()
                HStack {
                    ColorPicker("Paint", selection: $swatch, supportsOpacity: false).fixedSize()
                    Text(model.keys.first { $0.id == selectedKey }?.label ?? "Select a key to paint it")
                        .foregroundStyle(muted)
                    Spacer()
                    Button("Erase Key") {
                        if let selectedKey { model.lightingDraft.paint.removeValue(forKey: selectedKey) }
                    }.disabled(selectedKey == nil)
                }
            }
        }
    }

    private var activeLighting: String {
        if model.usingKeyboardControls { return "Paused" }
        if !model.settings.lightingEnabled { return "Onboard" }
        let effect = model.activeProfile.lighting.effect.rawValue
        return model.identity == nil ? "\(effect) (keyboard offline)" : effect
    }

    private var reactiveInputDetail: String {
        switch model.reactiveInputStatus {
        case .inactive: return "Click a preview key to try the effect."
        case .needsPermission: return "Enable Input Monitoring to react to physical keypresses."
        case .unavailable: return "Couldn’t open Apex keyboard input."
        case .waitingForKeys: return "Waiting for a physical keypress from the Apex."
        case .receivingKeys: return "Receiving physical keypresses from the Apex."
        }
    }

    private func keyboard(colors: [UInt8: RGB]) -> some View {
        GeometryReader { layout in
            let unit = min(layout.size.width / 18.5, layout.size.height / 6.5)
            ZStack(alignment: .topLeading) {
                ForEach(model.keys) { key in
                    let fill = color(colors[key.id] ?? RGB(0, 0, 0))
                    let selected = selectedKey == key.id && model.lightingDraft.effect == .perKey
                    Button {
                        if model.lightingDraft.effect.reactive {
                            model.previewLightingKey(key.id)
                            return
                        }
                        guard model.lightingDraft.effect == .perKey else { return }
                        selectedKey = key.id
                        model.lightingDraft.paint[key.id] = rgb(swatch)
                    } label: {
                        Text(key.label).font(.system(size: max(8, unit * 0.28), weight: .medium))
                            .frame(width: unit * key.width - 3, height: unit - 3)
                            .background(fill.opacity(model.lightingDraft.effect.reactive ? 0.9 : 0.45), in: RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(fill.opacity(selected ? 1 : 0.65)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: unit * key.x, y: unit * key.y)
                    .accessibilityLabel((model.lightingDraft.effect.reactive ? "Preview " : "Paint ") + key.label)
                    .disabled(model.lightingDraft.effect != .perKey && !model.lightingDraft.effect.reactive)
                }
            }
            .frame(width: unit * 18.5, height: unit * 6.5, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(18.5 / 6.5, contentMode: .fit)
        .padding(10)
        .background(ink, in: RoundedRectangle(cornerRadius: 7))
    }

    private func color(_ rgb: RGB) -> Color {
        Color(red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
    }

    private func rgb(_ color: Color) -> RGB {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return RGB(0, 0, 0) }
        func byte(_ channel: CGFloat) -> UInt8 { UInt8((255 * min(1, max(0, channel))).rounded()) }
        return RGB(byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }
}

private struct OnboardControls: View {
    @ObservedObject var model: Controller
    @State private var slot = 0

    var body: some View {
        Card {
            SettingRow("Onboard configurations", detail: "Read and back up one of the keyboard’s five configuration slots.") {
                Picker("Onboard slot", selection: $slot) {
                    ForEach(OnboardConfiguration.slots, id: \.self) { Text("Slot \($0 + 1)").tag($0) }
                }.labelsHidden().frame(width: 90).disabled(model.readingOnboard)
                Button(model.readingOnboard ? "Reading…" : "Read Slot") { model.readOnboardConfiguration(slot: slot) }
                    .disabled(model.usingKeyboardControls || model.identity == nil || model.readingOnboard)
            }
            if let error = model.onboardError { Text(error).foregroundStyle(.orange) }
            if let configuration = model.onboardConfiguration, configuration.id == slot {
                SettingRow(configuration.name, detail: "Checksum verified") {
                    Button("Export Backup…") { export(configuration) }
                }
            }
            Divider()
            SettingRow("Switch on keyboard", detail: "Pause USB control, then use the keyboard’s Config menu to load a slot.") {
                Button(model.usingKeyboardControls ? "Resume Apex Control" : "Use Keyboard Controls") {
                    model.toggleKeyboardControls()
                }
            }
        }
    }

    private func export(_ configuration: OnboardConfiguration) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "apex-slot-\(configuration.id + 1).bin"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try configuration.bytes.write(to: url, options: .atomic) }
        catch { model.notice = error.localizedDescription }
    }
}

private struct ProfileControls: View {
    @ObservedObject var model: Controller
    @State private var deleting = false

    var body: some View {
        Card {
            Text("Mac lighting profiles").font(.headline)
            SettingRow("Editing profile") {
                Picker("Editing profile", selection: Binding(get: { model.profileID }, set: model.select)) {
                    ForEach(model.settings.profiles) { Text($0.name).tag($0.id) }
                }.labelsHidden().frame(width: 180)
                Button { model.addProfile() } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add profile")
            }
            Divider()
            SettingRow("Profile name") {
                TextField("Profile name", text: Binding(
                    get: { model.settings.profiles[model.profileIndex].name },
                    set: { model.settings.profiles[model.profileIndex].name = String($0.prefix(60)) }
                )).frame(width: 180)
            }
            Divider()
            SettingRow("Automatic switching", detail: "Use this profile while a linked app is in front.") {
                Button("Link App…") { chooseApplication() }
            }
            ForEach(model.settings.profiles[model.profileIndex].apps, id: \.self) { id in
                HStack {
                    Text(id).font(.system(.caption, design: .monospaced)).foregroundStyle(muted)
                    Spacer()
                    Button("Remove") { model.settings.profiles[model.profileIndex].apps.removeAll { $0 == id } }
                }
            }
            Divider()
            HStack {
                Button("Import…") { importProfile() }
                Button("Export…") { exportProfile() }
                Spacer()
                Button("Delete Profile…", role: .destructive) { deleting = true }
                    .disabled(model.settings.profiles.count <= 1)
            }
        }
        .confirmationDialog("Delete this local profile?", isPresented: $deleting) {
            Button("Delete Profile", role: .destructive) { model.removeProfile() }
        }
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier {
            for index in model.settings.profiles.indices {
                model.settings.profiles[index].apps.removeAll { $0 == id }
            }
            model.settings.profiles[model.profileIndex].apps.append(id)
        }
    }

    private func importProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url { model.importProfile(url) }
    }

    private func exportProfile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = model.settings.profiles[model.profileIndex].name + ".json"
        if panel.runModal() == .OK, let url = panel.url { model.exportProfile(url) }
    }
}

private struct IntegrationControls: View {
    @ObservedObject var model: Controller
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Card {
            ForEach(Agent.allCases, id: \.self) { agent in
                SettingRow(agent.name, detail: agent == .codex
                           ? "Review the hook in Codex after installing."
                           : "Reload Claude Code after installing.") {
                    Button("Remove") { model.setHook(agent, install: false) }
                    Button("Install Hook") { model.setHook(agent, install: true) }
                }
                Divider()
            }
            SettingRow("Launch at login") {
                Toggle("Launch at login", isOn: $launchAtLogin).labelsHidden().onChange(of: launchAtLogin) {
                    do {
                        if launchAtLogin { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                    } catch { model.notice = error.localizedDescription }
                }
            }
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13) { content }
            .padding(18)
            .background(surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(line))
    }
}

struct SettingRow<Content: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder let content: Content

    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let detail { Text(detail).font(.caption).foregroundStyle(muted) }
            }
            Spacer()
            content
        }
        .frame(minHeight: 23)
    }
}
