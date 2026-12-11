import SwiftUI

// MARK: - Shape

struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = topRadius, b = bottomRadius
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var music: MusicService
    @EnvironmentObject var theme: ThemeStore
    @EnvironmentObject var approvals: ApprovalCenter
    @EnvironmentObject var limits: PlanLimitsService
    @EnvironmentObject var jira: JiraService

    static func collapsedWidth(notch: CGSize, music: NowPlaying?, alert: CreditAlert? = nil, jira: Bool = false) -> CGFloat {
        notch.width + (music?.isPlaying == true || alert != nil || jira ? 2 * (notch.height + 6) : 0)
    }

    var body: some View {
        let k = theme.skin
        let n = state.notchSize
        let e = state.expandedSize(approvals: approvals.queue.count, options: approvals.currentOptionCount, accounts: limits.accounts.count, banner: limits.alert != nil, jiraBanner: jira.tokenAlert != nil)
        let panel = state.panelSize
        let size = state.expanded ? e : CGSize(width: Self.collapsedWidth(notch: n, music: music.now, alert: limits.alert, jira: !jira.unread.isEmpty || jira.tokenAlert != nil), height: n.height)
        let radius: CGFloat = k.id == .pixel ? (state.expanded ? 6 : 10) : (state.expanded ? 24 : 10)
        let shape = NotchShape(topRadius: state.expanded ? 12 : 6, bottomRadius: radius)

        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                Color.black                     // collapsed: blends with the hardware notch
                if state.expanded {
                    SkinBackdrop().transition(.opacity)
                    // keep the strip beside the camera dark, so the notch still reads as one piece
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: n.height + 6)
                        .opacity(k.id == .paper ? 0 : 0.6)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(shape.stroke(k.id == .pixel && state.expanded ? PixelPalette.dim : .clear, lineWidth: 2))

            Group {
                if state.expanded {
                    ExpandedView()
                        .frame(width: e.width, height: e.height)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    CollapsedView()
                        .frame(width: size.width, height: n.height)
                        .transition(.opacity)
                }
            }
            .clipShape(shape)
        }
        .frame(width: panel.width, height: panel.height, alignment: .top)
        .animation(.spring(response: 0.36, dampingFraction: 0.85), value: e.height)
        .foregroundStyle(state.expanded ? k.fg : .white)
        .environment(\.skin, k)
        .environment(\.colorScheme, k.id == .paper ? .light : .dark)
        .animation(.easeInOut(duration: 0.25), value: theme.id)
    }
}

// MARK: - Collapsed

struct CollapsedView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var music: MusicService
    @EnvironmentObject var limits: PlanLimitsService
    @EnvironmentObject var jira: JiraService
    @Environment(\.skin) var k

    var body: some View {
        let h = state.notchSize.height
        HStack(spacing: 0) {
            if let alert = limits.alert {
                if music.now?.isPlaying == true {
                    Artwork(image: music.artwork, size: h - 10, radius: k.id == .pixel ? 0 : 5).padding(.leading, 10)
                } else {
                    Text("\(Int(alert.used))%").font(.system(size: 10, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(alert.level == .charging ? Color.red : Color.orange).padding(.leading, 10)
                }
                Spacer()
                CreditWing(alert: alert).padding(.trailing, 11)
            } else if let t = jira.tokenAlert {
                if music.now?.isPlaying == true {
                    Artwork(image: music.artwork, size: h - 10, radius: k.id == .pixel ? 0 : 5).padding(.leading, 10)
                } else {
                    Text(t.level == .expired ? "Jira" : "\(max(0, t.daysLeft ?? 0))n")
                        .font(.system(size: 10, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(t.level == .expired ? Color.red : Color.orange).padding(.leading, 10)
                }
                Spacer()
                TokenWing(alert: t).padding(.trailing, 11)
            } else if !jira.unread.isEmpty {
                if music.now?.isPlaying == true {
                    Artwork(image: music.artwork, size: h - 10, radius: k.id == .pixel ? 0 : 5).padding(.leading, 10)
                } else {
                    Text("\(jira.unread.count)").font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Color.blue).padding(.leading, 14)
                }
                Spacer()
                Image(systemName: "at.circle.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.blue)
                    .padding(.trailing, 11)
                    .help("\(jira.unread.count) mention mới trên Jira")
            } else if music.now?.isPlaying == true {
                Artwork(image: music.artwork, size: h - 10, radius: k.id == .pixel ? 0 : 5)
                    .padding(.leading, 10)
                Spacer()
                Bars(playing: true, color: k.id == .paper ? Skin.cassette.accent : k.id == .standard ? .green : k.accent)
                    .frame(width: 16, height: h * 0.4).padding(.trailing, 12)
            }
        }
    }
}

/// Right wing of the closed notch while credits are at risk.
struct CreditWing: View {
    let alert: CreditAlert
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: alert.level != .charging)) { ctx in
            let pulse = alert.level == .charging ? 0.75 + 0.25 * sin(ctx.date.timeIntervalSinceReferenceDate * 4) : 1
            Image(systemName: alert.level == .charging ? "dollarsign.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(alert.level == .charging ? Color.red : Color.orange)
                .opacity(pulse)
        }
        .help(alert.message)
    }
}

/// Right wing of the closed notch while the Jira API token is expired or about to expire.
struct TokenWing: View {
    let alert: JiraTokenAlert
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: alert.level != .expired)) { ctx in
            let pulse = alert.level == .expired ? 0.75 + 0.25 * sin(ctx.date.timeIntervalSinceReferenceDate * 4) : 1
            Image(systemName: "key.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(alert.level == .expired ? Color.red : Color.orange)
                .opacity(pulse)
        }
        .help(alert.message)
    }
}

