import AppKit
import Carbon
import Combine
import SwiftUI

enum Tab: String, CaseIterable {
    case claude, jira, music, system, looks
    static let main: [Tab] = [.claude, .jira, .music, .system]
    var title: String {
        switch self {
        case .music: return "Nhạc"
        case .claude: return "Claude"
        case .jira: return "Jira"
        case .system: return "Hệ thống"
        case .looks: return "Giao diện"
        }
    }
    var icon: String {
        switch self {
        case .music: return "music.note"
        case .claude: return "sparkles"
        case .jira: return "checklist"
        case .system: return "cpu"
        case .looks: return "paintpalette"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var expanded = false
    @Published var tab: Tab = .claude
    @Published var notchSize = CGSize(width: 200, height: 32)
    /// The panel is sized for the tallest content; the black shape only grows as far as the current tab needs.
    let panelSize = CGSize(width: 660, height: 400)

    /// `options`: number of answers on the AskUserQuestion card showing, 0 for a plain approval.
    func expandedSize(approvals: Int, options: Int = 0, accounts: Int, banner: Bool = false, jiraBanner: Bool = false) -> CGSize {
        if approvals > 0 {
            let h = options > 0 ? min(panelSize.height, 165 + 40 * CGFloat(min(options, 9))) : 262
            return CGSize(width: panelSize.width, height: max(262, h))
        }
        switch tab {
        case .claude:
            let h = 252 + CGFloat(max(0, accounts - 1)) * 54 + (banner ? 34 : 0)
            return CGSize(width: panelSize.width, height: min(panelSize.height, h))
        case .jira: return CGSize(width: panelSize.width, height: 272 + (jiraBanner ? 36 : 0))
        default: return CGSize(width: panelSize.width, height: 252)
        }
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    let music = MusicService()
    let usage = UsageService()
    let limits = PlanLimitsService()
    let theme = ThemeStore()
    let system = SystemService()
    let approvals = ApprovalCenter()
    let pet = PetModel()
    let agents = AgentActivity()
    let jira = JiraService()
    private var agentSub: AnyCancellable?

    private var panel: NotchPanel!
    private var petPanel: NotchPanel?
    private var monitors: [Any] = []
    private var collapseWork: DispatchWorkItem?

    /// A menu-less (accessory) app gets ⌘V/⌘C/⌘X/⌘A in text fields only through an Edit menu,
    /// so give it a hidden one for the Jira setup dialog.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem(title: "Notchy", action: nil, keyEquivalent: ""))
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true

        let root = RootView()
            .environmentObject(state)
            .environmentObject(music)
            .environmentObject(usage)
            .environmentObject(limits)
            .environmentObject(theme)
            .environmentObject(system)
            .environmentObject(approvals)
            .environmentObject(pet)
            .environmentObject(jira)
        let host = FirstMouseHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
        layoutPanel()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.layoutPanel() } }

        let handler: (NSEvent) -> Void = { [weak self] _ in
            Task { @MainActor in self?.mouseMoved() }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in
            handler(e); return e
        }) { monitors.append(l) }

        approvals.onQueueChange = { [weak self] in self?.approvalsChanged() }
        approvals.start()

        pet.onEnabledChange = { [weak self] in self?.updatePet() }
        updatePet()

        alertSub = limits.$alert.receive(on: DispatchQueue.main).sink { [weak self] a in
            Task { @MainActor in self?.creditAlertChanged(a) }
        }
        limits.startPolling()

        // Pet works along with Antigravity / Claude Code and cheers when a turn is done.
        agentSub = agents.$snapshot.receive(on: DispatchQueue.main).sink { [weak self] snap in
            Task { @MainActor in self?.pet.agent = snap }
        }
        agents.onFinish = { [weak self] kind, seconds in
            guard let self else { return }
            self.pet.agentFinished(kind)
            // A chime only for longer turns, when you have probably looked away.
            if seconds >= 45 { NSSound(named: "Glass")?.play() }
        }
        agents.start()

