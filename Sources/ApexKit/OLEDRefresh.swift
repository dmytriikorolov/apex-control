import Foundation

public struct OLEDRefresh {
    public enum Update: Equatable {
        case show(OLED)
        case release
    }

    private var lastFrame: OLED?
    private var lastWrite = -Double.infinity
    private let interval: TimeInterval

    public init(interval: TimeInterval = 8) {
        self.interval = interval
    }

    public var isShowing: Bool { lastFrame != nil }

    public func update(for frame: OLED?, at uptime: TimeInterval, force: Bool = false) -> Update? {
        guard let frame else { return lastFrame == nil ? nil : .release }
        if force || lastFrame != frame || uptime - lastWrite >= interval { return .show(frame) }
        return nil
    }

    public mutating func didSend(_ update: Update, at uptime: TimeInterval) {
        switch update {
        case .show(let frame): lastFrame = frame
        case .release: lastFrame = nil
        }
        lastWrite = uptime
    }

    public mutating func reset() {
        lastFrame = nil
        lastWrite = -.infinity
    }
}
