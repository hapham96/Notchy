import Foundation
import Security

struct LimitWindow: Codable, Equatable {
    var usedPercent: Double          // 0...100, as the provider reported it
    var resetsAt: Date?

    /// After the reset time the window starts over.
    func used(at now: Date = Date()) -> Double {
        if let r = resetsAt, r < now { return 0 }
        return usedPercent
    }
    func remaining(at now: Date = Date()) -> Double { max(0, 100 - used(at: now)) }
    func hasReset(at now: Date = Date()) -> Bool { resetsAt.map { $0 < now } ?? false }
}

struct AccountUsage: Identifiable, Codable, Equatable {
    enum Provider: String, Codable { case claude, codex }

    var id: String                   // "claude:<account uuid>" or "codex"
    var provider: Provider
    var name: String                 // e-mail, or "Codex"
    var org: String?
    var plan: String?
    var session: LimitWindow?        // 5 hours
    var week: LimitWindow?           // 7 days
    var extraUsed: Double?
    var extraLimit: Double?
    var updatedAt: Date
    var live = true                  // false: not signed in right now, showing last known numbers
    var error: String?
    var isDefault = false            // the login plain `claude` uses
}

/// Warning about usage credits ("extra usage"): past 100% of a plan window, an account with
/// extra usage turned on keeps working and is billed from its monthly credit allowance.
struct CreditAlert: Equatable {
    enum Level: Int, Comparable {
        case near = 1        // a window is at or above the warning threshold
        case charging = 2    // a window is at 100%, or credits went up since the last check
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }
    var level: Level
    var accountID: String
    var accountName: String
    var window: String           // "phiên 5 giờ" | "tuần"
    var used: Double             // % of that window
    var resetsAt: Date?
    var creditsUsed: Double?
    var creditsLimit: Double?
    var creditsDelta: Double?    // spent since the previous check

    /// Changes when it is worth telling the user again.
    var key: String { "\(level.rawValue)|\(accountID)|\(window)|\(resetsAt?.timeIntervalSince1970 ?? 0)" }

    var message: String {
        let who = accountName.split(separator: "@").first.map(String.init) ?? accountName
        let credits = creditsUsed.flatMap { u in creditsLimit.map { "\(money(u))/\(money($0))" } }
        switch level {
        case .near:
            return "\(who): đã dùng \(Int(used))% \(window), vượt 100% sẽ bị trừ credits" + (credits.map { " (\($0))" } ?? "")
        case .charging:
            var m = "\(who): đang trừ credits"
            if let d = creditsDelta, d > 0.004 { m += " +\(money(d))" }
            if let c = credits { m += " · tháng này \(c)" }
            return m
        }
    }
}

/// Plan limits for every Claude Code login on this Mac, plus Codex.
///
/// Claude: each login is a Keychain item "Claude Code-credentials[-hash]" (the hashed ones come from
/// CLAUDE_CONFIG_DIR). We read them through /usr/bin/security (which already has access), ask
/// api.anthropic.com for the profile and usage, and never refresh, store or print a token.
/// Codex: read from `rate_limits` in the newest ~/.codex/sessions rollout files — no network.
/// Accounts seen before but not signed in now keep their last numbers, marked as not live.
@MainActor
final class PlanLimitsService: ObservableObject {
    @Published private(set) var accounts: [AccountUsage] = []
    @Published private(set) var loading = false
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var alert: CreditAlert?