        jira.onNewMentions = { [weak self] m in self?.jiraMentioned(m) }
        jiraTokenSub = jira.$tokenAlert.receive(on: DispatchQueue.main).sink { [weak self] a in
            Task { @MainActor in self?.jiraTokenAlertChanged(a) }
        }
        jira.startPolling()
    }

    // MARK: - Jira mentions

    private var jiraTokenSub: AnyCancellable?

    /// Token expired or about to: open the Jira tab once per state (and per expiry date), then close again.
    private func jiraTokenAlertChanged(_ a: JiraTokenAlert?) {
        guard let a else { return }
        let seenKey = "jiraTokenAlertSeen"
        guard UserDefaults.standard.string(forKey: seenKey) != a.key else { return }
        UserDefaults.standard.set(a.key, forKey: seenKey)
        guard approvals.queue.isEmpty else { return }
        NSSound(named: a.level == .expired ? "Basso" : "Funk")?.play()
        state.tab = .jira
        setExpanded(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.approvals.queue.isEmpty, self.state.expanded else { return }
            let e = self.state.expandedSize(approvals: 0, accounts: self.limits.accounts.count, jiraBanner: true)
            let f = self.panel.frame
            let open = NSRect(x: f.midX - e.width / 2, y: f.maxY - e.height, width: e.width, height: e.height).insetBy(dx: -10, dy: -10)
            if !open.contains(NSEvent.mouseLocation) { self.setExpanded(false) }
        }
    }

    /// Someone @mentioned me: chime, open the notch on the Jira tab, close it again unless the pointer is on it.
    private func jiraMentioned(_ m: [JiraMention]) {
        NSSound(named: "Ping")?.play()
        guard approvals.queue.isEmpty else { return }
        state.tab = .jira
        setExpanded(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.approvals.queue.isEmpty, self.state.expanded else { return }
            let e = self.state.expandedSize(approvals: 0, accounts: self.limits.accounts.count, jiraBanner: self.jira.tokenAlert != nil)
            let f = self.panel.frame
            let open = NSRect(x: f.midX - e.width / 2, y: f.maxY - e.height, width: e.width, height: e.height).insetBy(dx: -10, dy: -10)
            if !open.contains(NSEvent.mouseLocation) { self.setExpanded(false) }
        }
    }

    // MARK: - Credit warnings

    private var alertSub: AnyCancellable?

    /// Open the notch on the Claude tab the first time each warning appears
    /// (once per account, window and reset), then close it again after a few seconds.
    private func creditAlertChanged(_ a: CreditAlert?) {
        pet.credit = a?.level == .charging
        guard let a else { return }
        let seenKey = "creditAlertSeen"
        guard UserDefaults.standard.string(forKey: seenKey) != a.key else { return }
        UserDefaults.standard.set(a.key, forKey: seenKey)
        guard approvals.queue.isEmpty else { return }
        state.tab = .claude
        setExpanded(true)
        NSSound(named: a.level == .charging ? "Basso" : "Funk")?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.approvals.queue.isEmpty else { return }
            let e = self.state.expandedSize(approvals: 0, accounts: self.limits.accounts.count, banner: true)
            let f = self.panel.frame
            let open = NSRect(x: f.midX - e.width / 2, y: f.maxY - e.height, width: e.width, height: e.height).insetBy(dx: -10, dy: -10)
            if !open.contains(NSEvent.mouseLocation) { self.setExpanded(false) }
        }
    }

    // MARK: - Pet

    private func updatePet() {
        guard pet.enabled else { petPanel?.orderOut(nil); return }
        if petPanel == nil {
            let p = NotchPanel(contentRect: NSRect(origin: .zero, size: PetStage.box),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)  // under the open notch
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let view = PetView().environmentObject(pet).environmentObject(music).environmentObject(theme)
            let host = PetHostingView(rootView: view)
            host.sizingOptions = []
            host.onClick = { [weak self] in self?.pet.pet() }
            host.onDoubleClick = { [weak self] in self?.resetPetPosition() }
            host.onDrag = { [weak self] on in self?.pet.dragging = on }
            host.onMoved = { o in UserDefaults.standard.set([o.x, o.y], forKey: "petOrigin") }
            p.contentView = host
            petPanel = p
            placePet()
        }
        petPanel?.orderFrontRegardless()
    }

    private func defaultPetOrigin() -> NSPoint {
        let s = screen
        let n = state.notchSize
        return NSPoint(x: s.frame.midX + n.width / 2 + 4, y: s.frame.maxY - n.height - PetStage.box.height + 26)
    }

    private func placePet() {
        guard let p = petPanel else { return }
        var origin = defaultPetOrigin()
        if let saved = UserDefaults.standard.array(forKey: "petOrigin") as? [Double], saved.count == 2 {
            let o = NSPoint(x: saved[0], y: saved[1])
            if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -20, dy: -20).contains(NSPoint(x: o.x + 40, y: o.y + 40)) }) {
                origin = o
            }
        }
        p.setFrameOrigin(origin)
    }

    func resetPetPosition() {
        UserDefaults.standard.removeObject(forKey: "petOrigin")
        placePet()
    }

    // MARK: - Geometry

    private var screen: NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func layoutPanel() {
        let s = screen
        var notch = CGSize(width: 200, height: max(24, s.frame.maxY - s.visibleFrame.maxY))
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            notch = CGSize(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top)
        }
        state.notchSize = notch
        let size = state.panelSize
        panel.setFrame(NSRect(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
        placePet()
    }

    /// Width of the collapsed black shape (wider when music shows its wings).
    private var collapsedWidth: CGFloat {
        RootView.collapsedWidth(notch: state.notchSize, music: music.now, alert: limits.alert, jira: !jira.unread.isEmpty || jira.tokenAlert != nil)
    }

    // MARK: - Hover

    private func mouseMoved() {
        let p = NSEvent.mouseLocation
        if let pf = petPanel?.frame, pet.enabled {
            pet.pointerMoved(p, petCenter: CGPoint(x: pf.midX, y: pf.minY + 30))
        }
        let f = panel.frame
        let n = state.notchSize
        if state.expanded {
            let e = state.expandedSize(approvals: approvals.queue.count, options: approvals.currentOptionCount, accounts: limits.accounts.count, banner: limits.alert != nil, jiraBanner: jira.tokenAlert != nil)
            let open = NSRect(x: f.midX - e.width / 2, y: f.maxY - e.height, width: e.width, height: e.height).insetBy(dx: -10, dy: -10)
            if open.contains(p) {
                collapseWork?.cancel(); collapseWork = nil
            } else if approvals.queue.isEmpty, collapseWork == nil {
                let w = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
                collapseWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
            }
        } else {
            let w = collapsedWidth + 16
            let hot = NSRect(x: f.midX - w / 2, y: f.maxY - n.height - 4, width: w, height: n.height + 8)
            if hot.contains(p) { setExpanded(true) }
        }
    }

    private func setExpanded(_ on: Bool) {
        collapseWork = nil
        guard state.expanded != on else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) { state.expanded = on }
        panel.ignoresMouseEvents = !on
        if on {
            music.refresh()
            if state.tab == .claude { usage.refresh(); limits.refresh() }
            if state.tab == .jira { jira.refresh() }
        }
    }

    // MARK: - Claude approvals

    private var lastAlerted: UUID?

    private func approvalsChanged() {
        pet.alert = !approvals.queue.isEmpty
        if approvals.queue.isEmpty {
            HotKeys.shared.unregisterAll()
            // Collapse unless the pointer is still over the panel.
            if !panel.frame.insetBy(dx: -10, dy: -10).contains(NSEvent.mouseLocation) { setExpanded(false) }
        } else {
            setExpanded(true)
            // Re-register for the card in front: question cards get ⌃⌥1…9 to pick an answer.
            HotKeys.shared.unregisterAll()
            HotKeys.shared.register(1, keyCode: kVK_ANSI_Y) { [weak self] in self?.approvals.respond(.allow) }
            HotKeys.shared.register(2, keyCode: kVK_ANSI_N) { [weak self] in self?.approvals.respond(.deny) }
            if approvals.queue.first?.isQuestion == true {
                let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
                for (n, key) in keys.enumerated() {
                    HotKeys.shared.register(UInt32(11 + n), keyCode: key) { [weak self] in self?.approvals.pick(n) }
                }
            } else {
                HotKeys.shared.register(3, keyCode: kVK_ANSI_A) { [weak self] in self?.approvals.respond(.allowAlways) }
            }
            if approvals.queue.first?.id != lastAlerted {
                lastAlerted = approvals.queue.first?.id
                NSSound(named: "Tink")?.play()
            }
        }
    }
}
