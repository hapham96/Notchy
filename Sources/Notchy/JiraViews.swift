import SwiftUI

struct JiraTab: View {
    @EnvironmentObject var jira: JiraService
    @Environment(\.skin) var k

    var body: some View {
        Group {
            if !jira.configured {
                VStack(spacing: 10) {
                    Placeholder(icon: "checklist", title: "Chưa kết nối Jira",
                                subtitle: "Theo dõi sprint của board RVD (rs2-dev), task của bạn và ai nhắc đến bạn.\nCần site, e-mail và API token Atlassian.")
                    ActionButton(title: "Kết nối Jira", key: nil, prominent: true) { jira.showSetup() }
                }
            } else {
                content
            }
        }
        .onAppear { jira.refresh() }
        // Pointer on the tab = seen. A notch opened by a new mention keeps them unread until then.
        .onHover { inside in
            guard inside, !jira.unread.isEmpty else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { jira.markAllRead() }
        }
    }

    var content: some View {
        let s = jira.sprint
        return VStack(alignment: .leading, spacing: 8) {
            if let t = jira.tokenAlert { TokenBanner(alert: t) }
            header(s)
            if let s {
                HStack(spacing: 8) {
                    JiraStat(icon: "tray", title: "Todo sprint", value: "\(s.todo)", sub: "/ \(s.total) task", color: k.dim)
                    JiraStat(icon: "person.fill", title: "Giao cho tôi", value: "\(s.mine.count)",
                             sub: "\(s.myTodo) todo · \(s.myDone) xong", color: k.accent)
                    JiraStat(icon: "hammer.fill", title: "Tôi đang làm", value: "\(s.myDoing.count)",
                             sub: overdueText(s), color: s.myDoing.contains(where: overdue) ? k.bad : k.warn)
                    JiraStat(icon: "at", title: "Nhắc đến tôi", value: "\(jira.mentions.count)", sub: "3 ngày qua", color: .blue)
                }
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        SkinLabel(text: "Đang làm · hạn", size: 8.5)
                        let doing = s.myDoing.isEmpty ? Array(s.mine.filter { $0.category == "new" }.prefix(3)) : Array(s.myDoing.prefix(3))
                        if doing.isEmpty {
                            Text("Không có task nào đang mở").font(k.font(10.5)).foregroundStyle(k.dim)
                        }
                        ForEach(doing) { IssueRow(issue: $0, sprintEnd: s.end) }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 4) {
                        SkinLabel(text: "Nhắc đến bạn", size: 8.5)
                        if jira.mentions.isEmpty {
                            Text("Chưa ai nhắc đến bạn").font(k.font(10.5)).foregroundStyle(k.dim)
                        }
                        ForEach(jira.mentions.prefix(3)) { MentionRow(mention: $0, unread: jira.unread.contains($0.id)) }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                Text(jira.loading ? "Đang tải sprint…" : (jira.error ?? "Chưa có dữ liệu"))
                    .font(k.font(11)).foregroundStyle(k.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder func header(_ s: JiraSprint?) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                SkinLabel(text: "Board " + (jira.boardName ?? jira.config?.board ?? ""), size: 8.5)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(s?.name ?? "—").font(k.font(16, .bold)).lineLimit(1)
                    if let g = s?.goal, !g.isEmpty { Text(g).font(k.font(10)).foregroundStyle(k.dim).lineLimit(1) }
                }
            }
            .onTapGesture { if let u = jira.boardURL() { NSWorkspace.shared.open(u) } }
            .help("Mở board trên Jira")
            Spacer(minLength: 6)
            if let s, let end = s.end {
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 4) {
                        Text("Deadline").font(k.font(9)).foregroundStyle(k.dim)
                        Text(dayText(end)).font(k.font(12, .bold))
                        Text(left(end)).font(k.font(10, .semibold)).foregroundStyle(daysLeft(end) <= 2 ? k.bad : k.dim)
                    }
                    HStack(spacing: 6) {
                        Text("xong \(s.done)/\(s.total)").font(k.font(9)).foregroundStyle(k.dim).monospacedDigit()
                        SkinBar(fraction: s.total > 0 ? Double(s.done) / Double(s.total) : 0, color: k.good, height: 4)
                            .frame(width: 120)
                    }
                }
            }
            VStack(spacing: 6) {
                Button { jira.refresh(force: true) } label: {
                    if jira.loading { ProgressView().controlSize(.mini) } else { SkinIcon(symbol: "arrow.clockwise", size: 10) }
                }.buttonStyle(.plain).foregroundStyle(k.dim).help(jira.error ?? "Làm mới")
                Button { jira.showSetup() } label: { SkinIcon(symbol: "gearshape", size: 10) }
                    .buttonStyle(.plain).foregroundStyle(k.dim).help("Cài đặt Jira")
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let e = jira.error, s != nil {
                Text(e).font(k.font(8.5)).foregroundStyle(k.warn).lineLimit(1).offset(y: 10)
            }
        }
    }

    func overdue(_ i: JiraIssue) -> Bool { i.due.map { $0 < Calendar.current.startOfDay(for: Date()) } ?? false }
    func overdueText(_ s: JiraSprint) -> String {
        let n = s.myDoing.filter(overdue).count
        return n > 0 ? "\(n) quá hạn" : "\(s.myDoing.filter { $0.due != nil }.count) có hạn"
    }
    func daysLeft(_ d: Date) -> Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: d)).day ?? 0
    }
    func left(_ d: Date) -> String {
        let n = daysLeft(d)
        return n < 0 ? "trễ \(-n) ngày" : n == 0 ? "hôm nay" : "còn \(n) ngày"
    }
}

