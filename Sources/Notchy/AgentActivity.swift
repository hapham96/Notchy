import Foundation

/// Which coding agent a session belongs to.
enum AgentKind: String { case antigravity, claude }

/// What one agent session is doing, read from the tail of its transcript.
enum AgentPhase: Equatable {
    case idle
    case working(tool: String?)   // tool = the tool running now, nil while the model thinks
    case waiting                  // turn ended but background tasks are still running (Antigravity)
    case done
}

/// Snapshot published to the UI: the busiest session and finished turns.
struct AgentSnapshot: Equatable {
    var busy: Bool = false
    var kind: AgentKind?
    var tool: String?             // SF Symbol for the badge
    var waiting = false
}

/// Watches agent transcripts on disk, no network:
///  - Antigravity: ~/.gemini/antigravity/brain/<conv>/.system_generated/logs/transcript.jsonl
///  - Claude Code: ~/.claude/projects/<project>/<session>.jsonl
/// A full directory scan runs every 15 s; files changed in the last 15 minutes are checked every 2 s.
@MainActor
final class AgentActivity: ObservableObject {
    @Published private(set) var snapshot = AgentSnapshot()
    /// Called when a session finishes a turn: agent kind and how long the turn ran.
    var onFinish: ((AgentKind, TimeInterval) -> Void)?

    private let scanner = AgentScanner()
    private var timer: Timer?

    func start() {
        scanner.onUpdate = { [weak self] snap, finished in
            Task { @MainActor in
                guard let self else { return }
                if self.snapshot != snap { self.snapshot = snap }
                for f in finished { self.onFinish?(f.0, f.1) }
            }
        }
        scanner.poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scanner.poll() }
        }
    }
}

/// File work, off the main thread on its own serial queue.
final class AgentScanner: @unchecked Sendable {
    var onUpdate: ((AgentSnapshot, [(AgentKind, TimeInterval)]) -> Void)?

    private struct Session {
        let kind: AgentKind
        var mtime: Date
        var phase: AgentPhase
        var turnStart: Date?
    }

    private let queue = DispatchQueue(label: "notchy.agents", qos: .utility)
    private var sessions: [String: Session] = [:]
    private var lastFullScan = Date.distantPast
    private var firstScan = true
    private var busy = false

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let agyBrain = home.appendingPathComponent(".gemini/antigravity/brain")
    private static let claudeProjects = home.appendingPathComponent(".claude/projects")
    /// A session that has not written for this long is not "working" any more (stopped, crashed, interrupted).
    private static let staleAfter: TimeInterval = 600
    private static let hotWindow: TimeInterval = 900

    func poll() {
        queue.async { [self] in
            guard !busy else { return }
            busy = true
            defer { busy = false }
            step()
        }
    }

    private func step() {
        let now = Date()
        var finished: [(AgentKind, TimeInterval)] = []

        if now.timeIntervalSince(lastFullScan) > 15 {
            lastFullScan = now
            for (path, kind) in Self.listTranscripts() where sessions[path] == nil {
                guard let m = Self.mtime(path), now.timeIntervalSince(m) < Self.hotWindow else { continue }
                // Seen for the first time: take its state without celebrating anything.
                let phase = Self.phase(path: path, kind: kind)
                sessions[path] = Session(kind: kind, mtime: m, phase: phase,
                                         turnStart: phase.isActive ? m : nil)
            }
        }

        for (path, var s) in sessions {
            guard let m = Self.mtime(path) else { sessions[path] = nil; continue }
            if m != s.mtime {
                s.mtime = m
                let p = Self.phase(path: path, kind: s.kind)
                if p.isActive, !s.phase.isActive { s.turnStart = m }
                if p == .done, s.phase.isActive, !firstScan {
                    finished.append((s.kind, m.timeIntervalSince(s.turnStart ?? m)))
                }
                if !p.isActive { s.turnStart = nil }
                s.phase = p
            }
            // Forget sessions that went quiet long ago.
            if now.timeIntervalSince(s.mtime) > Self.hotWindow { sessions[path] = nil; continue }
            sessions[path] = s
        }
        firstScan = false

        // The busy session that wrote most recently drives the badge.
        var snap = AgentSnapshot()
        let live = sessions.values
            .filter { $0.phase.isActive && now.timeIntervalSince($0.mtime) < Self.staleAfter }
            .sorted { $0.mtime > $1.mtime }
        if let top = live.first(where: { if case .working = $0.phase { return true }; return false }) ?? live.first {
            snap.busy = true
            snap.kind = top.kind
            switch top.phase {
            case .working(let tool): snap.tool = Self.symbol(for: tool)
            case .waiting: snap.tool = "hourglass"; snap.waiting = true
            default: break
            }
        }
        onUpdate?(snap, finished)
    }

    /// Debug: print the phase of every session that wrote in the last 15 minutes.
    static func debugPrint() {
        let now = Date()
        for (path, kind) in listTranscripts() {
            guard let m = mtime(path), now.timeIntervalSince(m) < hotWindow else { continue }
            let short = path.split(separator: "/").suffix(kind == .claude ? 2 : 4).first ?? ""
            print("\(kind.rawValue)\t\(Int(now.timeIntervalSince(m)))s\t\(phase(path: path, kind: kind))\t\(short)")
        }
    }

    // MARK: Files

