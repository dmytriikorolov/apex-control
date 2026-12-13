import Foundation

public enum HookSetup {
    public static func config(for agent: Agent) -> URL {
        let environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch agent {
        case .codex:
            let directory = environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
                ?? home.appendingPathComponent(".codex")
            return directory.appendingPathComponent("hooks.json")
        case .claude:
            let directory = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
                ?? home.appendingPathComponent(".claude")
            return directory.appendingPathComponent("settings.json")
        }
    }

    public static func apply(_ agent: Agent, cli: URL, install: Bool, config: URL? = nil) throws {
        let url = config ?? self.config(for: agent)
        let manager = FileManager.default
        let existing = manager.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        if !install && existing == nil { return }
        let updated = try merge(existing, agent: agent, cli: cli, install: install)
        guard existing != updated else { return }
        try AppFiles.prepare(url.deletingLastPathComponent())
        if let existing {
            let backup = url.deletingLastPathComponent()
                .appendingPathComponent("\(url.lastPathComponent).apex-\(UUID().uuidString).bak")
            try existing.write(to: backup, options: .withoutOverwriting)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            guard try Data(contentsOf: url) == existing else { throw CocoaError(.fileWriteFileExists) }
        }
        try updated.write(to: url, options: .atomic)
    }

    public static func merge(_ data: Data?, agent: Agent, cli: URL, install: Bool) throws -> Data {
        var root: [String: Any] = [:]
        if let data {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            root = parsed
        }
        guard root["hooks"] == nil || root["hooks"] is [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let quoted = "'" + cli.path.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
        let command = quoted + " agent-event " + agent.rawValue
        for event in agent.events {
            guard hooks[event] == nil || hooks[event] is [[String: Any]] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var groups = hooks[event] as? [[String: Any]] ?? []
            for index in groups.indices.reversed() {
                guard let handlers = groups[index]["hooks"] as? [[String: Any]] else { continue }
                let kept = handlers.filter { ($0["command"] as? String) != command }
                if kept.count != handlers.count {
                    if kept.isEmpty { groups.remove(at: index) } else { groups[index]["hooks"] = kept }
                }
            }
            if install {
                groups.append(["hooks": [["type": "command", "command": command, "timeout": 1]]])
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
