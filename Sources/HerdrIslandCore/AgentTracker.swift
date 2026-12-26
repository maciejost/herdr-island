import Foundation

/// Ordered by how urgently it needs the user.
public enum Phase: Int, Comparable, Sendable {
    case blocked, done, working

    public static func < (a: Phase, b: Phase) -> Bool { a.rawValue < b.rawValue }
}

public struct IslandItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var paneId: String
    public var phase: Phase
    public var title: String
    public var detail: String
    /// When the phase began, or nil if it was already under way when we started watching.
    public var since: Date?
    public var subagents: [Subagent] = []
}

/// Turns successive snapshots into the agents worth showing.
public struct AgentTracker: Sendable {
    public static let doneDuration: TimeInterval = 10

    private struct Entry {
        var session: String?
        var status: String
        var completionSeq: UInt64?
        var since: Date?
        var doneAt: Date?
    }

    private var known: [String: Entry] = [:]
    private var hasBaseline = false

    public init() {}

    public mutating func update(_ snapshot: Snapshot, subagents: [String: [Subagent]] = [:], now: Date) -> [IslandItem] {
        let workspaces = Dictionary(snapshot.workspaces.map { ($0.workspaceId, $0.label) }, uniquingKeysWith: { a, _ in a })
        var next: [String: Entry] = [:]
        var items: [IslandItem] = []

        for agent in snapshot.agents {
            var previous = known[agent.terminalId]
            if let old = previous?.session, let new = agent.agentSession?.value, old != new { previous = nil }

            var entry = Entry(
                session: agent.agentSession?.value ?? previous?.session,
                status: agent.agentStatus,
                completionSeq: agent.completionSeq ?? previous?.completionSeq,
                since: previous?.since,
                doneAt: previous?.doneAt
            )
            if previous?.status != agent.agentStatus { entry.since = hasBaseline ? now : nil }

            let running = agent.agentSession.flatMap { subagents[$0.value] } ?? []
            let active = running.filter(\.isActive)
            var since = entry.since
            let phase: Phase?
            switch agent.agentStatus {
            case "blocked":
                entry.doneAt = nil
                phase = .blocked
            case "working":
                entry.doneAt = nil
                phase = .working
            case "idle", "done":
                if let previous, Self.completed(previous, agent) { entry.doneAt = now }
                let isRecent = entry.doneAt.map { now.timeIntervalSince($0) < Self.doneDuration } ?? false
                if !active.isEmpty {
                    // Waiting for background subagents, so neither done nor quiet.
                    phase = .working
                    since = active.map(\.startedAt).min()
                } else {
                    phase = isRecent ? .done : nil
                    since = entry.doneAt
                }
            default:
                phase = nil
            }
            next[agent.terminalId] = entry

            if let phase {
                let workspace = workspaces[agent.workspaceId]
                items.append(IslandItem(
                    id: agent.terminalId,
                    paneId: agent.paneId,
                    phase: phase,
                    title: Self.title(agent, workspace: workspace),
                    detail: Self.detail(agent, workspace: workspace),
                    since: since,
                    subagents: running
                ))
            }
        }
        known = next
        hasBaseline = true
        return items.enumerated()
            .sorted { ($0.element.phase, $0.offset) < ($1.element.phase, $1.offset) }
            .map(\.element)
    }

    /// An interrupted turn goes idle without a new completion_seq, and does not count as done.
    private static func completed(_ previous: Entry, _ agent: Snapshot.Agent) -> Bool {
        if let seq = agent.completionSeq { return seq != previous.completionSeq }
        return ["working", "blocked"].contains(previous.status) && agent.agentStatus == "done"
    }

    private static func title(_ agent: Snapshot.Agent, workspace: String?) -> String {
        if let name = agent.name, !name.isEmpty { return name }
        var title = agent.terminalTitleStripped ?? ""
        if title.hasSuffix(" - GitHub Copilot") { title.removeLast(" - GitHub Copilot".count) }
        // Until an agent has named its task, the title is just the name of the tool.
        let generic = ["", "Claude Code", "GitHub Copilot"]
        return generic.contains(title) ? workspace ?? displayName(agent) : title
    }

    private static func detail(_ agent: Snapshot.Agent, workspace: String?) -> String {
        let folder = (agent.foregroundCwd ?? agent.cwd).map { URL(fileURLWithPath: $0).lastPathComponent }
        var parts = [displayName(agent)]
        for part in [workspace, folder].compactMap({ $0 }) where !parts.contains(part) { parts.append(part) }
        return parts.joined(separator: " · ")
    }

    private static func displayName(_ agent: Snapshot.Agent) -> String {
        agent.agent.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Agent"
    }
}