struct Bars: View {
    var playing: Bool
    var color: Color = .green
    @Environment(\.skin) var k
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4) { i in
                    let s = playing ? 0.3 + 0.7 * abs(sin(t * 3 + Double(i) * 1.3)) : 0.3
                    Group {
                        if k.pixelArt {
                            Rectangle().fill(color).frame(width: 3)
                                .scaleEffect(y: (s * 4).rounded() / 4, anchor: .bottom)
                        } else {
                            Capsule().fill(color).frame(width: 2.5).scaleEffect(y: s)
                        }
                    }
                }
            }
        }
    }
}

struct Artwork: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat
    @Environment(\.skin) var k

    var body: some View {
        Group {
            if let image {
                if k.pixelArt {
                    Image(nsImage: image.pixelated()).resizable().interpolation(.none).aspectRatio(contentMode: .fill)
                } else {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                }
            } else {
                ZStack {
                    LinearGradient(colors: [k.accent, k.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
                    SkinIcon(symbol: "music.note", size: size * 0.35).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var approvals: ApprovalCenter
    @EnvironmentObject var jira: JiraService
    @Environment(\.skin) var k

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if approvals.queue.isEmpty {
                    ForEach(Tab.main, id: \.self) { tab in
                        TabButton(tab: tab, selected: state.tab == tab, badge: tab == .jira ? jira.unread.count : 0) { select(tab) }
                    }
                } else {
                    Label(approvals.queue.first?.isQuestion == true ? "Claude Code cần bạn chọn" : "Claude Code đang hỏi",
                          systemImage: approvals.queue.first?.isQuestion == true ? "questionmark.bubble.fill" : "hand.raised.fill")
                        .font(k.font(11, .semibold))
                        .foregroundStyle(k.warn)
                }
                Spacer(minLength: state.notchSize.width + 16)
                if approvals.queue.count > 1 {
                    Text("\(approvals.queue.count) yêu cầu")
                        .font(k.font(10, .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(k.warn.opacity(0.25)))
                }
                Spacer()
                if approvals.queue.isEmpty {
                    TabButton(tab: .looks, selected: state.tab == .looks, showsTitle: false) { select(.looks) }
                        .help("Đổi giao diện")
                }
                Button { NSApp.terminate(nil) } label: { SkinIcon(symbol: "power", size: 10) }
                    .buttonStyle(.plain).foregroundStyle(k.dim).help("Thoát Notchy")
                    .padding(.leading, 4)
            }
            .frame(height: state.notchSize.height)
            .padding(.horizontal, 28)

            Group {
                if let req = approvals.queue.first {
                    if req.isQuestion { QuestionCard(req: req) } else { ApprovalCard(req: req) }
                } else {
                    switch state.tab {
                    case .music: MusicTab().frame(maxHeight: .infinity)
                    case .claude: ClaudeTab()
                    case .jira: JiraTab()
                    case .system: SystemTab()
                    case .looks: LooksTab().frame(maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 30)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
    }

    func select(_ tab: Tab) { withAnimation(.easeOut(duration: 0.15)) { state.tab = tab } }
}

struct TabButton: View {
    let tab: Tab
    let selected: Bool
    var showsTitle = true
    var badge = 0
    let action: () -> Void
    @Environment(\.skin) var k
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                SkinIcon(symbol: tab.icon, size: 10)
                if selected && showsTitle { Text(tab.title).font(k.font(11, .semibold)) }
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 8.5, weight: .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 4).frame(minWidth: 13, minHeight: 13)
                        .background(Capsule().fill(Color.blue))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(SkinButtonBackground(selected: selected, hover: hover))
            .foregroundStyle(k.shape == .key ? SkinButtonBackground.ink(k, on: true).opacity(selected ? 1 : 0.7)
                             : selected ? SkinButtonBackground.ink(k, on: true) : k.fg.opacity(hover ? 0.9 : 0.6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Music

struct MusicTab: View {
    @EnvironmentObject var music: MusicService
    @Environment(\.skin) var k

    var body: some View {
        if let np = music.now {
            HStack(alignment: .center, spacing: 18) {
                ArtworkFrame(image: music.artwork, size: 132)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        SkinLabel(text: np.app == "Spotify" ? "Spotify" : "Apple Music",
                                  color: k.id == .standard ? (np.app == "Spotify" ? .green : .pink) : k.accent)
                        if np.isPlaying { Bars(playing: true, color: k.id == .standard ? .green : k.accent).frame(width: 12, height: 9) }
                    }
                    Text(np.title).font(k.font(18, .bold)).lineLimit(1)
                    Text([np.artist, np.album].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(k.font(12)).foregroundStyle(k.dim).lineLimit(1)
                    Progress(np: np).padding(.top, 4)
                    HStack(spacing: 22) {
                        ControlButton(icon: "backward.fill", size: 15) { music.previous() }
                        ControlButton(icon: np.isPlaying ? "pause.fill" : "play.fill", size: 20, prominent: true) { music.playPause() }
                        ControlButton(icon: "forward.fill", size: 15) { music.next() }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
                }
            }
        } else {
            Placeholder(icon: "music.note",
                        title: music.permissionDenied ? "Chưa có quyền điều khiển nhạc" : "Không có nhạc đang phát",
                        subtitle: music.permissionDenied
                            ? "System Settings › Privacy & Security › Automation › bật Spotify/Music cho Notchy."
                            : "Mở Spotify hoặc Apple Music rồi phát một bài.")
        }
    }
}

/// Artwork dressed per skin: cassette tape label, polaroid on paper, glow, pixel frame.
struct ArtworkFrame: View {
    let image: NSImage?
    let size: CGFloat
    @Environment(\.skin) var k

    var body: some View {
        switch k.id {
        case .pixel:
            Artwork(image: image, size: size - 8, radius: 0)
                .padding(4)
                .background(ZStack {
                    Rectangle().fill(PixelPalette.shadow).offset(x: 4, y: 4)
                    Rectangle().fill(PixelPalette.border)
                })
        case .cassette:
            ZStack(alignment: .bottom) {
                Artwork(image: image, size: size, radius: 6)
                HStack(spacing: 22) {
                    Reel(); Reel()
                }
                .padding(.vertical, 6).padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.7)))
                .padding(.bottom, 8)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(CassettePalette.shellEdge, lineWidth: 2))
        case .paper:
            Artwork(image: image, size: size - 16, radius: 0)
                .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 20)
                .background(Color.white)
                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                .rotationEffect(.degrees(-3))
        case .aurora:
            Artwork(image: image, size: size, radius: 20)
                .shadow(color: k.accent2.opacity(0.6), radius: 18)
        case .standard:
            Artwork(image: image, size: size, radius: 14)
                .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
        }
    }
}

struct Reel: View {
    @EnvironmentObject var music: MusicService
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: music.now?.isPlaying != true)) { ctx in
            Image(systemName: "gear")
                .font(.system(size: 16))
                .foregroundStyle(CassettePalette.label)
                .rotationEffect(.degrees(music.now?.isPlaying == true ? ctx.date.timeIntervalSinceReferenceDate * 90 : 0))
        }
    }
}

struct Progress: View {
    let np: NowPlaying
    @Environment(\.skin) var k
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let pos = np.currentPosition(at: ctx.date)
            HStack(spacing: 8) {
                Text(fmt(pos)).monospacedDigit()
                SkinBar(fraction: np.duration > 0 ? pos / np.duration : 0, color: k.id == .standard ? .white : k.accent, height: 4)
                Text(fmt(np.duration)).monospacedDigit()
            }
            .font(k.font(10)).foregroundStyle(k.dim)
        }
    }
    func fmt(_ s: Double) -> String {
        let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60)
    }
}