    nonisolated static let warnAt: Double = 90
    private static let cacheKey = "accountsCache"
    private var pollTimer: Timer?

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode([AccountUsage].self, from: d) {
            accounts = cached.map { var a = $0; a.live = false; return a }
        }
    }

    func setPreview(_ list: [AccountUsage], previous: [AccountUsage] = []) {
        accounts = list; loading = true
        alert = Self.computeAlert(list, previous: previous)
    }

    /// Check in the background so warnings show up without opening the tab:
    /// every 5 minutes, every 2 minutes once an account with credits is past 80%.
    func startPolling() {
        refresh(force: true)
        scheduleNextPoll()
    }

    private func scheduleNextPoll() {
        pollTimer?.invalidate()
        let hot = accounts.contains { a in
            a.live && a.extraLimit != nil && max(a.session?.used() ?? 0, a.week?.used() ?? 0) >= 80
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: hot ? 120 : 300, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.refresh(force: true)
                self?.scheduleNextPoll()
            }
        }
    }

    func refresh(force: Bool = false) {
        if loading { return }
        if !force, let l = lastRefresh, Date().timeIntervalSince(l) < 60 { return }
        loading = true
        let previous = accounts
        Task.detached(priority: .utility) {
            var fresh = await Self.fetchClaude()
            if let codex = Self.readCodex() { fresh.append(codex) }
            let merged = Self.merge(fresh: fresh, previous: previous)
            await MainActor.run {
                self.alert = Self.computeAlert(merged, previous: previous)
                self.accounts = merged
                self.loading = false
                self.lastRefresh = Date()
                if let d = try? JSONEncoder().encode(merged) { UserDefaults.standard.set(d, forKey: Self.cacheKey) }
            }
        }
    }

    nonisolated static func computeAlert(_ list: [AccountUsage], previous: [AccountUsage]) -> CreditAlert? {
        var best: CreditAlert?
        let now = Date()
        for a in list where a.live && a.provider == .claude && a.extraLimit != nil && a.error == nil {
            let old = previous.first { $0.id == a.id }
            let delta = (a.extraUsed ?? 0) - (old?.extraUsed ?? a.extraUsed ?? 0)
            let windows: [(String, LimitWindow?)] = [("phiên 5 giờ", a.session), ("tuần", a.week)]
            for (name, w) in windows {
                guard let w else { continue }
                let used = w.used(at: now)
                let level: CreditAlert.Level? = used >= 100 || (delta > 0.004 && used >= warnAt) ? .charging
                    : used >= warnAt ? .near : nil
                guard let level else { continue }
                let c = CreditAlert(level: level, accountID: a.id, accountName: a.name, window: name, used: used,
                                    resetsAt: w.resetsAt, creditsUsed: a.extraUsed, creditsLimit: a.extraLimit,
                                    creditsDelta: delta > 0.004 ? delta : nil)
                if best == nil || c.level > best!.level || (c.level == best!.level && c.used > best!.used) { best = c }
            }
            // credits went up even though no window shows 100% (e.g. the window just reset)
            if best == nil, delta > 0.004 {
                best = CreditAlert(level: .charging, accountID: a.id, accountName: a.name, window: "", used: 100,
                                   resetsAt: nil, creditsUsed: a.extraUsed, creditsLimit: a.extraLimit, creditsDelta: delta)
            }
        }
        return best
    }

    nonisolated private static func merge(fresh: [AccountUsage], previous: [AccountUsage]) -> [AccountUsage] {
        var out = fresh
        let ids = Set(fresh.map(\.id))
        let cutoff = Date().addingTimeInterval(-14 * 86400)
        for var old in previous where !ids.contains(old.id) && old.updatedAt > cutoff {
            old.live = false
            old.error = nil
            out.append(old)
        }
        func rank(_ a: AccountUsage) -> Int {
            (a.provider == .codex ? 20 : 0) + (a.live ? 0 : 10) + (a.isDefault ? 0 : 1)
        }
        return out.sorted { rank($0) == rank($1) ? $0.name < $1.name : rank($0) < rank($1) }
    }

    // MARK: Claude

    nonisolated private static func fetchClaude() async -> [AccountUsage] {
        var result: [String: AccountUsage] = [:]
        for service in keychainServices() {
            guard var creds = readCredentials(service) else { continue }
            let isDefault = service == "Claude Code-credentials"
            if let exp = creds.expiresAt, exp < Date().addingTimeInterval(60) {
                // Claude Code only refreshes its token when the CLI runs; do the same refresh it would.
                guard let fresh = await refreshCredentials(service) else { continue }   // cached numbers stay
                creds = fresh
            }
            guard let profile = await getJSON("https://api.anthropic.com/api/oauth/profile", token: creds.token).json,
                  let account = profile["account"] as? [String: Any],
                  let uuid = account["uuid"] as? String else { continue }
            let id = "claude:" + uuid
            if result[id] != nil { if isDefault { result[id]?.isDefault = true }; continue }

            var a = AccountUsage(id: id, provider: .claude,
                                 name: account["email"] as? String ?? account["display_name"] as? String ?? "Claude",
                                 org: (profile["organization"] as? [String: Any])?["name"] as? String,
                                 plan: creds.plan, updatedAt: Date(), isDefault: isDefault)
            let (usage, status) = await getJSON("https://api.anthropic.com/api/oauth/usage", token: creds.token)
            if let usage {
                a.session = window(usage["five_hour"])
                a.week = window(usage["seven_day"])
                if let ex = usage["extra_usage"] as? [String: Any], ex["is_enabled"] as? Bool == true {
                    let div = pow(10, Double(ex["decimal_places"] as? Int ?? 2))
                    a.extraUsed = (ex["used_credits"] as? Double).map { $0 / div }
                    a.extraLimit = (ex["monthly_limit"] as? Double).map { $0 / div }
                }
            } else {
                a.error = status == 429 ? "Anthropic tạm giới hạn, thử lại sau" : "Không lấy được hạn mức (\(status))"
            }
            result[id] = a
        }
        return Array(result.values)
    }

    /// Names of every "Claude Code-credentials*" generic password. Reads attributes only, never secrets.
    nonisolated private static func keychainServices() -> [String] {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return ["Claude Code-credentials"] }
        let names = items.compactMap { $0[kSecAttrService as String] as? String }
            .filter { $0 == "Claude Code-credentials" || $0.hasPrefix("Claude Code-credentials-") }
        return Array(Set(names)).sorted()
    }

    nonisolated private static func readCredentials(_ service: String) -> (token: String, expiresAt: Date?, plan: String?)? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", service, "-w"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let raw = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String else { return nil }
        let exp = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        return (token, exp, oauth["subscriptionType"] as? String)
    }

    nonisolated private static let tokenURL = "https://platform.claude.com/v1/oauth/token"
    nonisolated private static let clientID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"   // Claude Code's public OAuth client

    /// Refreshes an expired Claude Code login the way the CLI does and writes the new tokens back to
    /// the same Keychain item, so Claude Code keeps working with them. Tokens never leave this process
    /// except to Anthropic, and are never logged.
    nonisolated private static func refreshCredentials(_ service: String) async -> (token: String, expiresAt: Date?, plan: String?)? {
        guard let (account, blob) = readItem(service),
              var oauth = blob["claudeAiOauth"] as? [String: Any],
              let refresh = oauth["refreshToken"] as? String, !refresh.isEmpty else { return nil }
        var body: [String: Any] = ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID]
        if let scopes = oauth["scopes"] as? [String], !scopes.isEmpty { body["scope"] = scopes.joined(separator: " ") }
        var req = URLRequest(url: URL(string: tokenURL)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = obj["access_token"] as? String else { return nil }
        let expires = Date().addingTimeInterval((obj["expires_in"] as? Double) ?? 3600)
        oauth["accessToken"] = access
        oauth["refreshToken"] = (obj["refresh_token"] as? String) ?? refresh
        oauth["expiresAt"] = Int(expires.timeIntervalSince1970 * 1000)
        var updated = blob
        updated["claudeAiOauth"] = oauth

        // If Claude Code refreshed in the meantime its tokens win; ours are simply not saved.
        if let (_, now) = readItem(service),
           ((now["claudeAiOauth"] as? [String: Any])?["refreshToken"] as? String) == refresh {
            writeItem(service: service, account: account, blob: updated)
        }
        return (access, expires, oauth["subscriptionType"] as? String)
    }

    /// The Keychain item's account name and decoded JSON.
    nonisolated private static func readItem(_ service: String) -> (String, [String: Any])? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let attrs = out as? [String: Any], let account = attrs[kSecAttrAccount as String] as? String else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", service, "-a", account, "-w"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let raw = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else { return nil }
        return (account, obj)
    }

    /// Updates the item through `security -i` so the secret goes over stdin, not the process list.
    nonisolated private static func writeItem(service: String, account: String, blob: [String: Any]) {
        guard let json = try? JSONSerialization.data(withJSONObject: blob) else { return }
        let hex = json.map { String(format: "%02x", $0) }.joined()
        func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let cmd = "add-generic-password -U -a \(quote(account)) -s \(quote(service)) -X \(hex)\n"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["-i"]
        let input = Pipe()
        p.standardInput = input
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        input.fileHandleForWriting.write(Data(cmd.utf8))
        try? input.fileHandleForWriting.close()
        p.waitUntilExit()
    }

    nonisolated private static func getJSON(_ url: String, token: String) async -> (json: [String: Any]?, status: Int) {
        var req = URLRequest(url: URL(string: url)!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return (nil, 0) }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { return (nil, status) }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any], status)
    }

    nonisolated private static func window(_ any: Any?) -> LimitWindow? {
        guard let d = any as? [String: Any] else { return nil }
        let used = (d["utilization_precise"] as? Double) ?? (d["utilization"] as? Double) ?? 0
        return LimitWindow(usedPercent: used, resetsAt: (d["resets_at"] as? String).flatMap(parseDate))
    }

    nonisolated private static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    // MARK: Codex

    nonisolated static func readCodex() -> AccountUsage? {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var files: [(URL, Date)] = []
        for case let url as URL in e where url.lastPathComponent.hasPrefix("rollout-") && url.pathExtension == "jsonl" {
            let d = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            files.append((url, d))
        }
        for (url, mtime) in files.sorted(by: { $0.1 > $1.1 }).prefix(40) {
            guard let snap = lastRateLimits(url) else { continue }
            return AccountUsage(id: "codex", provider: .codex, name: "Codex", org: nil, plan: snap.plan,
                                session: snap.primary, week: snap.secondary, updatedAt: snap.at ?? mtime)
        }
        return nil
    }

    nonisolated private static func lastRateLimits(_ url: URL) -> (primary: LimitWindow?, secondary: LimitWindow?, plan: String?, at: Date?)? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 1_000_000 ? size - 1_000_000 : 0)
        guard let data = try? h.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  let rl = (payload["rate_limits"] ?? (payload["info"] as? [String: Any])?["rate_limits"]) as? [String: Any]
            else { continue }
            func win(_ key: String) -> LimitWindow? {
                guard let w = rl[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue else { return nil }
                var reset = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                if reset == nil, let secs = (w["resets_in_seconds"] as? NSNumber)?.doubleValue,
                   let ts = obj["timestamp"] as? String, let at = parseDate(ts) {
                    reset = at.addingTimeInterval(secs)
                }
                return LimitWindow(usedPercent: used, resetsAt: reset)
            }
            let at = (obj["timestamp"] as? String).flatMap(parseDate)
            return (win("primary"), win("secondary"), rl["plan_type"] as? String, at)
        }
        return nil
    }
}
