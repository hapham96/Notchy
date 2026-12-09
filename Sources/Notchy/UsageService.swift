import Foundation

struct UsageTotals {
    var input = 0, output = 0, cacheWrite = 0, cacheRead = 0
    var cost = 0.0
    var messages = 0
    var tokens: Int { input + output + cacheWrite + cacheRead }

    mutating func add(_ e: UsageEntry) {
        input += e.input; output += e.output; cacheWrite += e.cacheWrite; cacheRead += e.cacheRead
        cost += e.cost; messages += 1
    }
}

struct UsageEntry {
    let date: Date
    let model: String
    let project: String
    let input: Int, output: Int, cacheWrite: Int, cacheRead: Int
    let cost: Double
}

struct DayUsage: Identifiable {
    let day: Date
    var totals = UsageTotals()
    var id: Date { day }
}

struct UsageSnapshot {
    var block = UsageTotals()
    var blockStart: Date?
    var blockEnd: Date?
    var today = UsageTotals()
    var week = UsageTotals()
    var days: [DayUsage] = []
    var topProjects: [(name: String, cost: Double)] = []
    var timeline: [(date: Date, tokens: Int)] = []   // sorted, last 8 days
    var updated = Date()

    func tokens(since start: Date) -> Int {
        timeline.reduce(0) { $1.date >= start ? $0 + $1.tokens : $0 }
    }
}