struct ControlButton: View {
    let icon: String
    let size: CGFloat
    var prominent = false
    let action: () -> Void
    @Environment(\.skin) var k
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            SkinIcon(symbol: icon, size: size)
                .frame(width: size * 2.1, height: size * 1.7)
                .background {
                    if k.shape == .key || k.shape == .pixel || (prominent && k.shape != .capsule) {
                        SkinButtonBackground(prominent: prominent && k.shape != .key, hover: hover)
                    } else {
                        Circle().fill(k.fg.opacity(hover ? 0.12 : 0))
                    }
                }
                .foregroundStyle(foreground)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    var foreground: Color {
        if k.shape == .key { return Color(red: 0.17, green: 0.15, blue: 0.13) }
        if prominent && k.shape != .capsule { return SkinButtonBackground.ink(k, on: true) }
        return k.fg
    }
}

struct Placeholder: View {
    let icon: String, title: String, subtitle: String
    @Environment(\.skin) var k
    var body: some View {
        VStack(spacing: 8) {
            SkinIcon(symbol: icon, size: 28).foregroundStyle(k.faint)
            Text(title).font(k.font(13, .semibold))
            Text(subtitle).font(k.font(11)).foregroundStyle(k.dim).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Claude usage

struct ClaudeTab: View {
    @EnvironmentObject var usage: UsageService
    @EnvironmentObject var limits: PlanLimitsService
    @Environment(\.skin) var k

    var body: some View {
        VStack(spacing: 8) {
            if let alert = limits.alert { CreditBanner(alert: alert) }
            accountList
            if let s = usage.snapshot {
                HStack(alignment: .bottom, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 14) {
                            MiniStat(label: "Hôm nay", value: money(s.today.cost), sub: tokens(s.today.tokens) + " token")
                            MiniStat(label: "7 ngày", value: money(s.week.cost), sub: tokens(s.week.tokens) + " token")
                        }
                        DayChart(days: s.days)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        SkinLabel(text: "Dự án hôm nay", size: 8.5)
                        ForEach(s.topProjects.prefix(2), id: \.name) { p in
                            HStack {
                                Text(p.name.isEmpty ? "?" : p.name).lineLimit(1)
                                Spacer()
                                Text(money(p.cost)).monospacedDigit().foregroundStyle(k.dim)
                            }.font(k.font(10.5))
                        }
                        Text("$ ước tính theo giá API, từ log ~/.claude trên máy")
                            .font(k.font(8)).foregroundStyle(k.faint).lineLimit(1)
                    }
                    .frame(width: 190)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear { usage.refresh(); limits.refresh() }
    }

    @ViewBuilder var accountList: some View {
        let rows = VStack(spacing: 5) {
            HStack {
                SkinLabel(text: "Hạn mức theo tài khoản")
                Spacer()
                if limits.loading { ProgressView().controlSize(.mini) }
                Button { usage.refresh(); limits.refresh(force: true) } label: {
                    SkinIcon(symbol: "arrow.clockwise", size: 10)
                }.buttonStyle(.plain).foregroundStyle(k.dim).help("Làm mới")
            }
            if limits.accounts.isEmpty {
                Text(limits.loading ? "Đang tìm tài khoản…" : "Chưa thấy tài khoản Claude Code hay Codex nào trên máy")
                    .font(k.font(11)).foregroundStyle(k.dim).frame(maxWidth: .infinity, alignment: .leading).skinCard(padding: 8)
            }
            ForEach(limits.accounts) { AccountRow(account: $0) }
        }
        if limits.accounts.count > 3 {
            ScrollView { rows }.frame(height: 140)
        } else {
            rows
        }
    }
}

struct CreditBanner: View {
    let alert: CreditAlert
    @Environment(\.skin) var k
    var body: some View {
        let c = alert.level == .charging ? k.bad : k.warn
        HStack(spacing: 8) {
            Image(systemName: alert.level == .charging ? "dollarsign.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .bold)).foregroundStyle(c)
            Text(alert.message).font(k.font(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(alert.level == .charging ? "Đợi reset hoặc đổi tài khoản" : "Sắp tính tiền")
                .font(k.font(9.5)).foregroundStyle(k.dim).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: max(4, k.cardRadius - 4), style: .continuous).fill(c.opacity(0.16)))
        .overlay(RoundedRectangle(cornerRadius: max(4, k.cardRadius - 4), style: .continuous).stroke(c.opacity(0.6), lineWidth: 1))
    }
}

struct AccountRow: View {
    let account: AccountUsage
    @Environment(\.skin) var k

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill((account.provider == .codex ? k.accent2 : k.warn).opacity(0.2))
                Image(systemName: account.provider == .codex ? "chevron.left.forwardslash.chevron.right" : "sparkle")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(account.provider == .codex ? k.accent2 : k.warn)
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(account.name).font(k.font(11.5, .semibold)).lineLimit(1).truncationMode(.middle)
                    if let plan = account.plan, !plan.isEmpty {
                        Text(plan.capitalized).font(.system(size: 8.5, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(k.fg.opacity(0.12)))
                    }
                }
                Text(subtitle).font(k.font(9)).foregroundStyle(k.dim).lineLimit(1)
            }
            .frame(width: 190, alignment: .leading)
            if let err = account.error {
                Text(err).font(k.font(10)).foregroundStyle(k.warn).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Gauge(title: "5 giờ", window: account.session)
                Gauge(title: "Tuần", window: account.week)
            }
        }
        .skinCard(padding: 7)
        .opacity(account.live ? 1 : 0.6)
    }

    var subtitle: String {
        var parts: [String] = []
        if let org = account.org, !org.isEmpty, !org.contains(account.name) { parts.append(org) }
        if account.isDefault { parts.append("đang dùng") }
        if !account.live || account.provider == .codex {
            parts.append("cập nhật " + relative(account.updatedAt))
        }
        if let u = account.extraUsed, let l = account.extraLimit { parts.append("dùng thêm \(money(u))/\(money(l))") }
        return parts.joined(separator: " · ")
    }

    func relative(_ d: Date) -> String {
        let m = Int(Date().timeIntervalSince(d) / 60)
        if m < 1 { return "vừa xong" }
        if m < 60 { return "\(m) phút trước" }
        if m < 1440 { return "\(m / 60) giờ trước" }
        return "\(m / 1440) ngày trước"
    }
}

/// One limit window: "đã dùng 42%", a bar of what is used, and when it resets.
struct Gauge: View {
    let title: String
    let window: LimitWindow?
    @Environment(\.skin) var k

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let now = ctx.date
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    SkinLabel(text: title, size: 8.5)
                    Spacer(minLength: 2)
                    if let w = window {
                        Text("đã dùng").font(k.font(9)).foregroundStyle(k.dim)
                        Text(String(format: "%.0f%%", w.used(at: now))).font(k.font(12, .bold)).monospacedDigit()
                            .foregroundStyle(color(w.used(at: now)))
                    } else {
                        Text("—").font(k.font(11)).foregroundStyle(k.dim)
                    }
                }
                SkinBar(fraction: (window?.used(at: now) ?? 0) / 100, color: color(window?.used(at: now) ?? 0), height: 4)
                Text(resetText(now)).font(k.font(8.5)).foregroundStyle(k.faint).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    func color(_ used: Double) -> Color { used >= 90 ? k.bad : used >= 70 ? k.warn : k.good }

    func resetText(_ now: Date) -> String {
        guard let w = window, let d = w.resetsAt else { return " " }
        if w.hasReset(at: now) { return "đã reset" }
        let m = max(0, Int(d.timeIntervalSince(now) / 60))
        if m < 24 * 60 { return "reset sau \(m / 60)g\(String(format: "%02d", m % 60))p" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "EEE HH:mm"
        return "reset " + f.string(from: d)
    }
}

struct MiniStat: View {
    let label: String, value: String, sub: String
    @Environment(\.skin) var k
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SkinLabel(text: label, size: 8.5)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(k.font(13, .bold)).monospacedDigit()
                Text(sub).font(k.font(9.5)).foregroundStyle(k.dim)
            }
        }
    }
}

