import AppKit
import Foundation
import Security

// MARK: - Model

struct JiraIssue: Identifiable, Codable, Equatable {
    var id: String { key }
    var key: String
    var summary: String
    var status: String
    var category: String         // "new" | "indeterminate" | "done"
    var assigneeID: String?
    var due: Date?
}

struct JiraMention: Identifiable, Codable, Equatable {
    var id: String               // comment id
    var issueKey: String
    var issueSummary: String
    var author: String
    var text: String
    var created: Date
}

struct JiraSprint: Codable, Equatable {
    var name: String
    var goal: String?
    var start: Date?
    var end: Date?
    var total = 0
    var todo = 0
    var inProgress = 0
    var done = 0
    var mine: [JiraIssue] = []   // assigned to me, in this sprint

    var myTodo: Int { mine.filter { $0.category == "new" }.count }
    var myDoing: [JiraIssue] { mine.filter { $0.category == "indeterminate" } }
    var myDone: Int { mine.filter { $0.category == "done" }.count }
}

struct JiraConfig: Codable, Equatable {
    var site: String             // "congty.atlassian.net"
    var email: String
    var board: String = JiraConfig.defaultBoard   // board name, ID, or board link
    var tokenExpires: Date?                         // as shown on id.atlassian.com, if the user typed it

    static let defaultSite = "iectech.atlassian.net"
    static let defaultBoard = "126"                 // RVD board (rs2-dev)

    /// "https://x.atlassian.net/jira/software/projects/RVD/boards/126" → ("x.atlassian.net", "126").
    static func parseLink(_ text: String) -> (site: String, board: String)? {
        guard let u = URL(string: text.trimmingCharacters(in: .whitespaces)), let host = u.host,
              let r = u.path.range(of: #"/boards/(\d+)"#, options: .regularExpression) else { return nil }
        return (host, String(u.path[r].dropFirst("/boards/".count)))
    }

    var base: URL? { URL(string: "https://" + site.replacingOccurrences(of: "https://", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))) }
}

/// The API token has stopped working, or is about to (from the expiry date the user typed).
struct JiraTokenAlert: Equatable {
    enum Level { case expiring, expired }
    var level: Level
    var expires: Date?

    static let warnDays = 3

    /// Changes when it is worth opening the notch again.
    var key: String { "\(level)|\(expires?.timeIntervalSince1970 ?? 0)" }

    var daysLeft: Int? {
        expires.map { Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()),
                                                      to: Calendar.current.startOfDay(for: $0)).day ?? 0 }
    }

    var message: String {
        switch level {
        case .expired: return "API token Jira đã hết hạn hoặc bị thu hồi — Notchy ngừng cập nhật"
        case .expiring:
            let n = daysLeft ?? 0
            return "API token Jira " + (n <= 0 ? "hết hạn hôm nay" : "còn \(n) ngày là hết hạn") + (expires.map { " (\(dayText($0)))" } ?? "")
        }
    }
}

// MARK: - Service

/// Active sprint of one Jira Cloud board, the tasks assigned to me, and comments that @mention me.
/// Signs in with e-mail + API token (id.atlassian.com › Security › API tokens); the token stays
/// in the Keychain and is only sent to the configured *.atlassian.net site.
@MainActor
final class JiraService: ObservableObject {
    @Published private(set) var config: JiraConfig?
    @Published private(set) var sprint: JiraSprint?
    @Published private(set) var mentions: [JiraMention] = []
    @Published private(set) var unread: Set<String> = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var boardName: String?
    @Published private(set) var tokenAlert: JiraTokenAlert?
    /// Jira answered 401: polling stops until a new token is saved (repeated failed logins can lock the account behind a CAPTCHA).
    private var authFailed = false
    private var isPreview = false

    /// Called with mentions that arrived since the last check.
    var onNewMentions: (([JiraMention]) -> Void)?

