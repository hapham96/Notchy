import AppKit
import SwiftUI

/// `Notchy preview <dir>` renders every skin with sample data to PNG files,
/// so the UI can be checked without screen recording.
@MainActor
enum PreviewRenderer {
    static func run(dir: String) {
        _ = NSApplication.shared
        NSApp.applicationIconImage = NSImage(contentsOfFile: "Resources/icon-1024.png") ?? NSApp.applicationIconImage
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let music = MusicService()
        music.setPreview(NowPlaying(title: "Hà Nội Mùa Thu", artist: "Lam Phương", album: "Bản tình ca", app: "Spotify",
                                    isPlaying: true, position: 74, duration: 213, artworkURL: "", fetchedAt: Date()),
                         artwork: sampleArt())
        let usage = UsageService()
        var snap = UsageSnapshot()
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date()))!
        let costs = [12.4, 30.1, 8.2, 44.0, 21.7, 36.9, 18.3]
        snap.days = costs.enumerated().map { i, c in
            var d = DayUsage(day: cal.date(byAdding: .day, value: i, to: start)!)
            d.totals.cost = c; d.totals.input = Int(c * 9000); return d
        }
        snap.today.cost = 18.3; snap.today.input = 180_000; snap.today.cacheRead = 21_400_000; snap.today.messages = 212
        snap.week.cost = costs.reduce(0, +); snap.week.cacheRead = 140_000_000; snap.week.output = 900_000
        snap.topProjects = [("rs2-app", 9.12), ("COLORBEE", 6.40), ("chat-hub", 2.78)]
        snap.timeline = [(Date().addingTimeInterval(-3600), 2_000_000), (Date().addingTimeInterval(-86400 * 2), 60_000_000)]
        usage.setPreview(snap)
        let limits = PlanLimitsService()
        let now = Date()
        let l = [
            AccountUsage(id: "claude:a", provider: .claude, name: "ban@congty.com", org: "Công ty", plan: "team",
                         session: LimitWindow(usedPercent: 21, resetsAt: now.addingTimeInterval(3 * 3600 + 720)),
                         week: LimitWindow(usedPercent: 42, resetsAt: now.addingTimeInterval(2.4 * 86400)),
                         extraUsed: 8.05, extraLimit: 55, updatedAt: now, isDefault: true),
            AccountUsage(id: "claude:b", provider: .claude, name: "canhan@gmail.com", org: nil, plan: "pro",
                         session: LimitWindow(usedPercent: 100, resetsAt: now.addingTimeInterval(1800)),
                         week: LimitWindow(usedPercent: 15, resetsAt: now.addingTimeInterval(5 * 86400)), updatedAt: now),
            AccountUsage(id: "codex", provider: .codex, name: "Codex", org: nil, plan: "team",
                         session: LimitWindow(usedPercent: 1, resetsAt: now.addingTimeInterval(-86400)),
                         week: LimitWindow(usedPercent: 5, resetsAt: now.addingTimeInterval(-3600)), updatedAt: now.addingTimeInterval(-86400 * 3)),
        ]
        var before = l; before[0].extraUsed = 7.63
        limits.setPreview(l.enumerated().map { i, a in var a = a; if i == 0 { a.session?.usedPercent = 100 }; return a }, previous: before)
        let system = SystemService()
        let jira = JiraService()
        let day: (Int) -> Date = { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: now))! }
        jira.setPreview(
            config: JiraConfig(site: "congty.atlassian.net", email: "ban@congty.com"),
            sprint: JiraSprint(name: "RS2 Sprint S85", goal: "v2.14 release", start: day(-9), end: day(4),
                               total: 42, todo: 11, inProgress: 14, done: 17, mine: [
                                JiraIssue(key: "RS2-1874", summary: "Sync lỗi khi đổi múi giờ trên iPad", status: "In Progress", category: "indeterminate", due: day(-1)),
                                JiraIssue(key: "RS2-1902", summary: "Thêm bản dịch tiếng Pháp cho màn hình Settings", status: "In Review", category: "indeterminate", due: day(1)),
                                JiraIssue(key: "RS2-1911", summary: "Kiểm thử luồng thanh toán mới", status: "In Progress", category: "indeterminate", due: day(3)),
                                JiraIssue(key: "RS2-1920", summary: "Viết test case cho báo cáo", status: "To Do", category: "new", due: nil),
                                JiraIssue(key: "RS2-1850", summary: "Fix crash", status: "Done", category: "done", due: nil),
                               ]),
            mentions: [
                JiraMention(id: "1", issueKey: "RS2-1902", issueSummary: "Bản dịch tiếng Pháp", author: "Minh Tran",
                            text: "@Ha Pham nhờ chị review lại key settings.title nhé", created: now.addingTimeInterval(-600)),
                JiraMention(id: "2", issueKey: "RS2-1874", issueSummary: "Sync lỗi", author: "Lan Nguyen",
                            text: "@Ha Pham bản build 2.14.3 đã fix, test lại giúp em", created: now.addingTimeInterval(-3 * 3600)),
            ], unread: ["1"])
        jira.setPreviewTokenAlert(JiraTokenAlert(level: .expiring, expires: day(2)))

        renderPets(dir: dir)

        for id in SkinID.allCases {
            let theme = ThemeStore()
            theme.id = id
            var panels: [AnyView] = []
            for tab in [Tab.music, .claude, .jira, .system, .looks] {
                let state = AppState()
                state.expanded = true
                state.notchSize = CGSize(width: 185, height: 32)
                state.tab = tab
                panels.append(AnyView(panel(state: state, approvals: ApprovalCenter(), music: music, usage: usage,
                                            limits: limits, system: system, theme: theme, jira: jira)))
            }
            let state = AppState(); state.expanded = true; state.notchSize = CGSize(width: 185, height: 32)
            let ap = ApprovalCenter()
            ap.setPreview(ApprovalRequest(fd: -1, toolName: "Bash",
                                          toolInput: ["command": "rm -rf build && npm run dev", "description": "Clean and start dev server"],
                                          cwd: "/Users/you/projects/demo", suggestions: [1]))
            panels.append(AnyView(panel(state: state, approvals: ap, music: music, usage: usage, limits: limits, system: system, theme: theme, jira: jira)))

            for multi in [false, true] {
                let qs = AppState(); qs.expanded = true; qs.notchSize = CGSize(width: 185, height: 32)
                let qa = ApprovalCenter()
                let opts: [[String: Any]] = [
                    ["label": "SwiftUI", "description": "Giao diện khai báo, hợp với notch"],
                    ["label": "AppKit", "description": "Kiểm soát cửa sổ chi tiết hơn"],
                    ["label": "Cả hai", "description": "SwiftUI cho view, AppKit cho panel"],
                ]
                qa.setPreview(ApprovalRequest(fd: -1, toolName: "AskUserQuestion", toolInput: ["questions": [
                    ["question": "Bạn muốn dựng giao diện bằng gì?", "header": "UI", "multiSelect": false, "options": opts],
                    ["question": "Cần những tab nào?", "header": "Tabs", "multiSelect": true, "options": opts + [["label": "Hệ thống", "description": "CPU, RAM, pin"]]],
                ]], cwd: "/Users/you/projects/demo", suggestions: []), questionIndex: multi ? 1 : 0, picked: multi ? [0, 2] : [])
                panels.append(AnyView(panel(state: qs, approvals: qa, music: music, usage: usage, limits: limits, system: system, theme: theme, jira: jira)))
            }

            let sheet = VStack(spacing: 18) { ForEach(0..<panels.count, id: \.self) { panels[$0] } }
                .padding(24)
                .background(LinearGradient(colors: [Color(white: 0.55), Color(white: 0.35)], startPoint: .top, endPoint: .bottom))
            let r = ImageRenderer(content: sheet)
            r.scale = 1.5
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("skin-\(id.rawValue).png"))
                print("skin-\(id.rawValue).png")
            }
        }
    }

    static func renderPets(dir: String) {
        let states: [(String, Bool, Bool, Bool, Bool, Double)] = [   // label, asleep, playing, headphones, happy/alert, t
            ("Bình thường", false, false, false, false, 0.5),
            ("Nghe nhạc", false, true, true, false, 0.25),
            ("Ngủ", true, false, false, false, 0.5),
            ("Claude hỏi", false, false, false, true, 0.5),
        ]
        let agentStates: [(String, AgentSnapshot, AgentKind?)] = [
            ("Đang làm", AgentSnapshot(busy: true, kind: .antigravity, tool: "terminal"), nil),
            ("Đang nghĩ", AgentSnapshot(busy: true, kind: .claude, tool: "ellipsis"), nil),
            ("Xong", AgentSnapshot(), .antigravity),
        ]
        let sheet = VStack(alignment: .leading, spacing: 10) {
            ForEach(SkinID.allCases) { id in
                let k = Skin.of(id)
                HStack(spacing: 18) {
                    Text(k.name + " · " + id.petName).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).frame(width: 120, alignment: .leading)
                    ForEach(0..<states.count, id: \.self) { i in
                        let st = states[i]
                        VStack(spacing: 2) {
                            PetStage(kind: id, skin: k, t: st.5, look: CGVector(dx: 0.6, dy: 0.4), asleep: st.1, playing: st.2,
                                     headphones: st.3, happy: false, alert: st.4, dragging: false)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.2)))
                            Text(st.0).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    ForEach(0..<agentStates.count, id: \.self) { i in
                        let st = agentStates[i]
                        VStack(spacing: 2) {
                            PetStage(kind: id, skin: k, t: 0.3, look: CGVector(dx: 0, dy: 0.5), asleep: false, playing: false,
                                     headphones: false, happy: st.2 != nil, alert: false, dragging: false,
                                     agent: st.1, done: st.2)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.2)))
                            Text(st.0).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
        }
        .padding(20).background(Color(white: 0.1))
        let r = ImageRenderer(content: sheet)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("pets.png"))
            print("pets.png")
        }
    }

    static func panel(state: AppState, approvals: ApprovalCenter, music: MusicService, usage: UsageService,
                      limits: PlanLimitsService, system: SystemService, theme: ThemeStore, jira: JiraService) -> some View {
        RootView()
            .environmentObject(state).environmentObject(music).environmentObject(usage)
            .environmentObject(limits).environmentObject(system).environmentObject(approvals).environmentObject(theme)
            .environmentObject(PetModel()).environmentObject(jira)
    }

    static func sampleArt() -> NSImage {
        let img = NSImage(size: NSSize(width: 300, height: 300))
        img.lockFocus()
        NSGradient(colors: [NSColor(red: 0.95, green: 0.55, blue: 0.3, alpha: 1), NSColor(red: 0.55, green: 0.2, blue: 0.6, alpha: 1)])!
            .draw(in: NSRect(x: 0, y: 0, width: 300, height: 300), angle: -60)
        NSColor(white: 1, alpha: 0.85).setFill()
        NSBezierPath(ovalIn: NSRect(x: 90, y: 110, width: 120, height: 120)).fill()
        NSColor(red: 0.2, green: 0.1, blue: 0.3, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 300, height: 70)).fill()
        img.unlockFocus()
        return img
    }
}
