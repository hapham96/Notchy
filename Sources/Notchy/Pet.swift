import AppKit
import CoreAudio
import SwiftUI

// MARK: - Model

@MainActor
final class PetModel: ObservableObject {
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "petEnabled"); onEnabledChange?() }
    }
    @Published private(set) var look = CGVector(dx: 0, dy: 0)   // -1...1, screen-space direction to the pointer
    @Published private(set) var asleep = false
    @Published private(set) var headphones = false
    @Published private(set) var happyUntil = Date.distantPast
    @Published var dragging = false
    @Published var alert = false
    @Published var credit = false      // usage credits are being charged
    /// What Antigravity / Claude Code is doing now (read from their transcripts).
    @Published var agent = AgentSnapshot() {
        didSet { if agent.busy { lastActivity = Date(); if asleep { asleep = false } } }
    }
    @Published private(set) var doneUntil = Date.distantPast
    @Published private(set) var doneKind: AgentKind?

    var onEnabledChange: (() -> Void)?
    private var lastActivity = Date()
    private var timer: Timer?
    private var ticks = 0

    init() {
        enabled = UserDefaults.standard.object(forKey: "petEnabled") as? Bool ?? true
        headphones = Self.headphonesConnected()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func isHappy(at d: Date) -> Bool { d < happyUntil }
    func isDone(at d: Date) -> Bool { d < doneUntil }

    /// An agent finished its turn: wake up, jump for joy and hold up a check mark for a while.
    func agentFinished(_ kind: AgentKind) {
        lastActivity = Date()
        asleep = false
        doneKind = kind
        doneUntil = Date().addingTimeInterval(8)
        happyUntil = Date().addingTimeInterval(2.4)
    }

    func pointerMoved(_ p: CGPoint, petCenter c: CGPoint) {
        lastActivity = Date()
        if asleep { asleep = false }
        let dx = p.x - c.x, dy = c.y - p.y           // flip to view space (y down)
        let len = max(1, hypot(dx, dy))
        let reach = min(1, len / 160)                  // close to the pet → eyes near centre
        let v = CGVector(dx: dx / len * reach, dy: dy / len * reach)
        if abs(v.dx - look.dx) > 0.04 || abs(v.dy - look.dy) > 0.04 { look = v }
    }

    func pet() {
        lastActivity = Date()
        asleep = false
        happyUntil = Date().addingTimeInterval(1.6)
    }

    private func tick() {
        ticks += 1
        if !asleep, !dragging, !agent.busy, Date().timeIntervalSince(lastActivity) > 120 { asleep = true }
        if ticks % 3 == 0 {
            let h = Self.headphonesConnected()
            if h != headphones { headphones = h }
        }
    }

    /// Default output is Bluetooth (AirPods…) or the built-in jack with headphones plugged in.
    nonisolated static func headphonesConnected() -> Bool {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr
        else { return false }
        var transport = UInt32(0)
        size = 4
        addr.mSelector = kAudioDevicePropertyTransportType
        AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &transport)
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE { return true }
        if transport == kAudioDeviceTransportTypeBuiltIn {
            var src = UInt32(0)
            size = 4
            addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource,
                                              mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &src) == noErr { return src == 0x6864_706E } // 'hdpn'
        }
        return false
    }
}

// MARK: - Window

/// Hosting view that lets you drag the pet window around and pet it with a click.
final class PetHostingView<Content: View>: NSHostingView<Content> {
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onDrag: ((Bool) -> Void)?
    var onMoved: ((NSPoint) -> Void)?
    private var start: NSPoint?
    private var origin: NSPoint?
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation
        origin = window?.frame.origin
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let s = start, let o = origin, let w = window else { return }
        let p = NSEvent.mouseLocation
        if !dragged, hypot(p.x - s.x, p.y - s.y) > 3 { dragged = true; onDrag?(true) }
        if dragged { w.setFrameOrigin(NSPoint(x: o.x + p.x - s.x, y: o.y + p.y - s.y)) }
    }

    override func mouseUp(with event: NSEvent) {
        if dragged {
            onDrag?(false)
            if let w = window { onMoved?(w.frame.origin) }
        } else if event.clickCount >= 2 {
            onDoubleClick?()
        } else {
            onClick?()
        }
        start = nil
    }
}

// MARK: - View

struct PetView: View {
    @EnvironmentObject var pet: PetModel
    @EnvironmentObject var music: MusicService
    @EnvironmentObject var theme: ThemeStore

