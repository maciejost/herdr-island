import AppKit
import HerdrIslandCore
import SwiftUI

final class IslandPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .mainMenu + 3
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }

    // AppKit would otherwise push the panel down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The panel is never key, so without this the first click would be swallowed.
final class IslandHostingView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = IslandModel()
    private let panel = IslandPanel()
    private let client = HerdrClient()
    private let scanner = SubagentScanner()
    private var subagents: [String: [Subagent]] = [:]
    private var lastScan = Date.distantPast
    private var tracker = AgentTracker()
    private var failures = 0
    private var hoverTimer: Timer?
    private var wasInside = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let host = IslandHostingView(rootView: IslandView(model: model) { [weak self] in self?.visit($0) })
        host.safeAreaRegions = []
        host.sizingOptions = []
        panel.contentView = host
        placePanel()
        NotificationCenter.default.addObserver(
            self, selector: #selector(placePanel),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        Task { await poll() }
    }

    private func poll() async {
        while !Task.isCancelled {
            let client = client
            let snapshot = await Task.detached { try? client.snapshot() }.value
            if let snapshot {
                failures = 0
                if Date.now.timeIntervalSince(lastScan) >= 3 {
                    subagents = await scanner.scan(snapshot.agents, now: .now)
                    lastScan = .now
                }
                show(tracker.update(snapshot, subagents: subagents, now: .now))
            } else {
                // Ride out a single slow answer, but don't keep showing agents from a server that is gone.
                failures += 1
                if failures >= 3 {
                    tracker = AgentTracker()
                    show([])
                }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func visit(_ item: IslandItem) {
        let client = client
        Task {
            do {
                try await Task.detached { try client.focus(paneId: item.paneId) }.value
                TerminalApp.bringToFront()
            } catch {
                NSSound.beep()
            }
        }
    }

    private func show(_ items: [IslandItem]) {
        guard items != model.items else { return }
        if !items.isEmpty, !panel.isVisible {
            panel.orderFrontRegardless()
            startHoverTimer()
        }
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) {
            model.items = items
            if items.isEmpty { model.isExpanded = false }
        } completion: { [self] in
            guard model.items.isEmpty else { return }
            hoverTimer?.invalidate()
            hoverTimer = nil
            wasInside = false
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        }
    }

    /// The panel is larger than the island, so it lets clicks through except while the pointer is on the island itself.
    private func startHoverTimer() {
        hoverTimer?.invalidate()
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHover() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    private func checkHover() {
        let size = model.size
        // Reaches past the top edge, where the pointer rests when it is pushed against the screen.
        let island = NSRect(x: panel.frame.midX - size.width / 2, y: panel.frame.maxY - size.height, width: size.width, height: size.height + 2)
        let isInside = !model.items.isEmpty && island.contains(NSEvent.mouseLocation)
        panel.ignoresMouseEvents = !isInside
        // Two checks in a row, so passing over the menu bar doesn't open it.
        let shouldExpand = isInside && (wasInside || model.isExpanded)
        wasInside = isInside
        if shouldExpand != model.isExpanded {
            withAnimation(.spring(duration: 0.35, bounce: 0.15)) { model.isExpanded = shouldExpand }
        }
    }

    @objc private func placePanel() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notchWidth = right.minX - left.maxX
            model.barHeight = screen.safeAreaInsets.top
        } else {
            model.notchWidth = 0
            model.barHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        }
        let size = NSSize(width: 480, height: IslandModel.maxHeight(barHeight: model.barHeight))
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