struct DayChart: View {
    let days: [DayUsage]
    @Environment(\.skin) var k
    var body: some View {
        let maxCost = max(0.01, days.map(\.totals.cost).max() ?? 0)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(days) { d in
                VStack(spacing: 3) {
                    GeometryReader { g in
                        VStack {
                            Spacer(minLength: 0)
                            bar(today: Calendar.current.isDateInToday(d.day))
                                .frame(height: max(2, g.size.height * d.totals.cost / maxCost))
                        }
                    }
                    Text(weekday(d.day))
                        .font(k.font(8)).foregroundStyle(k.faint)
                }
                .help("\(d.day.formatted(date: .abbreviated, time: .omitted)): \(money(d.totals.cost))")
            }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder func bar(today: Bool) -> some View {
        let c = today ? (k.id == .standard ? Color.orange : k.accent) : k.fg.opacity(0.3)
        switch k.shape {
        case .pixel: Rectangle().fill(c)
        case .ink: Rectangle().fill(today ? c : .clear).overlay(Rectangle().stroke(k.fg.opacity(0.5), lineWidth: 1))
        case .glass: RoundedRectangle(cornerRadius: 4).fill(today ? AnyShapeStyle(LinearGradient(colors: [k.accent, k.accent2], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(c))
        default: RoundedRectangle(cornerRadius: 3).fill(c)
        }
    }
}

func weekday(_ d: Date) -> String {
    let w = Calendar.current.component(.weekday, from: d)   // 1 = Sunday
    return w == 1 ? "CN" : "T\(w)"
}

func money(_ v: Double) -> String { v >= 100 ? String(format: "$%.0f", v) : String(format: "$%.2f", v) }

func tokens(_ n: Int) -> String {
    let d = Double(n)
    if d >= 1e9 { return String(format: "%.1fB", d / 1e9) }
    if d >= 1e6 { return String(format: "%.1fM", d / 1e6) }
    if d >= 1e3 { return String(format: "%.1fK", d / 1e3) }
    return "\(n)"
}

// MARK: - System

struct SystemTab: View {
    @EnvironmentObject var system: SystemService
    @Environment(\.skin) var k

    var body: some View {
        let s = system.stats
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        LazyVGrid(columns: cols, spacing: 10) {
            Tile(icon: "cpu", title: "CPU", value: pct(s.cpu), fraction: s.cpu, color: k.good) {
                Sparkline(values: s.cpuHistory).stroke(k.good, lineWidth: 1.2).frame(height: 12)
            }
            Tile(icon: "memorychip", title: "Bộ nhớ", value: bytes(s.memUsed) + " / " + bytes(s.memTotal),
                 fraction: Double(s.memUsed) / Double(max(1, s.memTotal)), color: k.id == .standard ? .blue : k.accent2) { EmptyView() }
            Tile(icon: batteryIcon(s), title: "Pin",
                 value: s.battery.map { "\($0)%" + (s.charging ? " · đang sạc" : s.onAC ? " · cắm sạc" : "") } ?? "Không có pin",
                 fraction: Double(s.battery ?? 0) / 100, color: (s.battery ?? 100) <= 20 ? k.bad : k.warn) { EmptyView() }
            Tile(icon: "internaldrive", title: "Ổ đĩa", value: "còn " + bytes(UInt64(max(0, s.diskFree))),
                 fraction: s.diskTotal > 0 ? 1 - Double(s.diskFree) / Double(s.diskTotal) : 0,
                 color: k.id == .standard ? .purple : k.accent) { EmptyView() }
            Tile(icon: "network", title: "Mạng", value: "↓ \(rate(s.netDown))  ↑ \(rate(s.netUp))",
                 fraction: nil, color: k.accent2) { EmptyView() }
            Tile(icon: "thermometer.medium", title: "Nhiệt · uptime",
                 value: thermal(s.thermal) + " · " + uptime(s.uptime), fraction: nil, color: k.warn) { EmptyView() }
        }
        .onAppear { system.start() }
        .onDisappear { system.stop() }
    }

    func pct(_ v: Double) -> String { String(format: "%.0f%%", v * 100) }
    func bytes(_ b: UInt64) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .memory) }
    func rate(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .binary) + "/s" }
    func batteryIcon(_ s: SystemStats) -> String {
        if s.charging { return "battery.100.bolt" }
        switch s.battery ?? 100 { case ..<15: return "battery.0"; case ..<40: return "battery.25"
        case ..<65: return "battery.50"; case ..<90: return "battery.75"; default: return "battery.100" }
    }
    func thermal(_ t: ProcessInfo.ThermalState) -> String {
        switch t { case .nominal: return "Mát"; case .fair: return "Ấm"; case .serious: return "Nóng"
        case .critical: return "Rất nóng"; @unknown default: return "?" }
    }
    func uptime(_ t: TimeInterval) -> String {
        let h = Int(t) / 3600; return h >= 24 ? "\(h / 24) ngày \(h % 24)g" : "\(h)g\(Int(t) % 3600 / 60)p"
    }
}