    var body: some View {
        let k = theme.skin
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: pet.asleep && !pet.dragging)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            PetStage(kind: k.id, skin: k, t: t, look: pet.look, asleep: pet.asleep,
                     playing: music.now?.isPlaying == true, headphones: pet.headphones,
                     happy: pet.isHappy(at: ctx.date), alert: pet.alert, dragging: pet.dragging, credit: pet.credit,
                     agent: pet.agent, done: pet.isDone(at: ctx.date) ? pet.doneKind : nil)
        }
        .frame(width: PetStage.box.width, height: PetStage.box.height)
    }
}

/// The pet plus its accessories, for one moment `t`. Pure, so previews can draw it too.
struct PetStage: View {
    static let box = CGSize(width: 84, height: 84)
    let kind: SkinID
    let skin: Skin
    let t: Double
    let look: CGVector
    let asleep: Bool
    let playing: Bool
    let headphones: Bool
    let happy: Bool
    let alert: Bool
    let dragging: Bool
    var credit = false
    var agent = AgentSnapshot()
    var done: AgentKind? = nil         // a turn just finished: show the check mark

    var working: Bool { agent.busy && !agent.waiting && !asleep && !dragging }

    var body: some View {
        let dancing = playing && !asleep && !dragging && !working
        let beat = dancing ? abs(sin(t * .pi * 2)) : 0                 // ~120 bpm bounce
        let hop = happy ? abs(sin(t * .pi * 5)) * 7 : 0
        let typing = working ? abs(sin(t * .pi * 4)) * 1.6 : 0          // quick little nods while typing
        let blink = !asleep && t.truncatingRemainder(dividingBy: 4.3) < 0.13

        ZStack(alignment: .bottom) {
            // soft ground shadow
            Ellipse().fill(Color.black.opacity(dragging ? 0 : 0.25))
                .frame(width: 34 - beat * 4, height: 5).blur(radius: 1.5)
                .offset(y: -2)

            PetFigure(kind: kind, skin: skin, t: t, look: look,
                      eyesClosed: asleep || blink, happy: happy, dancing: dancing, headphones: headphones)
                .frame(width: 48, height: 48)
                .overlay(alignment: .top) {
                    if headphones && !asleep && kind != .paper && kind != .pixel {
                        Headphones(color: skin.id == .paper ? skin.accent : skin.accent2)
                            .frame(width: 54, height: 30).offset(y: headphoneOffset)
                    }
                }
                .scaleEffect(x: kind == .pixel ? 1 : 1 + beat * 0.06, y: kind == .pixel ? 1 : 1 - beat * 0.07, anchor: .bottom)
                .offset(y: kind == .pixel ? -(hop / 3).rounded() * 3 - (typing > 0.8 ? 1 : 0) - 4 : -beat * 5 - hop - typing - 4)
                .rotationEffect(.degrees(dragging ? sin(t * 7) * 10 : 0), anchor: .top)

            if agent.busy && !asleep && !dragging {
                Laptop(color: agentColor(agent.kind), t: t, waiting: agent.waiting)
                    .frame(width: 30, height: 19)
                    .offset(y: -1)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: Self.box.width, height: Self.box.height, alignment: .bottom)
        .overlay(alignment: .topTrailing) { badge.padding(.top, 4).padding(.trailing, 6) }
    }

    var headphoneOffset: CGFloat {
        switch kind {
        case .aurora: return -2
        case .pixel: return 2
        case .standard: return 7
        default: return -5
        }
    }

    @ViewBuilder var badge: some View {
        if alert {
            alertBadge
        } else if let done {
            doneBadge(done)
        } else if agent.busy && !asleep && !dragging {
            toolBadge
        } else if credit {
            Text("$").font(.system(size: 12, weight: .black, design: .rounded)).foregroundStyle(Color(red: 0.45, green: 0.3, blue: 0))
                .frame(width: 19, height: 19)
                .background(Circle().fill(Color(red: 1, green: 0.82, blue: 0.25)))
                .overlay(Circle().stroke(Color(red: 0.85, green: 0.6, blue: 0.1), lineWidth: 1.5))
                .rotation3DEffect(.degrees(sin(t * 3) * 50), axis: (x: 0, y: 1, z: 0))
        } else if kind == .paper && headphones && playing && !asleep && !happy {
            Image(systemName: "music.note").font(.system(size: 12, weight: .bold)).foregroundStyle(skin.accent)
                .offset(x: CGFloat(sin(t * 2)) * 3, y: -CGFloat((t * 8).truncatingRemainder(dividingBy: 10)) + 6)
                .opacity(0.9)
        } else if happy {
            heartBadge
        } else if asleep {
            sleepBadge
        }
    }

    var alertBadge: some View {
            Text("!").font(.system(size: 13, weight: .black, design: .rounded)).foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.orange))
                .scaleEffect(1 + 0.12 * abs(sin(t * 6)))
    }

    func agentColor(_ k: AgentKind?) -> Color {
        k == .claude ? Color(red: 0.85, green: 0.47, blue: 0.34) : Color(red: 0.30, green: 0.55, blue: 1.0)
    }

    /// Green check that pops in, with the agent's colour as a ring.
    func doneBadge(_ k: AgentKind) -> some View {
        Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(Circle().fill(Color(red: 0.18, green: 0.75, blue: 0.40)))
            .overlay(Circle().stroke(agentColor(k), lineWidth: 1.5))
            .scaleEffect(1 + 0.15 * abs(sin(t * 4)))
    }

    /// The tool being used right now; dots while the model is thinking.
    var toolBadge: some View {
        let c = agentColor(agent.kind)
        return ZStack {
            Circle().fill(Color.black.opacity(0.75))
            Circle().stroke(c, lineWidth: 1.5)
            if agent.tool == "ellipsis" {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(Color.white).frame(width: 3, height: 3)
                            .offset(y: -2 * max(0, sin(t * 6 - Double(i) * 0.9)))
                    }
                }
            } else {
                Image(systemName: agent.tool ?? "gearshape").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .rotationEffect(.degrees(agent.tool == "hourglass" ? sin(t * 2) * 25 : 0))
            }
        }
        .frame(width: 20, height: 20)
    }

    var heartBadge: some View {
            Image(systemName: "heart.fill").font(.system(size: 13)).foregroundStyle(.pink)
                .offset(y: -CGFloat((t * 20).truncatingRemainder(dividingBy: 8)))
    }

    var sleepBadge: some View {
            ZStack {
                Text("z").font(.system(size: 9, weight: .bold, design: .rounded)).offset(x: -6, y: 8)
                Text("Z").font(.system(size: 13, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white.opacity(0.85))
            .shadow(color: .black.opacity(0.6), radius: 1)
    }
}

// MARK: - Figures (one per skin, all drawn in code)

struct PetFigure: View {
    let kind: SkinID
    let skin: Skin
    let t: Double
    let look: CGVector
    let eyesClosed: Bool
    let happy: Bool
    let dancing: Bool
    var headphones = false

    var body: some View {
        switch kind {
        case .standard: mochi
        case .pixel: slime
        case .cassette: owl
        case .aurora: jelly
        case .paper: crane
        }
    }

    // Mochi — a daifuku with a sakura clip (Mặc định)
    var mochi: some View {
        let ink = Color(red: 0.18, green: 0.12, blue: 0.14)
        return ZStack {
            // body
            DaifukuShape()
                .fill(LinearGradient(colors: [.white, Color(red: 1.0, green: 0.93, blue: 0.95)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    DaifukuShape().fill(RadialGradient(colors: [.clear, Color(red: 0.95, green: 0.70, blue: 0.78).opacity(0.35)],
                                                       center: .init(x: 0.5, y: 0.35), startRadius: 8, endRadius: 30))
                )
                .overlay(DaifukuShape().stroke(Color(red: 0.85, green: 0.62, blue: 0.68).opacity(0.55), lineWidth: 0.9))
                .frame(width: 46, height: 36)
                .offset(y: 6)
            // glossy highlight
            Ellipse().fill(Color.white).frame(width: 11, height: 5).rotationEffect(.degrees(-20)).offset(x: -11, y: -4)
            Circle().fill(Color.white).frame(width: 3, height: 3).offset(x: -4, y: -7)
            // sakura clip
            Sakura().frame(width: 12, height: 12).offset(x: 10, y: -10)
            // blush
            HStack(spacing: 22) {
                Ellipse().fill(Color(red: 1, green: 0.55, blue: 0.65).opacity(0.55)).frame(width: 8, height: 4.5)
                Ellipse().fill(Color(red: 1, green: 0.55, blue: 0.65).opacity(0.55)).frame(width: 8, height: 4.5)
            }.offset(y: 14)
            // eyes
            HStack(spacing: 13) { mochiEye(ink); mochiEye(ink) }.offset(y: 8)
            // mouth
            Group {
                if happy || dancing {
                    HalfCircle().fill(Color(red: 0.85, green: 0.3, blue: 0.4))
                        .frame(width: 6, height: 3.5).offset(y: 15)
                } else {
                    CatMouth().stroke(ink, style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
                        .frame(width: 7, height: 2.5).offset(y: 14.5)
                }
            }
        }
    }

    func mochiEye(_ ink: Color) -> some View {
        ZStack {
            if eyesClosed {
                Mouth(happy: true).stroke(ink, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    .frame(width: 6, height: 2)
            } else {
                ZStack(alignment: .topLeading) {
                    Ellipse().fill(ink).frame(width: 6.5, height: 8)
                    Circle().fill(Color.white).frame(width: 2.8, height: 2.8).offset(x: 0.8, y: 1)
                    Circle().fill(Color.white.opacity(0.8)).frame(width: 1.4, height: 1.4).offset(x: 4, y: 5.2)
                }
                .offset(x: look.dx * 1.6, y: look.dy * 1.2)
            }
        }
        .frame(width: 7, height: 8)
    }

    // Bit — a round pixel slime with a little tip (Pixel)
    var slime: some View {
        let rows: [String] = [
            "................",
            "........o.......",
            ".......obo......",
            ".....oobbboo....",
            "...oobbbbbbboo..",
            "..obhhbbbbbbbbo.",
            ".obhhbbbbbbbbbbo",
            ".obhbbbbbbbbbbbo",
            "obbbbbbbbbbbbbbo",
            "obbbbbbbbbbbbbbo",
            "obbbbbbbbbbbbbbo",
            "obbbbbbbbbbbbbbo",
            "osbbbbbbbbbbbbso",
            ".ossbbbbbbbbsso.",
            "..oooooooooooo..",
        ]
        let palette: [Character: Color] = [
            "o": Color(red: 0.07, green: 0.22, blue: 0.20),
            "b": Color(red: 0.42, green: 0.93, blue: 0.70),
            "h": Color(red: 0.86, green: 1.00, blue: 0.93),
            "s": Color(red: 0.22, green: 0.70, blue: 0.52),
        ]
        let ex = look.dx > 0.45 ? 1 : look.dx < -0.45 ? -1 : 0
        let ey = look.dy > 0.6 ? 1 : 0
        let phones = headphones && !eyesClosed
        let bobRow = dancing && sin(t * .pi * 2) > 0 ? -1 : 0     // hop by whole pixels
        return Canvas { ctx, size in
            let cols = 16, total = rows.count
            let cell = floor(min(size.width / CGFloat(cols), size.height / CGFloat(total + 1)))   // +1 row headroom for the hop
            let x0 = (size.width - cell * CGFloat(cols)) / 2
            let y0 = size.height - cell * CGFloat(total) + CGFloat(bobRow) * cell
            func px(_ c: Int, _ r: Int, _ color: Color) {
                ctx.fill(Path(CGRect(x: x0 + CGFloat(c) * cell, y: y0 + CGFloat(r) * cell, width: cell, height: cell)),
                         with: .color(color))
            }
            for (r, row) in rows.enumerated() {
                for (c, ch) in row.enumerated() { if let col = palette[ch] { px(c, r, col) } }
            }
            let ink = palette["o"]!
            for baseX in [4, 10] {
                let x = baseX + ex
                if eyesClosed {
                    px(x, 9, ink); px(x + 1, 9, ink)
                } else {
                    for dy in 0..<3 { px(x, 8 + dy + ey, ink); px(x + 1, 8 + dy + ey, ink) }
                    px(x, 8 + ey, .white)
                }
            }
            let pink = Color(red: 1.0, green: 0.55, blue: 0.70)
            px(2, 11, pink); px(3, 11, pink); px(12, 11, pink); px(13, 11, pink)
            if happy || dancing {
                px(6, 11, ink); px(7, 12, ink); px(8, 12, ink); px(9, 11, ink)
            } else {
                px(7, 11, ink); px(8, 11, ink)
            }
            if phones {
                let band = Color(red: 0.15, green: 0.12, blue: 0.25)
                for c in 4...11 { px(c, 0, band) }
                px(3, 1, band); px(12, 1, band); px(2, 2, band); px(13, 2, band)
                for r in 3...5 { px(1, r, band); px(14, r, band) }
                for r in 6...9 { for c in [0, 1] { px(c, r, PixelPalette.pink) }; for c in [14, 15] { px(c, r, PixelPalette.pink) } }
                px(0, 6, .white.opacity(0.7)); px(14, 6, .white.opacity(0.7))
            }
        }
        .frame(width: 48, height: 48)
        .offset(y: 1)
    }

    // Cú — a little radio owl (Cassette)
    var owl: some View {
        let brown = Color(red: 0.55, green: 0.36, blue: 0.22)
        let flap = (happy || dancing) ? sin(t * 14) * 12 : 0
        return ZStack {
            // ear tufts
            HStack(spacing: 18) {
                Triangle().fill(brown).frame(width: 9, height: 10).rotationEffect(.degrees(-15))
                Triangle().fill(brown).frame(width: 9, height: 10).rotationEffect(.degrees(15))
            }.offset(y: -15)
            // wings
            HStack(spacing: 30) {
                Ellipse().fill(brown.opacity(0.85)).frame(width: 10, height: 20).rotationEffect(.degrees(10 + flap), anchor: .top)
                Ellipse().fill(brown.opacity(0.85)).frame(width: 10, height: 20).rotationEffect(.degrees(-10 - flap), anchor: .top)
            }.offset(y: 8)
            Ellipse().fill(brown).frame(width: 36, height: 40).offset(y: 3)
            Ellipse().fill(CassettePalette.label).frame(width: 22, height: 20).offset(y: 12)
            // chest "tape" stripes
            VStack(spacing: 2) {
                Capsule().fill(CassettePalette.band).frame(width: 14, height: 1.5)
                Capsule().fill(CassettePalette.band.opacity(0.6)).frame(width: 10, height: 1.5)
            }.offset(y: 14)
            Eyes(look: look, closed: eyesClosed, spacing: 2, size: 5, color: Color(white: 0.08),
                 sclera: CassettePalette.note, ring: Color(red: 0.95, green: 0.65, blue: 0.2)).offset(y: -4)
            Triangle().fill(Color(red: 1, green: 0.6, blue: 0.2)).frame(width: 6, height: 5).rotationEffect(.degrees(180)).offset(y: 4)
            // little feet
            HStack(spacing: 8) {
                Capsule().fill(Color(red: 1, green: 0.6, blue: 0.2)).frame(width: 6, height: 3)
                Capsule().fill(Color(red: 1, green: 0.6, blue: 0.2)).frame(width: 6, height: 3)
            }.offset(y: 23)
        }
    }

    // Sứa — a glowing jellyfish (Cực quang)
    var jelly: some View {
        let float = sin(t * 1.6) * 2.5
        return ZStack {
            ForEach(0..<4, id: \.self) { i in
                Tentacle(phase: t * 3 + Double(i), amplitude: dancing ? 3.5 : 2)
                    .stroke(LinearGradient(colors: [skin.accent.opacity(0.8), skin.accent2.opacity(0)], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 6, height: 20)
                    .offset(x: CGFloat(i) * 8 - 12, y: 14)
            }
            Bell()
                .fill(LinearGradient(colors: [skin.accent.opacity(0.95), skin.accent2.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                .frame(width: 40, height: 26)
                .shadow(color: skin.accent.opacity(0.9), radius: 6)
                .overlay(Bell().stroke(Color.white.opacity(0.5), lineWidth: 0.8).frame(width: 40, height: 26))
                .offset(y: -4)
            Ellipse().fill(Color.white.opacity(0.5)).frame(width: 10, height: 5).offset(x: -9, y: -12)
            Eyes(look: look, closed: eyesClosed, spacing: 9, size: 4, color: Color(red: 0.05, green: 0.05, blue: 0.15)).offset(y: -2)
            if happy || dancing {
                Mouth(happy: true).stroke(Color(red: 0.05, green: 0.05, blue: 0.15), lineWidth: 1).frame(width: 5, height: 2.5).offset(y: 3)
            }
        }
        .offset(y: float)
    }

    // Hạc — an origami crane (Giấy)
    var crane: some View {
        let paper = Color(red: 0.99, green: 0.97, blue: 0.92)
        let fold = Color(red: 0.16, green: 0.13, blue: 0.10).opacity(0.35)
        let flap = (happy || dancing) ? sin(t * 10) * 0.25 : 0
        let facingLeft = look.dx < -0.15
        return ZStack {
            // far wing
            Poly(points: [(0.42, 0.55), (0.62, 0.05 + flap), (0.70, 0.55)])
                .fill(Color(red: 0.92, green: 0.89, blue: 0.82)).overlay(Poly(points: [(0.42, 0.55), (0.62, 0.05 + flap), (0.70, 0.55)]).stroke(fold, lineWidth: 0.6))
            // body
            Poly(points: [(0.18, 0.62), (0.50, 0.50), (0.85, 0.62), (0.50, 0.80)])
                .fill(paper).overlay(Poly(points: [(0.18, 0.62), (0.50, 0.50), (0.85, 0.62), (0.50, 0.80)]).stroke(fold, lineWidth: 0.7))
            Poly(points: [(0.50, 0.50), (0.50, 0.80)]).stroke(fold, lineWidth: 0.6)
            // tail
            Poly(points: [(0.80, 0.62), (0.98, 0.30), (0.88, 0.64)]).fill(paper).overlay(Poly(points: [(0.80, 0.62), (0.98, 0.30), (0.88, 0.64)]).stroke(fold, lineWidth: 0.6))
            // neck + head
            Poly(points: [(0.24, 0.62), (0.10, 0.28), (0.18, 0.62)]).fill(paper).overlay(Poly(points: [(0.24, 0.62), (0.10, 0.28), (0.18, 0.62)]).stroke(fold, lineWidth: 0.6))
            Poly(points: [(0.10, 0.28), (0.00, 0.36), (0.13, 0.33)]).fill(skin.accent)
            // near wing
            Poly(points: [(0.36, 0.58), (0.30, 0.10 - flap), (0.58, 0.56)])
                .fill(paper).overlay(Poly(points: [(0.36, 0.58), (0.30, 0.10 - flap), (0.58, 0.56)]).stroke(fold, lineWidth: 0.7))
            // eye
            GeometryReader { g in
                Group {
                    if eyesClosed {
                        Capsule().fill(skin.fg).frame(width: 3, height: 1)
                    } else {
                        Circle().fill(skin.fg).frame(width: 2.6, height: 2.6)
                    }
                }
                .position(x: g.size.width * 0.12, y: g.size.height * 0.31)
            }
        }
        .frame(width: 46, height: 40)
        .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
        .scaleEffect(x: facingLeft ? 1 : -1)     // drawn facing left; turns toward the pointer
        .offset(y: 4)
    }
}

// MARK: - Shapes

struct Eyes: View {
    let look: CGVector
    let closed: Bool
    let spacing: CGFloat
    let size: CGFloat
    var color: Color = .black
    var sclera: Color? = nil
    var ring: Color? = nil

    var body: some View {
        HStack(spacing: spacing) { eye; eye }
    }

    var eye: some View {
        let big = sclera != nil
        let socket = big ? size * 2.6 : size
        return ZStack {
            if let ring { Circle().fill(ring).frame(width: socket + 3, height: socket + 3) }
            if let sclera { Circle().fill(sclera).frame(width: socket, height: socket) }
            if closed {
                Capsule().fill(color).frame(width: big ? socket * 0.7 : size * 1.2, height: 1.6)
            } else {
                ZStack(alignment: .topLeading) {
                    Ellipse().fill(color).frame(width: size, height: big ? size : size * 1.2)
                    Circle().fill(Color.white).frame(width: size * 0.38, height: size * 0.38).offset(x: size * 0.12, y: size * 0.1)
                }
                .offset(x: look.dx * (big ? size * 0.6 : size * 0.35), y: look.dy * (big ? size * 0.6 : size * 0.3))
            }
        }
        .frame(width: socket + 3, height: socket + 3)
    }
}

/// Flat-bottomed dome, like a daifuku sitting on a plate.
struct DaifukuShape: Shape {
    func path(in r: CGRect) -> Path {
        let c: CGFloat = r.height * 0.28
        return Path { p in
            p.move(to: CGPoint(x: r.minX + c, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - c), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                       control1: CGPoint(x: r.maxX, y: r.minY + r.height * 0.25),
                       control2: CGPoint(x: r.maxX - r.width * 0.22, y: r.minY))
            p.addCurve(to: CGPoint(x: r.minX, y: r.maxY - c),
                       control1: CGPoint(x: r.minX + r.width * 0.22, y: r.minY),
                       control2: CGPoint(x: r.minX, y: r.minY + r.height * 0.25))
            p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

/// Small ":3" mouth.
struct CatMouth: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: r.minX + r.width * 0.25, y: r.maxY * 1.4))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - r.width * 0.25, y: r.maxY * 1.4))
        }
    }
}

struct HalfCircle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 2))
        }
    }
}

