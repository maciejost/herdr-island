import Foundation
import Testing
@testable import HerdrIslandCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func agent(_ kind: String, status: String = "working", seq: UInt64? = nil) -> Snapshot.Agent {
    Snapshot.Agent(
        terminalId: "t1", paneId: "w1:p1", workspaceId: "w1", agentStatus: status, agent: kind,
        agentSession: .init(value: "s1"), completionSeq: seq
    )
}

private final class Home {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    deinit { try? FileManager.default.removeItem(at: url) }

    func write(_ path: String, _ text: String, age: TimeInterval = 0) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: file.path)
    }

    func claude(_ id: String, meta: String, last: String, age: TimeInterval = 0, config: String = ".claude") throws {
        let folder = "\(config)/projects/-code-app/s1/subagents/agent-\(id)"
        try write(folder + ".meta.json", meta, age: 100_000)
        try write(folder + ".jsonl", last + "\n", age: age)
    }
}

private let toolUse = #"{"type":"assistant","message":{"stop_reason":"tool_use"}}"#

@Test func findsRunningClaudeSubagents() async throws {
    let home = Home()
    try home.claude("a", meta: #"{"agentType":"general-purpose","description":"Active"}"#, last: toolUse, config: ".claude-sandbox/config-local")
    try home.claude("b", meta: #"{"agentType":"Explore","description":"Quiet"}"#, last: toolUse, age: 120)
    try home.claude("c", meta: #"{"description":"Stale"}"#, last: toolUse, age: 1801)
    try home.claude("d", meta: #"{"description":"Finished","finished":true}"#, last: toolUse)
    try home.claude("e", meta: #"{"description":"Stopped","stoppedByUser":true}"#, last: toolUse)
    try home.claude("f", meta: #"{"description":"Foreground, ended"}"#, last: #"{"type":"assistant","message":{"stop_reason":"end_turn"}}"#)
    try home.claude("g", meta: #"{"description":"Interrupted"}"#, last: #"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#)

    let found = await SubagentScanner(home: home.url).scan([agent("claude")], now: now)["s1"] ?? []
    #expect(found.map(\.title) == ["Active", "Quiet"])
    #expect(found.map(\.kind) == [nil, "Explore"])
    #expect(found.map(\.isActive) == [true, false])
}

@Test func followsCopilotLogAsItGrows() async throws {
    let home = Home()
    let path = ".copilot/session-state/s1/events.jsonl"
    func time(_ age: TimeInterval) -> String {
        now.addingTimeInterval(-age).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
    func start(_ id: String, age: TimeInterval) -> String {
        """
        {"type":"tool.execution_start","data":{"toolCallId":"\(id)","toolName":"task","arguments":{"description":"Task \(id)"}},"timestamp":"\(time(age))"}
        {"type":"subagent.started","data":{"toolCallId":"\(id)","agentName":"explore"},"agentId":"agent-\(id)","timestamp":"\(time(age))"}

        """
    }
    let scanner = SubagentScanner(home: home.url)
    func scan() async -> [String] {
        await scanner.scan([agent("copilot")], now: now)["s1", default: []].map { "\($0.title) \($0.isActive)" }
    }

    var log = start("a", age: 600) + start("b", age: 500)
    try home.write(path, log)
    #expect(await scan() == ["Task a false", "Task b false"])

    let end = #"{"type":"subagent.completed","data":{"toolCallId":"a"},"agentId":"agent-a","timestamp":"\#(time(5))"}"#
    log += #"{"type":"assistant.message","data":{},"agentId":"agent-b","timestamp":"\#(time(5))"}"# + "\n" + end.prefix(40)
    try home.write(path, log)
    #expect(await scan() == ["Task a false", "Task b true"])

    log += end.dropFirst(40) + "\n"
    try home.write(path, log)
    #expect(await scan() == ["Task b true"])

    log += #"{"type":"abort","data":{},"timestamp":"\#(time(1))"}"# + "\n"
    try home.write(path, log)
    #expect(await scan() == [])
}

@Test func idleAgentWithActiveSubagentsIsWorking() {
    func phases(isActive: Bool) -> [Phase] {
        let subagent = Subagent(id: "a", title: "Review", startedAt: now, isActive: isActive)
        var tracker = AgentTracker()
        return tracker.update(Snapshot(agents: [agent("claude", status: "idle")], workspaces: []), subagents: ["s1": [subagent]], now: now).map(\.phase)
    }
    #expect(phases(isActive: true) == [.working])
    #expect(phases(isActive: false) == [])
}