struct Tile<Extra: View>: View {
    let icon: String, title: String, value: String
    let fraction: Double?
    let color: Color
    @ViewBuilder var extra: () -> Extra
    @Environment(\.skin) var k

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                SkinIcon(symbol: icon, size: 10).foregroundStyle(color)
                SkinLabel(text: title)
            }
            Text(value).font(k.font(12, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            if let fraction { SkinBar(fraction: fraction, color: color, height: 4) }
            extra()
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
        .skinCard(padding: 9)
    }
}

struct Sparkline: Shape {
    var values: [Double]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        let step = r.width / CGFloat(values.count - 1)
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: r.minX + CGFloat(i) * step, y: r.maxY - r.height * CGFloat(min(1, max(0, v))))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}

// MARK: - Looks (theme picker)

struct LooksTab: View {
    @EnvironmentObject var theme: ThemeStore
    @EnvironmentObject var pet: PetModel
    @Environment(\.skin) var k

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Notchy").font(k.font(13, .bold))
                    Text("Chọn giao diện — đổi ngay, không cần khởi động lại").font(k.font(10)).foregroundStyle(k.dim)
                }
                Spacer()
                PetToggle()
            }
            HStack(spacing: 10) {
                ForEach(SkinID.allCases) { id in
                    SkinSwatch(skin: Skin.of(id), selected: theme.id == id) { theme.id = id }
                }
            }
        }
    }
}

