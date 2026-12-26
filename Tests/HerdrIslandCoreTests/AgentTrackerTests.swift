import Foundation
import Testing
@testable import HerdrIslandCore

private func agent(_ status: String, seq: UInt64? = nil, id: String = "t1", session: String = "s1", title: String = "Fix login") -> Snapshot.Agent {
    Snapshot.Agent(
        terminalId: id, paneId: "w1:p1", workspaceId: "w1", agentStatus: status, agent: "claude",
        terminalTitleStripped: title, cwd: "/code/app", agentSession: .init(value: session), completionSeq: seq
    )
}

private func run(_ steps: [(TimeInterval, [Snapshot.Agent])]) -> [[Phase]] {
    var tracker = AgentTracker()
    return steps.map { time, agents in
        tracker.update(Snapshot(agents: agents, workspaces: []), now: Date(timeIntervalSince1970: time)).map(\.phase)
    }
}

@Test func decodesHerdrResponse() throws {
    let json = #"{"id":"x","result":{"type":"session_snapshot","snapshot":{"agents":[{"terminal_id":"t1","pane_id":"w1:p1","workspace_id":"w1","agent_status":"blocked","agent":"claude","terminal_title_stripped":"Claude Code","foreground_cwd":"/code/app","agent_session":{"value":"s1"},"completion_seq":7}],"workspaces":[{"workspace_id":"w1","label":"web"}]}}}"#
    var tracker = AgentTracker()
    let items = tracker.update(try Snapshot.decode(response: Data(json.utf8)), now: .now)
    #expect(items == [IslandItem(id: "t1", paneId: "w1:p1", phase: .blocked, title: "web", detail: "Claude · web · app", since: nil)])
}

@Test func idleAndAlreadyFinishedAgentsStayHidden() {
    #expect(run([(0, [agent("idle"), agent("done", seq: 4, id: "t2")]), (1, [agent("idle"), agent("done", seq: 4, id: "t2")])]) == [[], []])
}

@Test func showsDoneBrieflyThenHides() {
    #expect(run([
        (0, [agent("working")]), (1, [agent("done", seq: 6)]), (5, [agent("idle", seq: 6)]), (11, [agent("idle", seq: 6)]),
    ]) == [[.working], [.done], [.done], []])
}

@Test func noticesWorkThatStartedAndFinishedBetweenPolls() {
    #expect(run([(0, [agent("idle", seq: 4)]), (1, [agent("idle", seq: 6)])]) == [[], [.done]])
}

@Test func interruptedTurnIsNotDone() {
    #expect(run([(0, [agent("working")]), (1, [agent("idle")])]) == [[.working], []])
}

@Test func newSessionInSameTerminalIsNotDone() {
    #expect(run([(0, [agent("working")]), (1, [agent("done", seq: 6, session: "s2")])]) == [[.working], []])
}

@Test func newWorkReplacesDone() {
    #expect(run([(0, [agent("working")]), (1, [agent("done", seq: 6)]), (2, [agent("working")]), (3, [agent("idle")])])
        == [[.working], [.done], [.working], []])
}

@Test func mostUrgentAgentComesFirst() {
    #expect(run([(0, [agent("working"), agent("idle", id: "t2"), agent("blocked", id: "t3")])]) == [[.blocked, .working]])
}

@Test func elapsedTimeIsOnlyKnownForObservedChanges() {
    var tracker = AgentTracker()
    func since(_ status: String, _ time: TimeInterval) -> Date? {
        tracker.update(Snapshot(agents: [agent(status)], workspaces: []), now: Date(timeIntervalSince1970: time)).first?.since
    }
    #expect(since("working", 0) == nil)
    #expect(since("blocked", 5) == Date(timeIntervalSince1970: 5))
    #expect(since("blocked", 9) == Date(timeIntervalSince1970: 5))
}