    private static let configKey = "jiraConfig"
    private static let cacheKey = "jiraCache"
    private static let seenKey = "jiraSeenMentions"
    private static let unreadKey = "jiraUnreadMentions"
    private static let keychainService = "Notchy Jira API token"
    private var pollTimer: Timer?
    private var myID: String?
    private var boardID: Int?

    private struct Cache: Codable { var sprint: JiraSprint?; var mentions: [JiraMention] }

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.configKey) {
            config = try? JSONDecoder().decode(JiraConfig.self, from: d)
        }
        if let d = UserDefaults.standard.data(forKey: Self.cacheKey), let c = try? JSONDecoder().decode(Cache.self, from: d) {
            sprint = c.sprint; mentions = c.mentions
        }
        unread = Set(UserDefaults.standard.stringArray(forKey: Self.unreadKey) ?? [])
        updateTokenAlert()
    }

    private func updateTokenAlert() {
        var a: JiraTokenAlert?
        if authFailed {
            a = JiraTokenAlert(level: .expired, expires: config?.tokenExpires)
        } else if let e = config?.tokenExpires {
            let t = JiraTokenAlert(level: .expiring, expires: e)
            if let n = t.daysLeft, n <= JiraTokenAlert.warnDays { a = n < 0 ? JiraTokenAlert(level: .expired, expires: e) : t }
        }
        if a != tokenAlert { tokenAlert = a }
    }

    func setPreviewTokenAlert(_ a: JiraTokenAlert?) { tokenAlert = a }

    var configured: Bool { config != nil }

    func setPreview(config: JiraConfig, sprint: JiraSprint, mentions: [JiraMention], unread: Set<String>) {
        self.config = config; self.sprint = sprint; self.mentions = mentions; self.unread = unread
        isPreview = true
        lastRefresh = Date()
    }

    func markAllRead() {
        guard !unread.isEmpty else { return }
        unread = []
        UserDefaults.standard.set([String](), forKey: Self.unreadKey)
    }

    func url(for key: String) -> URL? { config?.base?.appendingPathComponent("browse/\(key)") }

    func boardURL() -> URL? {
        guard let base = config?.base else { return nil }
        if let id = boardID ?? Int(config?.board ?? "") {
            return URL(string: base.absoluteString + "/secure/RapidBoard.jspa?rapidView=\(id)")
        }
        return base
    }

    // MARK: Setup

    func showSetup() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Kết nối Jira"
        alert.informativeText = "Tạo API token ở id.atlassian.com › Security › API tokens. Token được lưu trong Keychain và chỉ gửi tới site Jira của bạn."
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")
        if config != nil { alert.addButton(withTitle: "Ngắt kết nối") }

        func field(_ value: String, _ placeholder: String, secure: Bool = false) -> NSTextField {
            let f = secure ? NSSecureTextField() : NSTextField()
            f.stringValue = value; f.placeholderString = placeholder
            f.frame.size.width = 300
            return f
        }
        let site = field(config?.site ?? JiraConfig.defaultSite, "congty.atlassian.net")
        let email = field(config?.email ?? "", "ban@congty.com")
        let token = field("", config != nil ? "để trống để giữ token cũ" : "API token", secure: true)
        let board = field(config?.board ?? JiraConfig.defaultBoard, "tên, ID hoặc link board")
        let dateFmt = DateFormatter(); dateFmt.dateFormat = "dd/MM/yyyy"
        let expires = field(config?.tokenExpires.map { dateFmt.string(from: $0) } ?? "", "dd/MM/yyyy — để báo trước khi hết hạn")
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Site"), site],
            [NSTextField(labelWithString: "E-mail"), email],
            [NSTextField(labelWithString: "API token"), token],
            [NSTextField(labelWithString: "Token hết hạn"), expires],
            [NSTextField(labelWithString: "Board"), board],
        ])
        grid.rowSpacing = 8
        grid.column(at: 1).width = 300
        grid.frame = NSRect(x: 0, y: 0, width: 400, height: 164)
        alert.accessoryView = grid
        alert.window.initialFirstResponder = site

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            var siteText = site.stringValue.trimmingCharacters(in: .whitespaces)
            var boardText = board.stringValue.trimmingCharacters(in: .whitespaces)
            // A pasted board link carries both the site and the board ID.
            if let link = JiraConfig.parseLink(boardText) ?? JiraConfig.parseLink(siteText) {
                siteText = link.site; boardText = link.board
            }
            var c = JiraConfig(site: siteText.replacingOccurrences(of: "https://", with: "")
                                .trimmingCharacters(in: CharacterSet(charactersIn: "/")),
                               email: email.stringValue.trimmingCharacters(in: .whitespaces),
                               board: boardText.isEmpty ? JiraConfig.defaultBoard : boardText)
            c.tokenExpires = dateFmt.date(from: expires.stringValue.trimmingCharacters(in: .whitespaces))
            guard !c.site.isEmpty, !c.email.isEmpty else { return }
            if !token.stringValue.isEmpty {
                Keychain.set(token.stringValue, service: Self.keychainService, account: c.email)
                authFailed = false
            }
            if config?.email != c.email { authFailed = false }
            if config?.email != c.email || config?.site != c.site { myID = nil }
            if config?.board != c.board || config?.site != c.site { boardID = nil; boardName = nil; sprint = nil }
            config = c
            if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: Self.configKey) }
            updateTokenAlert()
            startPolling()
        case .alertThirdButtonReturn:
            if let c = config { Keychain.delete(service: Self.keychainService, account: c.email) }
            config = nil; sprint = nil; mentions = []; unread = []; error = nil; myID = nil; boardID = nil; boardName = nil
            pollTimer?.invalidate()
            authFailed = false; updateTokenAlert()
            for k in [Self.configKey, Self.cacheKey, Self.unreadKey, Self.seenKey] { UserDefaults.standard.removeObject(forKey: k) }
        default: break
        }
    }

    // MARK: Polling

    /// Every 2 minutes, so a mention shows up soon after it is written.
    func startPolling() {
        pollTimer?.invalidate()
        guard configured else { return }
        refresh(force: true)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        }
    }

    func refresh(force: Bool = false) {
        guard let cfg = config, !loading, !isPreview else { return }
        updateTokenAlert()
        guard !authFailed else { return }
        if !force, let l = lastRefresh, Date().timeIntervalSince(l) < 45 { return }
        guard let token = Keychain.get(service: Self.keychainService, account: cfg.email) else {
            error = "Chưa có API token — bấm ⚙ để nhập"; return
        }
        loading = true
        let api = JiraAPI(config: cfg, token: token)
        let known = (myID, boardID)
        Task {
            do {
                var me = known.0
                if me == nil { me = try await api.myAccountID() }
                var boardID = known.1
                if boardID == nil {
                    let b = try await api.board(cfg.board)
                    boardID = b.id; self.boardName = b.name
                }
                guard let me, let board = boardID else { throw JiraAPI.Failure(message: "Không đọc được board") }
                async let s = api.activeSprint(board: board, me: me)
                async let m = api.mentions(of: me)
                let (sprint, found) = try await (s, m)
                self.myID = me; self.boardID = board
                self.apply(sprint: sprint, mentions: found)
                self.error = sprint == nil ? "Board \(cfg.board) không có sprint đang chạy" : nil
            } catch {
                let f = error as? JiraAPI.Failure
                self.error = f?.message ?? error.localizedDescription
                if f?.auth == true { self.authFailed = true }
            }
            self.updateTokenAlert()
            self.loading = false
            self.lastRefresh = Date()
        }
    }

    private func apply(sprint: JiraSprint?, mentions found: [JiraMention]) {
        self.sprint = sprint
        let d = UserDefaults.standard
        let firstRun = d.object(forKey: Self.seenKey) == nil
        var seen = Set(d.stringArray(forKey: Self.seenKey) ?? [])
        let fresh = found.filter { !seen.contains($0.id) }
        seen.formUnion(found.map(\.id))
        d.set(Array(seen.suffix(500)), forKey: Self.seenKey)
        mentions = found
        // On the very first check, list old mentions quietly instead of ringing for each.
        if !fresh.isEmpty && !firstRun {
            unread.formUnion(fresh.map(\.id))
            d.set(Array(unread), forKey: Self.unreadKey)
            onNewMentions?(fresh)
        }
        unread = unread.intersection(found.map(\.id))
        if let c = try? JSONEncoder().encode(Cache(sprint: sprint, mentions: found)) { d.set(c, forKey: Self.cacheKey) }
    }
}

