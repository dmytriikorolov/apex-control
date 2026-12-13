import ApexKit
import Foundation
import IOKit

final class HardwareWriter {
    struct State {
        var frames: Int = 0
        var animatedFrames: Int = 0
        let identity: String?
        let error: String?
        let needsInputAccess: Bool
    }

    private let queue = DispatchQueue(label: "Apex Control USB")
    private var frames = 0
    private var animatedFrames = 0
    private var device: ApexHID?
    private var oledRefresh = OLEDRefresh()
    private var lastColors: [UInt8: RGB]?
    private var lastLightingSend: TimeInterval = 0
    private var lightingActive = false
    private var timer: DispatchSourceTimer?
    private var lighting: Lighting?
    private var keys: [Key] = []
    private var started: TimeInterval = 0
    private var pulses: [LightingPulse] = []
    private var error: Error?

    func update(oled: OLED?, lighting: Lighting?, keys: [Key], keyboardControls: Bool,
                restoreOverrides: Bool = false, completion: @escaping (State) -> Void) {
        queue.async {
            if keyboardControls {
                // Stay off the USB interface even when the UI polls for updates
                // or the keyboard is reconnected while using its own controls.
                if self.device != nil {
                    self.error = self.releaseControl()
                }
                let state = State(identity: nil, error: self.error?.localizedDescription,
                                  needsInputAccess: false)
                DispatchQueue.main.async { completion(state) }
                return
            }
            do {
                let current = try self.device ?? ApexHID()
                self.device = current
                let uptime = ProcessInfo.processInfo.systemUptime
                if let update = self.oledRefresh.update(for: oled, at: uptime, force: restoreOverrides) {
                    switch update {
                    case .show(let frame): try current.show(frame)
                    case .release: try current.releaseOLED()
                    }
                    self.oledRefresh.didSend(update, at: uptime)
                }
                if self.lighting != lighting || self.keys.map(\.id) != keys.map(\.id) ||
                    self.error != nil || (restoreOverrides && lighting != nil) {
                    self.lighting = lighting
                    self.keys = keys
                    if restoreOverrides { self.lastColors = nil }
                    try self.configureLighting(on: current, restart: restoreOverrides)
                }
                // Check attachment even when there are no changed frames to send.
                guard current.isAttached else { throw ApexError.disconnected }
                self.error = nil
            } catch {
                self.error = error
                self.dropConnection()
            }
            let needsInputAccess: Bool
            if case .inputAccess? = self.error as? ApexError { needsInputAccess = true }
            else { needsInputAccess = false }
            let state = State(frames: self.frames, animatedFrames: self.animatedFrames, identity: self.device?.identity, error: self.error?.localizedDescription,
                              needsInputAccess: needsInputAccess)
            DispatchQueue.main.async { completion(state) }
        }
    }

    func lightKey(_ key: UInt8) {
        queue.async {
            guard self.lighting?.effect.reactive == true, let device = self.device else { return }
            let wasIdle = self.pulses.isEmpty
            if wasIdle {
                // A firmware overlay or another RGB client can displace direct mode.
                do { try device.beginLighting() }
                catch {
                    self.error = error
                    self.dropConnection()
                    return
                }
                self.lastColors = nil
            }
            // Start the hardware animation after pending USB work has completed.
            self.pulses.append(LightingPulse(key: key, time: ProcessInfo.processInfo.systemUptime))
            if self.pulses.count > 24 { self.pulses.removeFirst(self.pulses.count - 24) }
            if wasIdle { self.sendAnimationFrame(on: device) }
        }
    }

    func readConfiguration(slot: Int, completion: @escaping (Result<OnboardConfiguration, Error>) -> Void) {
        withDevice({ try $0.readConfiguration(slot: slot) }, completion: completion)
    }

    func withDevice<Value>(_ operation: @escaping (ApexHID) throws -> Value,
                           completion: @escaping (Result<Value, Error>) -> Void) {
        queue.async {
            let result = Result {
                guard let device = self.device, device.isAttached else { throw ApexError.disconnected }
                return try operation(device)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func reset() { queue.async { self.dropConnection() } }

    func shutdown() {
        queue.sync { _ = releaseControl() }
    }

    private func releaseControl() -> Error? {
        defer { dropConnection() }
        guard let device, device.isAttached else { return nil }
        var failure: Error?
        if lightingActive {
            do { try device.releaseLighting() } catch { failure = error }
        }
        if oledRefresh.isShowing {
            do { try device.releaseOLED() } catch { failure = failure ?? error }
        }
        return failure
    }

    private func dropConnection() {
        timer?.cancel()
        timer = nil
        device = nil
        oledRefresh.reset()
        lastColors = nil
        frames = 0
        animatedFrames = 0
        lastLightingSend = 0
        pulses = []
        lightingActive = false
        lighting = nil
    }

    private func configureLighting(on device: ApexHID, restart: Bool) throws {
        timer?.cancel()
        timer = nil
        pulses = []
        lastColors = nil
        guard lighting != nil else {
            if lightingActive { try device.releaseLighting() }
            lightingActive = false
            lastColors = nil
            return
        }
        if !lightingActive || restart {
            try device.beginLighting()
            lightingActive = true
        }
        started = ProcessInfo.processInfo.systemUptime
        try sendLighting(on: device)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(40), repeating: .milliseconds(40), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            guard let self, let device = self.device else { return }
            self.sendAnimationFrame(on: device)
        }
        self.timer = timer
        timer.resume()
    }

    private func sendAnimationFrame(on device: ApexHID) {
        do { try sendLighting(on: device) }
        catch {
            self.error = error
            self.dropConnection()
        }
    }

    private func sendLighting(on device: ApexHID) throws {
        guard let lighting else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let hadPulses = !pulses.isEmpty
        pulses.removeAll { now - $0.time >= lighting.lifetime }
        if pulses.isEmpty && lighting.effect.reactive && lastColors != nil && now - lastLightingSend < 0.25 && !hadPulses { return }
        let colors = lighting.frame(keys: keys, elapsed: now - started, pulses: pulses, at: now)
        // The firmware can repaint keys after a physical press, even while the
        // vendor lighting override is active. Reassert the complete frame.
        if lastColors != colors || now - lastLightingSend >= 0.25 {
            try device.light(colors)
            frames &+= 1
            if !pulses.isEmpty { animatedFrames &+= 1 }
            lastColors = colors
            lastLightingSend = now
        }
    }
}