struct Sakura: View {
    var body: some View {
        ZStack {
            ForEach(0..<5, id: \.self) { i in
                Ellipse().fill(Color(red: 1.0, green: 0.72, blue: 0.80))
                    .overlay(Ellipse().stroke(Color(red: 0.92, green: 0.50, blue: 0.62), lineWidth: 0.5))
                    .frame(width: 4.6, height: 6)
                    .offset(y: -3)
                    .rotationEffect(.degrees(Double(i) * 72))
            }
            Circle().fill(Color(red: 1.0, green: 0.85, blue: 0.4)).frame(width: 2.6, height: 2.6)
        }
    }
}

struct Mouth: Shape {
    var happy: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: happy ? r.maxY * 1.6 : r.maxY))
        return p
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.midX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

struct Poly: Shape {
    let points: [(Double, Double)]
    func path(in r: CGRect) -> Path {
        Path { p in
            for (i, pt) in points.enumerated() {
                let c = CGPoint(x: r.minX + r.width * pt.0, y: r.minY + r.height * pt.1)
                i == 0 ? p.move(to: c) : p.addLine(to: c)
            }
            if points.count > 2 { p.closeSubpath() }
        }
    }
}

struct Bell: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY),
                       control1: CGPoint(x: r.minX, y: r.minY - r.height * 0.25),
                       control2: CGPoint(x: r.maxX, y: r.minY - r.height * 0.25))
            // scalloped hem
            let n = 5
            let w = r.width / CGFloat(n)
            for i in (0..<n).reversed() {
                let x0 = r.minX + CGFloat(i) * w
                p.addQuadCurve(to: CGPoint(x: x0, y: r.maxY), control: CGPoint(x: x0 + w / 2, y: r.maxY + 4))
            }
            p.closeSubpath()
        }
    }
}