// MARK: - REST

struct JiraAPI {
    struct Failure: Error { let message: String; var auth = false }

    let config: JiraConfig
    let token: String

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    /// Jira writes "2026-12-11T09:30:00.000+0700".
    private static let jiraDate: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"; return f
    }()
    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    static func date(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return iso.date(from: s) ?? jiraDate.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    func get(_ path: String, query: [String: String] = [:]) async throws -> [String: Any] {
        try await send(path, query: query, body: nil)
    }

    func send(_ path: String, query: [String: String] = [:], body: [String: Any]?) async throws -> [String: Any] {
        guard let base = config.base, var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw Failure(message: "Site Jira không hợp lệ")
        }
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = comps.url else { throw Failure(message: "Site Jira không hợp lệ") }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Basic " + Data("\(config.email):\(token)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200..<300: break
        case 401: throw Failure(message: "Jira từ chối đăng nhập — token hết hạn hoặc sai e-mail / API token", auth: true)
        case 403: throw Failure(message: "Không có quyền xem (403)")
        case 404: throw Failure(message: "Không tìm thấy (404) — kiểm tra site")
        default: throw Failure(message: "Jira trả lỗi \(code)")
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    func myAccountID() async throws -> String {
        guard let id = try await get("rest/api/3/myself")["accountId"] as? String else { throw Failure(message: "Không đọc được tài khoản") }
        return id
    }

    /// A board by ID ("126") or by name ("rs2-dev").
    func board(_ spec: String) async throws -> (id: Int, name: String) {
        if let id = Int(spec) {
            let b = try await get("rest/agile/1.0/board/\(id)")
            return (id, b["name"] as? String ?? spec)
        }
        let id = try await boardID(named: spec)
        return (id, spec)
    }

    func boardID(named name: String) async throws -> Int {
        let res = try await get("rest/agile/1.0/board", query: ["name": name, "maxResults": "50"])
        let boards = res["values"] as? [[String: Any]] ?? []
        let exact = boards.first { ($0["name"] as? String)?.caseInsensitiveCompare(name) == .orderedSame }
        guard let id = (exact ?? boards.first)?["id"] as? Int else { throw Failure(message: "Không thấy board “\(name)”") }
        return id
    }

    func activeSprint(board: Int, me: String) async throws -> JiraSprint? {
        let res = try await get("rest/agile/1.0/board/\(board)/sprint", query: ["state": "active"])
        let list = res["values"] as? [[String: Any]] ?? []
        // Several parallel sprints: take the one ending soonest.
        guard let s = list.min(by: { (Self.date($0["endDate"]) ?? .distantFuture) < (Self.date($1["endDate"]) ?? .distantFuture) }),
              let id = s["id"] as? Int else { return nil }
        var sprint = JiraSprint(name: s["name"] as? String ?? "Sprint", goal: s["goal"] as? String,
                                start: Self.date(s["startDate"]), end: Self.date(s["endDate"]))
        var start = 0
        while true {
            let page = try await get("rest/agile/1.0/sprint/\(id)/issue", query: [
                "fields": "summary,status,assignee,duedate,issuetype", "maxResults": "100", "startAt": "\(start)",
                "jql": "issuetype not in subTaskIssueTypes()",
            ])
            let issues = page["issues"] as? [[String: Any]] ?? []
            for i in issues {
                let f = i["fields"] as? [String: Any] ?? [:]
                // The board shows Epics (and anything above them) as lanes/filters, not as cards: leave them out.
                let type = f["issuetype"] as? [String: Any]
                if (type?["hierarchyLevel"] as? Int ?? 0) > 0 || (type?["name"] as? String)?.caseInsensitiveCompare("Epic") == .orderedSame { continue }
                let st = f["status"] as? [String: Any]
                let cat = (st?["statusCategory"] as? [String: Any])?["key"] as? String ?? "new"
                let issue = JiraIssue(key: i["key"] as? String ?? "?", summary: f["summary"] as? String ?? "",
                                      status: st?["name"] as? String ?? "", category: cat,
                                      assigneeID: (f["assignee"] as? [String: Any])?["accountId"] as? String,
                                      due: (f["duedate"] as? String).flatMap { Self.day.date(from: $0) })
                sprint.total += 1
                switch cat { case "done": sprint.done += 1; case "indeterminate": sprint.inProgress += 1; default: sprint.todo += 1 }
                if issue.assigneeID == me { sprint.mine.append(issue) }
            }
            start += issues.count
            let total = page["total"] as? Int ?? 0
            if issues.isEmpty || start >= total || start >= 1000 { break }
        }
        // Soonest deadline first; tasks without one go last.
        sprint.mine.sort { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        return sprint
    }

    /// Comments from the last 3 days that @mention me, newest first.
    func mentions(of me: String) async throws -> [JiraMention] {
        let res = try await send("rest/api/3/search/jql", body: [
            "jql": "updated >= -3d ORDER BY updated DESC",
            "fields": ["summary", "comment"],
            "maxResults": 100,
        ])
        let cutoff = Date().addingTimeInterval(-3 * 86400)
        var out: [JiraMention] = []
        for i in res["issues"] as? [[String: Any]] ?? [] {
            let f = i["fields"] as? [String: Any] ?? [:]
            let comments = (f["comment"] as? [String: Any])?["comments"] as? [[String: Any]] ?? []
            for c in comments {
                let author = c["author"] as? [String: Any]
                guard author?["accountId"] as? String != me,
                      let created = Self.date(c["created"]), created > cutoff,
                      let body = c["body"], Self.mentions(me, in: body) else { continue }
                out.append(JiraMention(id: c["id"] as? String ?? UUID().uuidString, issueKey: i["key"] as? String ?? "?",
                                       issueSummary: f["summary"] as? String ?? "",
                                       author: author?["displayName"] as? String ?? "Ai đó",
                                       text: Self.plainText(body), created: created))
            }
        }
        return out.sorted { $0.created > $1.created }
    }

    /// True if an ADF document has a mention node for this account.
    static func mentions(_ id: String, in node: Any) -> Bool {
        if let d = node as? [String: Any] {
            if d["type"] as? String == "mention", (d["attrs"] as? [String: Any])?["id"] as? String == id { return true }
            return (d["content"] as? [Any])?.contains { mentions(id, in: $0) } ?? false
        }
        if let a = node as? [Any] { return a.contains { mentions(id, in: $0) } }
        return false
    }

    static func plainText(_ node: Any) -> String {
        var parts: [String] = []
        func walk(_ n: Any) {
            guard let d = n as? [String: Any] else { (n as? [Any])?.forEach(walk); return }
            if let t = d["text"] as? String { parts.append(t) }
            if d["type"] as? String == "mention", let t = (d["attrs"] as? [String: Any])?["text"] as? String { parts.append(t) }
            (d["content"] as? [Any])?.forEach(walk)
            if d["type"] as? String == "paragraph" { parts.append(" ") }
        }
        walk(node)
        return parts.joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

// MARK: - Keychain

enum Keychain {
    static func get(service: String, account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ value: String, service: String, account: String) {
        delete(service: service, account: account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8)]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(service: String, account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}
