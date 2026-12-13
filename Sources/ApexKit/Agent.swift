import CryptoKit
import Foundation

public enum AppFiles {
    public static let root: URL = {
        if let path = ProcessInfo.processInfo.environment["APEX_CONTROL_DATA_DIR"], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Apex Control", isDirectory: true)
    }()
    public static let hardwareLock = root.appendingPathComponent("hardware.lock")
    public static let settings = root.appendingPathComponent("settings.json")
    public static let events = root.appendingPathComponent("agent-events", isDirectory: true)

    public static func prepare(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
}

public enum Agent: String, Codable, CaseIterable, Sendable {
    case codex, claude

    public var name: String { self == .codex ? "Codex" : "Claude Code" }

    public var events: [String] {
        let common = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop", "SessionEnd"]
        return common + (self == .codex ? ["Interrupt"] : ["PostToolUseFailure", "StopFailure"])
    }
}

public enum AgentStatus: String, Codable, Sendable {
    case idle, thinking, working, done
}

public struct AgentEvent: Codable, Equatable, Sendable {
    public let agent: Agent
    public let session: String
    public let status: AgentStatus
    public let date: Date

    public init(agent: Agent, session: String, status: AgentStatus, date: Date = Date()) {
        self.agent = agent
        self.session = session
        self.status = status
        self.date = date
    }

    public static func hook(agent: Agent, payload: Data, date: Date = Date()) throws -> AgentEvent? {
        struct Payload: Decodable {
            let session_id: String
            let hook_event_name: String
        }
        let value = try JSONDecoder().decode(Payload.self, from: payload)
        guard !value.session_id.isEmpty, value.session_id.utf8.count <= 256 else { return nil }
        let status: AgentStatus
        switch value.hook_event_name {
        case "UserPromptSubmit", "PostToolUse", "PostToolUseFailure": status = .thinking
        case "PreToolUse": status = .working
        case "Stop": status = .done
        case "SessionStart", "SessionEnd", "Interrupt", "StopFailure": status = .idle
        default: return nil
        }
        return AgentEvent(agent: agent, session: value.session_id, status: status, date: date)
    }

    public func save(to directory: URL = AppFiles.events) throws {
        try AppFiles.prepare(directory)
        let hash = SHA256.hash(data: Data(session.utf8)).map { String(format: "%02x", $0) }.joined()
        let name = "\(agent.rawValue)-\(hash).json"
        try JSONEncoder().encode(self).write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    public static func current(in directory: URL = AppFiles.events, now: Date = Date()) -> AgentEvent? {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                    includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        let decoder = JSONDecoder()
        let candidates = files.compactMap { url -> AgentEvent? in
            guard url.pathExtension == "json",
                  let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else {
                return nil
            }
            if now.timeIntervalSince(modified) > 3600 {
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            guard let data = try? Data(contentsOf: url), data.count <= 4096,
                  let event = try? decoder.decode(AgentEvent.self, from: data) else { return nil }
            return event
        }
        return current(from: candidates, now: now)
    }

    public static func current(from events: [AgentEvent], now: Date) -> AgentEvent? {
        events.filter { event in
            let age = now.timeIntervalSince(event.date)
            switch event.status {
            case .idle: return false
            case .done: return age < 5
            case .working, .thinking: return age < 900
            }
        }.max { $0.date < $1.date }
    }
}