struct PetToggle: View {
    @EnvironmentObject var pet: PetModel
    @EnvironmentObject var theme: ThemeStore
    @Environment(\.skin) var k
    @State private var hover = false

    var body: some View {
        Button { pet.enabled.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: pet.enabled ? "pawprint.fill" : "pawprint")
                Text(pet.enabled ? "\(theme.id.petName) đang ở cạnh notch" : "Hiện thú cưng")
                    .font(k.font(10.5, .semibold))
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(SkinButtonBackground(selected: pet.enabled, hover: hover, secondary: true))
            .foregroundStyle(k.shape == .key || pet.enabled ? SkinButtonBackground.ink(k, on: true) : k.fg)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Bấm để bật/tắt. Kéo thú cưng đi đâu tuỳ bạn, bấm đôi để đưa về cạnh notch.")
    }
}

/// A tiny live preview of a skin, drawn in that skin.
struct SkinSwatch: View {
    let skin: Skin
    let selected: Bool
    let action: () -> Void
    @Environment(\.skin) var current
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .top) {
                    SkinBackdrop()
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(Color.black).frame(width: 34, height: 7).frame(maxWidth: .infinity)
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: skin.cardRadius / 3).fill(LinearGradient(colors: [skin.accent, skin.accent2], startPoint: .top, endPoint: .bottom))
                                .frame(width: 20, height: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                RoundedRectangle(cornerRadius: 1).fill(skin.fg).frame(width: 34, height: 3)
                                RoundedRectangle(cornerRadius: 1).fill(skin.fg.opacity(0.5)).frame(width: 24, height: 3)
                            }
                        }
                        SkinBar(fraction: 0.62, color: skin.accent, height: 3)
                    }
                    .padding(8)
                    PetStage(kind: skin.id, skin: skin, t: 0.4, look: CGVector(dx: -0.3, dy: 0.2), asleep: false,
                             playing: false, headphones: false, happy: false, alert: false, dragging: false)
                        .scaleEffect(0.5, anchor: .bottomTrailing)
                        .frame(width: PetStage.box.width, height: PetStage.box.height)
                        .offset(x: 26, y: 14)
                }
                .frame(width: 96, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(selected ? current.accent : current.fg.opacity(hover ? 0.4 : 0.15), lineWidth: selected ? 2.5 : 1))
                .environment(\.skin, skin)

                Text(skin.name + " · " + skin.id.petName).font(skin.font(11, .semibold)).foregroundStyle(current.fg)
                Text(skin.tagline).font(.system(size: 8.5)).foregroundStyle(current.dim)
                    .lineLimit(2).multilineTextAlignment(.center).frame(width: 96)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Approval card

