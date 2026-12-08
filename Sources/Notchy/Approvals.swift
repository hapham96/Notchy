import Foundation

struct ApprovalRequest: Identifiable {
    let id = UUID()
    let fd: Int32
    let toolName: String
    let toolInput: [String: Any]
    let cwd: String
    let suggestions: [Any]
    let received = Date()

    var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? "?" : name
    }

    var icon: String {
        switch toolName {
        case "Bash": return "terminal"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "pencil.line"
        case "Read": return "doc.text"
        case "WebFetch", "WebSearch": return "globe"
        default: return "wrench.and.screwdriver"
        }
    }

    var summary: String {
        if let c = toolInput["command"] as? String { return c }
        if let p = toolInput["file_path"] as? String { return p }
        if let p = toolInput["notebook_path"] as? String { return p }
        if let u = toolInput["url"] as? String { return u }
        if let q = toolInput["query"] as? String { return q }
        if let d = try? JSONSerialization.data(withJSONObject: toolInput, options: [.sortedKeys]),
           let s = String(data: d, encoding: .utf8) { return s }
        return toolName
    }

    var detail: String? {
        switch toolName {
        case "Bash":
            return toolInput["description"] as? String
        case "Edit":
            let old = (toolInput["old_string"] as? String) ?? ""
            let new = (toolInput["new_string"] as? String) ?? ""
            return "− " + old.prefix(600) + "\n+ " + new.prefix(600)
        case "Write":
            return String(((toolInput["content"] as? String) ?? "").prefix(800))
        case "MultiEdit":
            let n = (toolInput["edits"] as? [Any])?.count ?? 0
            return "\(n) chỗ sửa"
        default:
            return nil
        }
    }

    struct Question {
        struct Option { let label: String; let detail: String }
        let text: String
        let header: String
        let multi: Bool
        let options: [Option]
    }

    /// AskUserQuestion payload: `questions: [{question, header, multiSelect, options: [{label, description}]}]`.
    var questions: [Question] {
        guard toolName == "AskUserQuestion", let qs = toolInput["questions"] as? [[String: Any]] else { return [] }
        return qs.compactMap { q in
            guard let text = q["question"] as? String else { return nil }
            let opts = (q["options"] as? [[String: Any]] ?? []).compactMap { o -> Question.Option? in
                guard let l = o["label"] as? String else { return nil }
                return Question.Option(label: l, detail: o["description"] as? String ?? "")
            }
            return Question(text: text, header: q["header"] as? String ?? "", multi: q["multiSelect"] as? Bool ?? false, options: opts)
        }
    }

    var isQuestion: Bool { !questions.isEmpty }

    var isRisky: Bool {
        guard toolName == "Bash", let c = toolInput["command"] as? String else { return false }
        let patterns = [
            #"\brm\s+-[a-zA-Z]*[rf]"#, #"\bsudo\b"#, #"git\s+push\b.*(--force|\s-f\b)"#,
            #"git\s+reset\s+--hard"#, #"git\s+clean\s+-[a-zA-Z]*f"#, #"curl[^|]*\|\s*(ba|z)?sh"#,
            #"\bmkfs"#, #"\bdd\s+if="#, #"chmod\s+-R\s+777"#, #">\s*/dev/(disk|sd)"#, #"\bkillall\b"#,
        ]
        return patterns.contains { c.range(of: $0, options: .regularExpression) != nil }
    }
}

enum Decision {
    case allow, allowAlways, deny, pass
}

@MainActor
final class ApprovalCenter: ObservableObject {
    @Published private(set) var queue: [ApprovalRequest] = []
    /// Progress through the questions of the AskUserQuestion request at the front of the queue.
    @Published private(set) var questionIndex = 0
    @Published private(set) var picked: Set<Int> = []
    private var answers: [String: String] = [:]
    private var answering: UUID?
    var onQueueChange: (() -> Void)?

    private var watchers: [UUID: DispatchSourceRead] = [:]
    private var timers: [UUID: Timer] = [:]
    private static let timeout: TimeInterval = 590

