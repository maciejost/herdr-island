import Foundation

public struct Subagent: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    /// The kind of subagent, or nil when it says nothing the title doesn't.
    public var kind: String?
    public var startedAt: Date
    /// Has done something recently, as opposed to waiting on a slow command.
    public var isActive: Bool
}

struct Run {
    var id: String
    var title: String
    var kind: String?
    var startedAt: Date
    var lastActivity: Date
}

/// Finds the subagents running in the agents' sessions. Herdr doesn't know about them, but Claude Code and
/// Copilot both leave traces on disk.
public actor SubagentScanner {
    static let activeInterval: TimeInterval = 60
    /// A session that was killed never marks its subagents as finished, so give up on them after a while.
    static let staleInterval: TimeInterval = 30 * 60

    private let home: URL
    private var copilotLogs: [String: CopilotLog] = [:]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    /// Running subagents by session, oldest first.
    public func scan(_ agents: [Snapshot.Agent], now: Date) -> [String: [Subagent]] {
        var result: [String: [Subagent]] = [:]
        var logs: [String: CopilotLog] = [:]
        let claudeProjects = claudeProjects()

        for agent in agents {
            guard let session = agent.agentSession?.value, !session.isEmpty, !session.contains("/") else { continue }
            var found: [Run] = []
            switch agent.agent {
            case "claude":
                found = claudeProjects.flatMap { claudeSubagents(in: $0.appending(path: "\(session)/subagents")) }
            case "copilot":
                var log = copilotLogs[session]
                    ?? CopilotLog(url: home.appending(path: ".copilot/session-state/\(session)/events.jsonl"))
                log.readNewEvents()
                logs[session] = log
                found = Array(log.running.values)
            default:
                break
            }
            let running = found
                .filter { now.timeIntervalSince($0.lastActivity) < Self.staleInterval }
                .sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
                .map { run in
                    Subagent(
                        id: run.id, title: run.title, kind: run.kind, startedAt: run.startedAt,
                        isActive: now.timeIntervalSince(run.lastActivity) < Self.activeInterval
                    )
                }
            if !running.isEmpty { result[session] = running }
        }
        copilotLogs = logs
        return result
    }

    // MARK: Claude Code

    /// Every project folder, in the regular config and in the sandbox's.
    private func claudeProjects() -> [URL] {
        let sandbox = home.appending(path: ".claude-sandbox")
        let configs = children(of: sandbox).filter { $0.lastPathComponent.hasPrefix("config-") } + [home.appending(path: ".claude")]
        return configs.flatMap { children(of: $0.appending(path: "projects")) }
    }

    /// Each subagent has agent-<id>.jsonl, its transcript, and agent-<id>.meta.json, written when it starts.
    private func claudeSubagents(in folder: URL) -> [Run] {
        struct Meta: Decodable {
            var description: String?
            var agentType: String?
            var finished: Bool?
            var stoppedByUser: Bool?
        }
        return children(of: folder).compactMap { url in
            let suffix = ".meta.json"
            guard url.lastPathComponent.hasSuffix(suffix),
                  let data = try? Data(contentsOf: url),
                  let meta = try? JSONDecoder().decode(Meta.self, from: data),
                  meta.finished != true, meta.stoppedByUser != true,
                  let startedAt = modificationDate(url)
            else { return nil }

            let id = String(url.lastPathComponent.dropLast(suffix.count))
            let transcript = folder.appending(path: id + ".jsonl")
            // Only background subagents are ever marked as finished.
            if transcriptHasEnded(transcript) { return nil }
            let kind = meta.agentType == "general-purpose" ? nil : meta.agentType
            return Run(
                id: id, title: meta.description ?? kind ?? "Subagent", kind: meta.description == nil ? nil : kind,
                startedAt: startedAt, lastActivity: modificationDate(transcript) ?? startedAt
            )
        }
    }

    private func transcriptHasEnded(_ url: URL) -> Bool {
        guard let last = lastLine(of: url),
              let entry = try? JSONSerialization.jsonObject(with: last) as? [String: Any],
              let message = entry["message"] as? [String: Any]
        else { return false }
        if entry["type"] as? String == "assistant" {
            guard let reason = message["stop_reason"] as? String else { return false }
            return reason != "tool_use"
        }
        let blocks = message["content"] as? [[String: Any]]
        let text = message["content"] as? String ?? blocks?.first?["text"] as? String
        return text?.hasPrefix("[Request interrupted by user") ?? false
    }

    /// Nil for a line too long to be the short message that ends a transcript.
    private func lastLine(of url: URL) -> Data? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return nil }
        try? file.seek(toOffset: size - min(size, 256 * 1024))
        return try? file.readToEnd()?.split(separator: UInt8(ascii: "\n")).last
    }

    private func children(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private func modificationDate(_ url: URL) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }
}

/// Follows a Copilot session's event log, reading only what was added since last time.
struct CopilotLog {
    let url: URL
    private(set) var running: [String: Run] = [:]
    private var offset: UInt64 = 0
    private var descriptions: [String: String] = [:]
    /// Events from inside a subagent carry its agentId, while its start and end carry the tool call's.
    private var callIds: [String: String] = [:]

    init(url: URL) { self.url = url }

    mutating func readNewEvents() {
        guard let file = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return }
        if size < offset { self = CopilotLog(url: url) }
        guard size > offset, (try? file.seek(toOffset: offset)) != nil, let data = try? file.readToEnd(),
              // The last line may still be on its way in.
              let end = data.lastIndex(of: UInt8(ascii: "\n"))
        else { return }
        offset += UInt64(end - data.startIndex + 1)
        for line in data[...end].split(separator: UInt8(ascii: "\n")) {
            autoreleasepool {
                if let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { apply(event) }
            }
        }
    }

    private mutating func apply(_ event: [String: Any]) {
        let data = event["data"] as? [String: Any] ?? [:]
        let call = data["toolCallId"] as? String
        let agentId = event["agentId"] as? String

        switch event["type"] as? String {
        case "tool.execution_start":
            if let call, let arguments = data["arguments"] as? [String: Any], let text = arguments["description"] as? String,
               data["toolName"] as? String == "task" {
                descriptions[call] = text
            }
        case "subagent.started":
            guard let call, let date = date(of: event) else { return }
            let name = data["agentName"] as? String
            let kind = name == "general-purpose" ? nil : name
            let description = descriptions.removeValue(forKey: call)
            running[call] = Run(
                id: call, title: description ?? data["agentDisplayName"] as? String ?? name ?? "Subagent",
                kind: description == nil ? nil : kind, startedAt: date, lastActivity: date
            )
            if let agentId { callIds[agentId] = call }
            return
        case "subagent.completed", "subagent.failed":
            if let call { running[call] = nil }
            return
        case "abort", "session.shutdown", "session.resume":
            // Takes every subagent down with it, often without a word from them.
            running = [:]
            callIds = [:]
            return
        default:
            break
        }
        if let agentId, let call = callIds[agentId], running[call] != nil, let date = date(of: event) {
            running[call]?.lastActivity = date
        }
    }

    private func date(of event: [String: Any]) -> Date? {
        (event["timestamp"] as? String).flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
    }
}