func dayText(_ d: Date) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "vi_VN"); f.dateFormat = "dd/MM"
    return weekday(d) + " " + f.string(from: d)
}

struct JiraStat: View {
    let icon: String, title: String, value: String, sub: String
    let color: Color
    @Environment(\.skin) var k
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                SkinIcon(symbol: icon, size: 9).foregroundStyle(color)
                SkinLabel(text: title, size: 8.5)
            }
            Text(value).font(k.font(18, .bold)).monospacedDigit()
            Text(sub).font(k.font(9)).foregroundStyle(k.dim).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .skinCard(padding: 7)
    }
}

struct IssueRow: View {
    let issue: JiraIssue
    let sprintEnd: Date?
    @EnvironmentObject var jira: JiraService
    @Environment(\.skin) var k
    @State private var hover = false

    var body: some View {
        Button { if let u = jira.url(for: issue.key) { NSWorkspace.shared.open(u) } } label: {
            HStack(spacing: 6) {
                Text(issue.key).font(k.font(9.5, .bold)).foregroundStyle(k.accent).lineLimit(1).fixedSize()
                Text(issue.summary).font(k.font(10.5)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 2)
                Text(dueText).font(k.font(9, .semibold)).foregroundStyle(dueColor).fixedSize()
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(k.fg.opacity(hover ? 0.1 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help("\(issue.key) · \(issue.status)\n\(issue.summary)")
    }

    var dueText: String {
        if let d = issue.due { return "hạn " + dayText(d) }
        return issue.status
    }
    var dueColor: Color {
        guard let d = issue.due else { return k.dim }
        let today = Calendar.current.startOfDay(for: Date())
        if d < today { return k.bad }
        if d < today.addingTimeInterval(2 * 86400) { return k.warn }
        return k.dim
    }
}

struct MentionRow: View {
    let mention: JiraMention
    let unread: Bool
    @EnvironmentObject var jira: JiraService
    @Environment(\.skin) var k
    @State private var hover = false

    var body: some View {
        Button { if let u = jira.url(for: mention.issueKey) { NSWorkspace.shared.open(u) } } label: {
            HStack(spacing: 6) {
                Circle().fill(unread ? Color.blue : .clear).frame(width: 5, height: 5)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(mention.author).font(k.font(10, .semibold)).lineLimit(1)
                        Text("· " + mention.issueKey).font(k.font(9.5)).foregroundStyle(k.accent).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(ago(mention.created)).font(k.font(8.5)).foregroundStyle(k.faint)
                    }
                    Text(mention.text).font(k.font(9.5)).foregroundStyle(k.dim).lineLimit(1)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(k.fg.opacity(hover ? 0.1 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help("\(mention.issueKey) · \(mention.issueSummary)\n\(mention.author): \(mention.text)")
    }

    func ago(_ d: Date) -> String {
        let m = Int(Date().timeIntervalSince(d) / 60)
        if m < 1 { return "vừa xong" }
        if m < 60 { return "\(m)p" }
        if m < 1440 { return "\(m / 60)g" }
        return "\(m / 1440) ngày"
    }
}

struct TokenBanner: View {
    let alert: JiraTokenAlert
    @EnvironmentObject var jira: JiraService
    @Environment(\.skin) var k
    var body: some View {
        let c = alert.level == .expired ? k.bad : k.warn
        HStack(spacing: 8) {
            Image(systemName: "key.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(c)
            Text(alert.message).font(k.font(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button { NSWorkspace.shared.open(URL(string: "https://id.atlassian.com/manage-profile/security/api-tokens")!) } label: {
                Text("Tạo token").font(k.font(10, .semibold)).underline()
            }.buttonStyle(.plain).foregroundStyle(k.dim)
            Button { jira.showSetup() } label: {
                Text("Nhập token mới").font(k.font(10, .bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(c.opacity(0.3)))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: max(4, k.cardRadius - 4), style: .continuous).fill(c.opacity(0.16)))
        .overlay(RoundedRectangle(cornerRadius: max(4, k.cardRadius - 4), style: .continuous).stroke(c.opacity(0.6), lineWidth: 1))
    }
}