struct ApprovalCard: View {
    let req: ApprovalRequest
    @EnvironmentObject var approvals: ApprovalCenter
    @Environment(\.skin) var k

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: req.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(k.warn)
                Text("Claude muốn dùng ").font(k.font(13)) + Text(req.toolName).font(k.font(13, .bold))
                Spacer()
                Label(req.project, systemImage: "folder").font(k.font(11)).foregroundStyle(k.dim)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(req.summary).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    if let d = req.detail, !d.isEmpty {
                        Text(d).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(k.dim)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            .skinCard()
            .overlay(RoundedRectangle(cornerRadius: k.cardRadius).stroke(req.isRisky ? k.bad : .clear, lineWidth: 1.5))
            .overlay(alignment: .topTrailing) {
                if req.isRisky {
                    Text("RỦI RO").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Capsule().fill(k.bad)).padding(6)
                }
            }
            HStack(spacing: 8) {
                ActionButton(title: "Từ chối", key: "⌃⌥N", prominent: false) { approvals.respond(.deny) }
                ActionButton(title: "Hỏi ở terminal", key: nil, prominent: false, ghost: true) { approvals.respond(.pass) }
                Spacer()
                if !req.suggestions.isEmpty {
                    ActionButton(title: "Luôn cho phép", key: "⌃⌥A", prominent: false) { approvals.respond(.allowAlways) }
                }
                ActionButton(title: "Cho phép", key: "⌃⌥Y", prominent: true) { approvals.respond(.allow) }
            }
        }
    }
}

