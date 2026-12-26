# Herdr Island

A small macOS app that shows the status of your [herdr](https://herdr.dev) agents around the notch.

![The expanded island, listing four agents and the subagents of one of them](docs/expanded.png)

| Status | Looks like | |
|---|---|---|
| Needs you | blinking orange | <img src="docs/needs-you.png" width="320" alt="Orange island saying Needs you"> |
| Done | checkmark, for 10 seconds | <img src="docs/done.png" width="320" alt="Island with a checkmark saying Done"> |
| Working | green | <img src="docs/working.png" width="320" alt="Green island saying Working, with two agents"> |

It is hidden when no agent is in one of these states. With several agents, the most urgent status is shown.
Hover to see every agent, and click one to go to it. Right-click to quit.

The images are rendered from the app's own view with made-up agents.

## Install

Needs an Apple silicon Mac with macOS 14 or later, and herdr.

1. Download `HerdrIsland.zip` from the [latest release](https://github.com/maciejost/herdr-island/releases/latest) and unzip it.
2. Move `HerdrIsland.app` to Applications and open it.
3. The app isn't notarized, so macOS blocks it the first time. Go to System Settings → Privacy & Security and choose
   Open Anyway.

It has no window or Dock icon, and stays hidden until an agent is active. To start it at login, add it under System
Settings → General → Login Items.

## Subagents

The expanded view lists the subagents running under each Claude Code and Copilot agent, with how long ago they
started. A green dot has done something in the last minute, a grey one is quiet. An idle agent counts as working
while its subagents are active.

Herdr doesn't know about subagents, so they are read from the agents' own files:

- Claude Code: `subagents/agent-*.meta.json` in the session's folder, under `~/.claude` and `~/.claude-sandbox/config-*`
- Copilot: `~/.copilot/session-state/<session>/events.jsonl`

A subagent that has been quiet for 30 minutes is taken as gone. Agents in Claude Code workflow runs are not shown.

## Build from source

Needs macOS 14 and the Xcode Command Line Tools.

```sh
./build.sh
open HerdrIsland.app
```

`./build.sh test` runs the tests.

It reads herdr's default session once a second. Set `HERDR_SOCKET_PATH` to use another one.