/// Reads Claude Code session logs (~/.claude/projects/**/*.jsonl) on this Mac.
/// No network. Costs are estimates from public per-token prices.
@MainActor
final class UsageService: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var loading = false

    private let queue = DispatchQueue(label: "notchy.usage", qos: .utility)
    nonisolated(unsafe) private var fileCache: [String: (mtime: Date, size: Int, entries: [String: UsageEntry])] = [:]

    func setPreview(_ s: UsageSnapshot) { snapshot = s; loading = true }

    func refresh() {
        guard !loading else { return }
        loading = true
        queue.async { [self] in
            let snap = self.compute()
            DispatchQueue.main.async {
                self.snapshot = snap
                self.loading = false
            }
        }
    }

    nonisolated private func compute() -> UsageSnapshot {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let now = Date()
        let cutoff = now.addingTimeInterval(-8 * 86400)
        var all: [String: UsageEntry] = [:]
        var seen = Set<String>()

        if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) {
            for case let url as URL in e where url.pathExtension == "jsonl" {
                let rv = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                guard let mtime = rv?.contentModificationDate, mtime >= cutoff else { continue }
                let size = rv?.fileSize ?? 0
                let path = url.path
                seen.insert(path)
                let entries: [String: UsageEntry]
                if let c = fileCache[path], c.mtime == mtime, c.size == size {
                    entries = c.entries
                } else {
                    entries = Self.parse(url)
                    fileCache[path] = (mtime, size, entries)
                }
                all.merge(entries) { a, _ in a }   // dedupe by message id + request id
            }
        }
        fileCache = fileCache.filter { seen.contains($0.key) }

        let sorted = all.values.filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
        var snap = UsageSnapshot()
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let startWeek = cal.date(byAdding: .day, value: -6, to: startToday)!

        snap.days = (0..<7).map { DayUsage(day: cal.date(byAdding: .day, value: $0, to: startWeek)!) }
        var projects: [String: Double] = [:]

        // 5-hour blocks, same idea as ccusage: a block starts at the hour of its
        // first message and lasts 5h; a 5h gap also starts a new block.
        var blockStart: Date?
        var lastDate: Date?
        var block = UsageTotals()

        for e in sorted {
            if let bs = blockStart, let ld = lastDate,
               e.date < bs.addingTimeInterval(5 * 3600), e.date.timeIntervalSince(ld) < 5 * 3600 {
                block.add(e)
            } else {
                blockStart = cal.dateInterval(of: .hour, for: e.date)?.start ?? e.date
                block = UsageTotals()
                block.add(e)
            }
            lastDate = e.date

            if e.date >= startWeek {
                snap.week.add(e)
                let idx = cal.dateComponents([.day], from: startWeek, to: cal.startOfDay(for: e.date)).day ?? 0
                if snap.days.indices.contains(idx) { snap.days[idx].totals.add(e) }
            }
            if e.date >= startToday {
                snap.today.add(e)
                projects[e.project, default: 0] += e.cost
            }
        }
        if let bs = blockStart, now < bs.addingTimeInterval(5 * 3600) {
            snap.block = block
            snap.blockStart = bs
            snap.blockEnd = bs.addingTimeInterval(5 * 3600)
        }
        snap.timeline = sorted.map { ($0.date, $0.input + $0.output + $0.cacheWrite + $0.cacheRead) }
        snap.topProjects = projects.sorted { $0.value > $1.value }.prefix(3).map { ($0.key, $0.value) }
        snap.updated = now
        return snap
    }

    nonisolated private static func parse(_ url: URL) -> [String: UsageEntry] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [:] }
        let needle = Data("\"usage\"".utf8)
        var out: [String: UsageEntry] = [:]
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        for line in data.split(separator: 0x0A) where line.range(of: needle) != nil {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  obj["type"] as? String == "assistant",
                  let msg = obj["message"] as? [String: Any],
                  let usage = msg["usage"] as? [String: Any],
                  let ts = obj["timestamp"] as? String,
                  let date = iso.date(from: ts) ?? isoPlain.date(from: ts) else { continue }
            let model = msg["model"] as? String ?? ""
            if model.hasPrefix("<") { continue }  // <synthetic>
            let key = "\(msg["id"] as? String ?? UUID().uuidString):\(obj["requestId"] as? String ?? "")"
            let i = usage["input_tokens"] as? Int ?? 0
            let o = usage["output_tokens"] as? Int ?? 0
            let cw = usage["cache_creation_input_tokens"] as? Int ?? 0
            let cr = usage["cache_read_input_tokens"] as? Int ?? 0
            // Cache writes: 5-minute TTL bills 1.25x input, 1-hour TTL bills 2x.
            // Claude Code mostly writes 1h cache, so the split matters.
            let cc = usage["cache_creation"] as? [String: Any]
            let cw1h = min(cc?["ephemeral_1h_input_tokens"] as? Int ?? 0, cw)
            let cw5m = cw - cw1h
            let p = price(model)
            let speed = (usage["speed"] as? String) == "fast" ? 2.0 : 1.0
            let cost = speed * (Double(i) * p.input + Double(o) * p.output
                                + Double(cw5m) * p.input * 1.25 + Double(cw1h) * p.input * 2
                                + Double(cr) * p.cacheRead) / 1_000_000
            let cwd = obj["cwd"] as? String ?? ""
            out[key] = UsageEntry(date: date, model: model, project: (cwd as NSString).lastPathComponent,
                                  input: i, output: o, cacheWrite: cw, cacheRead: cr, cost: cost)
        }
        return out
    }

    /// USD per million tokens: input, output, cache read. Public API list prices.
    nonisolated static func price(_ model: String) -> (input: Double, output: Double, cacheRead: Double) {
        let m = model.lowercased()
        func std(_ i: Double, _ o: Double) -> (Double, Double, Double) { (i, o, i * 0.1) }
        if m.contains("opus") {
            if m.contains("opus-5-5") { return (4, 20, 0.20) }
            if m.contains("claude-3") || m.contains("opus-4-1") || m.contains("opus-4-2025") { return std(15, 75) }
            return std(5, 25)   // Opus 5, 4.8, 4.7, 4.6, 4.5
        }
        if m.contains("fable") || m.contains("mythos") {
            if m.contains("5-2") { return (8, 40, 0.20) }
            return std(10, 50)  // 5, 5.1
        }
        if m.contains("haiku") {
            if m.contains("haiku-5-5") { return std(0.1, 0.5) }
            if m.contains("3-5-haiku") || m.contains("haiku-3-5") { return std(0.8, 4) }
            if m.contains("3-haiku") { return std(0.25, 1.25) }
            return std(1, 5)
        }
        if m.contains("sonnet-5-5") { return (2, 10, 0.10) }
        if m.contains("sonnet-5") { return std(2, 10) }
        return std(3, 15)  // sonnet 4.x & unknown
    }
}