    func start() {
        try? FileManager.default.createDirectory(at: Paths.dir, withIntermediateDirectories: true)
        let path = Paths.socket
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var addr = UnixSocket.address(path)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(fd, 16) == 0 else { close(fd); return }
        chmod(path, 0o600)

        let thread = Thread { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { continue }
                DispatchQueue.global().async { Self.readRequest(client) { req in
                    DispatchQueue.main.async { self?.add(req) }
                } }
            }
        }
        thread.name = "notchy.accept"
        thread.start()
    }

    nonisolated private static func readRequest(_ fd: Int32, done: @escaping (ApprovalRequest) -> Void) {
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            data.append(buf, count: n)
            if buf[..<n].contains(0x0A) { break }
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            close(fd); return
        }
        let req = ApprovalRequest(
            fd: fd,
            toolName: obj["tool_name"] as? String ?? "?",
            toolInput: obj["tool_input"] as? [String: Any] ?? [:],
            cwd: obj["cwd"] as? String ?? "",
            suggestions: obj["permission_suggestions"] as? [Any] ?? []
        )
        done(req)
    }

    private func add(_ req: ApprovalRequest) {
        queue.append(req)
        syncQuestion()
        // Hook process gone (Claude interrupted, or answered elsewhere) → drop the card.
        let src = DispatchSource.makeReadSource(fileDescriptor: req.fd, queue: .main)
        src.setEventHandler { [weak self] in
            var b: UInt8 = 0
            if read(req.fd, &b, 1) <= 0 { self?.finish(req.id, write: nil) }
        }
        src.resume()
        watchers[req.id] = src
        timers[req.id] = Timer.scheduledTimer(withTimeInterval: Self.timeout, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finish(req.id, write: nil) }
        }
        onQueueChange?()
    }

    func setPreview(_ r: ApprovalRequest, questionIndex: Int = 0, picked: Set<Int> = []) {
        queue = [r]; answering = r.id; self.questionIndex = questionIndex; self.picked = picked
    }

    // MARK: AskUserQuestion

    var currentOptionCount: Int {
        guard let qs = queue.first?.questions, !qs.isEmpty else { return 0 }
        return qs[min(questionIndex, qs.count - 1)].options.count
    }

    private func syncQuestion() {
        guard answering != queue.first?.id else { return }
        answering = queue.first?.id
        questionIndex = 0; picked = []; answers = [:]
    }

    /// Choose option `i` of the current question: single-select moves on at once, multi-select toggles.
    func pick(_ i: Int) {
        syncQuestion()
        guard let req = queue.first, questionIndex < req.questions.count else { return }
        let q = req.questions[questionIndex]
        guard q.options.indices.contains(i) else { return }
        if q.multi {
            if picked.contains(i) { picked.remove(i) } else { picked.insert(i) }
        } else {
            answers[q.text] = q.options[i].label
            nextQuestion(req)
        }
    }

    /// Confirm the ticked options of a multi-select question.
    func submitPicked() {
        syncQuestion()
        guard let req = queue.first, questionIndex < req.questions.count, !picked.isEmpty else { return }
        let q = req.questions[questionIndex]
        answers[q.text] = picked.sorted().map { q.options[$0].label }.joined(separator: ", ")
        nextQuestion(req)
    }

    private func nextQuestion(_ req: ApprovalRequest) {
        picked = []
        if questionIndex + 1 < req.questions.count {
            questionIndex += 1
        } else {
            var input = req.toolInput
            input["answers"] = answers
            send(req, ["behavior": "allow", "updatedInput": input])
        }
    }

    private func send(_ req: ApprovalRequest, _ decision: [String: Any]) {
        let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        finish(req.id, write: try? JSONSerialization.data(withJSONObject: out))
    }

    func respond(_ decision: Decision) {
        guard let req = queue.first else { return }
        var d: [String: Any]
        switch decision {
        case .allow:
            if req.isQuestion { submitPicked(); return }
            d = ["behavior": "allow"]
            // Interactive tools need their input echoed back, or Claude Code treats it as empty.
            if req.toolName == "ExitPlanMode" { d["updatedInput"] = req.toolInput }
        case .allowAlways:
            if req.isQuestion { return }
            d = ["behavior": "allow"]
            if req.toolName == "ExitPlanMode" { d["updatedInput"] = req.toolInput }
            if !req.suggestions.isEmpty { d["updatedPermissions"] = req.suggestions }
        case .deny:
            d = ["behavior": "deny", "message": "Người dùng đã từ chối trên Notchy."]
        case .pass:
            finish(req.id, write: nil)
            return
        }
        send(req, d)
    }

    private func finish(_ id: UUID, write data: Data?) {
        guard let idx = queue.firstIndex(where: { $0.id == id }) else { return }
        let req = queue.remove(at: idx)
        watchers.removeValue(forKey: id)?.cancel()
        timers.removeValue(forKey: id)?.invalidate()
        if let data { UnixSocket.writeAll(req.fd, data) }
        close(req.fd)
        syncQuestion()
        onQueueChange?()
    }
}
