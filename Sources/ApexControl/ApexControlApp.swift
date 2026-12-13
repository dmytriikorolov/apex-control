import AppKit
import SwiftUI

@main
struct ApexControl: App {
    @StateObject private var controller = Controller()
    @StateObject private var settingsWindow = SettingsWindow()

    var body: some Scene {
        let model = controller
        let window = settingsWindow
        MenuBarExtra("Apex Control", systemImage: "keyboard") {
            MenuControls(model: model) { window.show(model: model) }
        }
    }
}

@MainActor
private final class SettingsWindow: NSObject, ObservableObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var model: Controller?

    func show(model: Controller) {
        self.model = model
        let window = self.window ?? makeWindow()
        if window.contentView == nil {
            window.contentView = NSHostingView(rootView: ControlWindow(model: model))
        }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1030, height: 700),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Apex Control"
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentMinSize = NSSize(width: 850, height: 590)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentView = nil
        window.delegate = self
        window.center()
        self.window = window
        return window
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        model?.setLightingPreview(false)
        model?.macros.stopRecording()
    }
}

private struct MenuControls: View {
    @ObservedObject var model: Controller
    let openSettings: () -> Void

    var body: some View {
        Text(model.usingKeyboardControls ? "Keyboard in control" :
             model.identity == nil ? "Apex Pro disconnected" : "Apex Pro TKL Gen 3")
        Text("\(model.language) · \((model.agentEvent?.status ?? .idle).rawValue.capitalized)")
        Divider()
        Button("Open Apex Control", action: openSettings)
        Toggle("Live OLED", isOn: $model.settings.oledEnabled).disabled(model.usingKeyboardControls)
        Button(model.usingKeyboardControls ? "Resume Apex Control" : "Use Keyboard Controls") {
            model.toggleKeyboardControls()
        }
        if model.usingKeyboardControls { Text("Exit the OLED menu with the button under the wheel.") }
        Button("Restore Dashboard") { model.restoreDashboard() }
        Divider()
        Button("Quit Apex Control") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
