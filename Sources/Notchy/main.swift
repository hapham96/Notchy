import AppKit

// `Notchy hook` is run by Claude Code as a PermissionRequest hook.
// It forwards the request to the running app over a local unix socket and
// prints the decision. If the app is not running it prints nothing, so
// Claude Code falls back to asking in the terminal as usual.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "hook" {
    HookClient.run()
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "agents" {
    AgentScanner.debugPrint()   // Debug: what the pet thinks each agent is doing
    exit(0)
}

if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "preview" {
    MainActor.assumeIsolated { PreviewRenderer.run(dir: CommandLine.arguments[2]) }
    exit(0)
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "accounts" {
    // Debug: print the accounts the Claude tab would show (e-mails partly hidden).
    MainActor.assumeIsolated {
        let svc = PlanLimitsService()
        svc.refresh(force: true)
        let deadline = Date().addingTimeInterval(20)
        while svc.loading && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        for a in svc.accounts {
            let masked = a.name.contains("@") ? String(a.name.prefix(3)) + "…@" + (a.name.split(separator: "@").last ?? "") : a.name
            func f(_ w: LimitWindow?) -> String { w.map { String(format: "%.0f%%", $0.used()) } ?? "—" }
            print("\(a.provider.rawValue)\t\(masked)\t\(a.plan ?? "")\t5h \(f(a.session))\ttuần \(f(a.week))\t\(a.live ? "live" : "cũ")\(a.isDefault ? " (đang dùng)" : "")\t\(a.error ?? "")")
        }
    }
    exit(0)
}

signal(SIGPIPE, SIG_IGN)

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
