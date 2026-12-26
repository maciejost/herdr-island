import AppKit

/// The terminal app the herdr client is running in, whichever one that is.
@MainActor
enum TerminalApp {
    static func bringToFront() {
        guard let url = find()?.bundleURL else { return }
        // Unlike NSRunningApplication.activate(), this works from an app that isn't active itself.
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func find() -> NSRunningApplication? {
        let processes = allProcesses()
        let parents = Dictionary(processes.map { ($0.kp_proc.p_pid, $0.kp_eproc.e_ppid) }, uniquingKeysWith: { a, _ in a })

        // Under tmux, herdr descends from the detached tmux server, and only the tmux client leads to the app.
        for name in ["herdr", "tmux"] {
            // Servers have no terminal of their own, so this only matches clients.
            for client in processes where client.kp_eproc.e_tdev != -1 && self.name(of: client) == name {
                var pid = client.kp_eproc.e_ppid
                while pid > 1 {
                    if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
                    pid = parents[pid] ?? 0
                }
            }
        }
        return nil
    }

    private static func allProcesses() -> [kinfo_proc] {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return [] }
        // Leave room for processes started between the two calls.
        let stride = MemoryLayout<kinfo_proc>.stride
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = processes.count * stride
        guard sysctl(&mib, 3, &processes, &size, nil, 0) == 0 else { return [] }
        return Array(processes.prefix(size / stride))
    }

    private static func name(of process: kinfo_proc) -> String {
        withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