struct Tentacle: Shape {
    var phase: Double
    var amplitude: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.midX, y: r.minY))
            for i in 1...10 {
                let y = r.minY + r.height * CGFloat(i) / 10
                let x = r.midX + amplitude * CGFloat(sin(phase + Double(i) * 0.7)) * CGFloat(i) / 10
                p.addLine(to: CGPoint(x: x, y: y))
            }
        }
    }
}

struct Headphones: View {
    let color: Color
    var body: some View {
        ZStack(alignment: .bottom) {
            Arc().stroke(Color(white: 0.15), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .padding(.horizontal, 5).padding(.bottom, 6)
            HStack {
                RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 9, height: 13)
                Spacer()
                RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 9, height: 13)
            }
        }
    }
}

struct Arc: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.6))
        }
    }
}

extension SkinID {
    var petName: String {
        switch self {
        case .standard: return "Mochi"
        case .pixel: return "Bit"
        case .cassette: return "Cú"
        case .aurora: return "Sứa"
        case .paper: return "Hạc"
        }
    }
    var petBlurb: String {
        switch self {
        case .standard: return "bánh mochi tròn xoe"
        case .pixel: return "slime 8-bit"
        case .cassette: return "cú mê radio"
        case .aurora: return "sứa phát sáng"
        case .paper: return "hạc giấy origami"
        }
    }
}

// MARK: - Laptop (shown while an agent works)

/// A tiny laptop seen from behind: lid with a glowing logo in the agent's colour, keyboard base below.
struct Laptop: View {
    let color: Color
    let t: Double
    var waiting = false

    var body: some View {
        let glow = waiting ? 0.35 : 0.55 + 0.35 * abs(sin(t * 3))
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.58)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 2.5, style: .continuous).stroke(Color.black.opacity(0.35), lineWidth: 0.6)
                Circle().fill(color.opacity(glow)).frame(width: 5, height: 5)
                    .shadow(color: color.opacity(glow), radius: 2.5)
            }
            .frame(width: 24, height: 15)
            Capsule().fill(Color(white: 0.45)).frame(width: 30, height: 3)
                .overlay(Capsule().stroke(Color.black.opacity(0.3), lineWidth: 0.5))
        }
    }
}