    private static func listTranscripts() -> [(String, AgentKind)] {
        let fm = FileManager.default
        var out: [(String, AgentKind)] = []
        if let convs = try? fm.contentsOfDirectory(atPath: agyBrain.path) {
            for c in convs {
                let p = agyBrain.appendingPathComponent(c).appendingPathComponent(".system_generated/logs/transcript.jsonl").path
                if fm.fileExists(atPath: p) { out.append((p, .antigravity)) }
            }
        }
        if let projects = try? fm.contentsOfDirectory(atPath: claudeProjects.path) {
            for proj in projects {
                let dir = claudeProjects.appendingPathComponent(proj)
                guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
                for f in files where f.hasSuffix(".jsonl") {
                    out.append((dir.appendingPathComponent(f).path, .claude))
                }
            }
        }
        return out
    }

    private static func mtime(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// The last `bytes` of a file, starting at a line boundary.
    private static func tail(_ path: String, bytes: Int) -> (lines: [Substring], whole: Bool)? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? h.seek(toOffset: start)
        guard let data = try? h.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        if start > 0, !lines.isEmpty { lines.removeFirst() }   // partial line
        return (lines, start == 0)
    }

    // MARK: Parsing

    static func phase(path: String, kind: AgentKind) -> AgentPhase {
        // Lines can be large (tool output, images): widen the window until a decisive record shows up.
        for bytes in [256 << 10, 4 << 20] {
            guard let t = tail(path, bytes: bytes) else { return .idle }
            for line in t.lines.reversed() {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                let p = kind == .antigravity ? antigravityPhase(obj, path: path) : claudePhase(obj)
                if let p { return p }
            }
            if t.whole { break }
        }
        return .idle
    }

    /// nil = this record says nothing about the phase, look further back.
    private static func antigravityPhase(_ d: [String: Any], path: String) -> AgentPhase? {
        switch d["type"] as? String {
        case "PLANNER_RESPONSE":
            if let calls = d["tool_calls"] as? [[String: Any]], let first = calls.first {
                return .working(tool: first["name"] as? String)
            }
            // A reply without tools ends the turn, unless background tasks will wake the agent again.
            return openBackgroundTasks(path) > 0 ? .waiting : .done
        case "GENERIC", "USER_INPUT", "SYSTEM_MESSAGE":
            return .working(tool: nil)
        case "ERROR_MESSAGE":
            return .idle
        default:
            return nil
        }
    }

    /// Tasks Antigravity started in the background and has not reported finished.
    private static func openBackgroundTasks(_ path: String) -> Int {
        guard let data = FileManager.default.contents(atPath: path),
              let text = String(data: data, encoding: .utf8) else { return 0 }
        let started = matches(#"running as a background task with task id: ([\w\-]+/task-\d+)"#, in: text)
        let ended = matches(#"Task id \\"([\w\-]+/task-\d+)\\""#, in: text)
        return started.subtracting(ended).count
    }

    private static func matches(_ pattern: String, in text: String) -> Set<String> {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var out = Set<String>()
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
            out.insert(ns.substring(with: m.range(at: 1)))
        }
        return out
    }

    private static func claudePhase(_ d: [String: Any]) -> AgentPhase? {
        if d["isSidechain"] as? Bool == true { return nil }
        let type = d["type"] as? String
        guard type == "assistant" || type == "user", let msg = d["message"] as? [String: Any] else { return nil }
        let content = msg["content"]
        if type == "user" {
            if d["isMeta"] as? Bool == true { return nil }
            let text: String
            if let s = content as? String { text = s }
            else if let items = content as? [[String: Any]] {
                text = items.compactMap { $0["text"] as? String }.joined(separator: " ")
            } else { text = "" }
            if text.contains("[Request interrupted by user") { return .idle }
            return .working(tool: nil)
        }
        if d["isApiErrorMessage"] as? Bool == true { return .idle }
        let items = content as? [[String: Any]] ?? []
        if let tool = items.last(where: { $0["type"] as? String == "tool_use" }) {
            return .working(tool: tool["name"] as? String)
        }
        switch msg["stop_reason"] as? String {
        case "end_turn", "stop_sequence", "max_tokens": return .done
        default: return .working(tool: nil)
        }
    }

    /// SF Symbol for the badge, by tool name (both agents).
    static func symbol(for tool: String?) -> String {
        guard let t = tool?.lowercased() else { return "ellipsis" }
        if t.hasPrefix("mcp__") || t.contains("mcp") { return "puzzlepiece.extension" }
        switch t {
        case "run_command", "bash", "bashoutput", "killshell", "monitor": return "terminal"
        case "read_file", "read", "view_file", "list_dir", "notebookread": return "doc.text"
        case "grep", "glob", "grep_search", "find_by_name", "codebase_search": return "magnifyingglass"
        case "write_file", "edit_file", "write", "edit", "multiedit", "notebookedit", "replace_file_content": return "pencil"
        case "search_web", "websearch", "webfetch", "read_url_content": return "globe"
        case "invoke_subagent", "send_message", "agent", "task", "sendmessage": return "person.2"
        case "manage_task", "schedule", "update_steps", "update_focus", "todowrite", "taskcreate", "taskupdate": return "checklist"
        default:
            if t.contains("browser") || t.contains("webview") { return "safari" }
            return "gearshape"
        }
    }
}

extension AgentPhase {
    var isActive: Bool {
        switch self {
        case .working, .waiting: return true
        case .idle, .done: return false
        }
    }
}