// MARK: - Question card (AskUserQuestion)

struct QuestionCard: View {
    let req: ApprovalRequest
    @EnvironmentObject var approvals: ApprovalCenter
    @Environment(\.skin) var k

    var body: some View {
        let qs = req.questions
        let i = min(approvals.questionIndex, qs.count - 1)
        let q = qs[i]
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if !q.header.isEmpty {
                    Text(q.header.uppercased()).font(.system(size: 9, weight: .heavy)).foregroundStyle(k.warn)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(k.warn.opacity(0.18)))
                }
                if qs.count > 1 {
                    Text("Câu \(i + 1)/\(qs.count)").font(k.font(10, .semibold)).foregroundStyle(k.dim)
                }
                if q.multi { Text("chọn nhiều").font(k.font(10)).foregroundStyle(k.dim) }
                Spacer()
                Label(req.project, systemImage: "folder").font(k.font(11)).foregroundStyle(k.dim)
            }
            Text(q.text).font(k.font(13, .semibold)).foregroundStyle(k.fg)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 5) {
                ForEach(Array(q.options.prefix(9).enumerated()), id: \.offset) { n, opt in
                    OptionRow(number: n + 1, option: opt, multi: q.multi, selected: approvals.picked.contains(n)) {
                        approvals.pick(n)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                ActionButton(title: "Từ chối", key: "⌃⌥N", prominent: false) { approvals.respond(.deny) }
                ActionButton(title: "Trả lời ở terminal", key: nil, prominent: false, ghost: true) { approvals.respond(.pass) }
                    .help("Để gõ câu trả lời khác")
                Spacer()
                if q.multi {
                    ActionButton(title: "Gửi", key: "⌃⌥Y", prominent: true) { approvals.submitPicked() }
                        .opacity(approvals.picked.isEmpty ? 0.4 : 1)
                        .disabled(approvals.picked.isEmpty)
                } else {
                    Text("Bấm để chọn · ⌃⌥1–\(min(q.options.count, 9))").font(k.font(10)).foregroundStyle(k.dim)
                }
            }
        }
    }
}

struct OptionRow: View {
    let number: Int
    let option: ApprovalRequest.Question.Option
    let multi: Bool
    let selected: Bool
    let action: () -> Void
    @Environment(\.skin) var k
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    if multi {
                        RoundedRectangle(cornerRadius: 3).stroke(k.dim, lineWidth: 1).frame(width: 14, height: 14)
                        if selected { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(k.accent) }
                    } else {
                        Text("\(number)").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(k.fg)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(k.fg.opacity(0.12)))
                    }
                }
                .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.label).font(k.font(12, .semibold)).foregroundStyle(k.fg).lineLimit(1)
                    if !option.detail.isEmpty {
                        Text(option.detail).font(k.font(10.5)).foregroundStyle(k.dim).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Text("⌃⌥\(number)").font(.system(size: 9.5, weight: .medium)).foregroundStyle(k.dim).opacity(hover ? 1 : 0.5)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: min(k.cardRadius, 10))
                .fill(k.fg.opacity(selected ? 0.16 : hover ? 0.1 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: min(k.cardRadius, 10)).stroke(selected ? k.accent : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(option.detail)
    }
}

struct ActionButton: View {
    let title: String
    let key: String?
    let prominent: Bool
    var ghost = false
    let action: () -> Void
    @Environment(\.skin) var k
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(k.font(12, .semibold))
                if let key { Text(key).font(.system(size: 10, weight: .medium)).opacity(0.6) }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background {
                if ghost { Capsule().fill(k.fg.opacity(hover ? 0.1 : 0)) }
                else { SkinButtonBackground(prominent: prominent, selected: false, hover: hover, secondary: !prominent) }
            }
            .foregroundStyle(ghost ? k.fg : k.shape == .capsule ? (prominent ? Color.black : k.fg)
                             : k.shape == .key ? SkinButtonBackground.ink(k, on: true) : SkinButtonBackground.ink(k, on: prominent))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
