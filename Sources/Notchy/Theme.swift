import AppKit
import CoreImage
import SwiftUI

// MARK: - Skins

enum SkinID: String, CaseIterable, Identifiable {
    case standard, pixel, cassette, aurora, paper
    var id: String { rawValue }
}

/// Everything a view needs to draw itself in the current look.
struct Skin {
    enum Shape { case capsule, pixel, key, glass, ink }

    let id: SkinID
    let name: String
    let tagline: String
    let fg: Color
    let accent: Color
    let accent2: Color
    let good: Color, warn: Color, bad: Color
    let cardFill: Color
    let cardStroke: Color
    let cardRadius: CGFloat
    let shape: Shape
    let segmentedBars: Bool
    let pixelArt: Bool
    let bodyFont: (CGFloat, Font.Weight) -> Font
    let labelFont: (CGFloat) -> Font
    let labelTracking: CGFloat

    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { bodyFont(size, weight) }
    func label(_ size: CGFloat = 9) -> Font { labelFont(size) }
    var dim: Color { fg.opacity(0.55) }
    var faint: Color { fg.opacity(0.35) }
    var track: Color { fg.opacity(0.13) }

    static func of(_ id: SkinID) -> Skin {
        switch id {
        case .standard: return standard
        case .pixel: return pixel
        case .cassette: return cassette
        case .aurora: return aurora
        case .paper: return paper
        }
    }

    static let standard = Skin(
        id: .standard, name: "Mặc định", tagline: "Đen tuyền, gọn như macOS",
        fg: .white, accent: .white, accent2: .orange,
        good: .green, warn: .orange, bad: .red,
        cardFill: .white.opacity(0.07), cardStroke: .clear, cardRadius: 12, shape: .capsule,
        segmentedBars: false, pixelArt: false,
        bodyFont: { .system(size: $0, weight: $1) },
        labelFont: { .system(size: $0, weight: .bold) }, labelTracking: 1)

    static let pixel = Skin(
        id: .pixel, name: "Pixel", tagline: "Máy chơi game 8-bit",
        fg: Color(red: 0.91, green: 0.88, blue: 1.0), accent: PixelPalette.pink, accent2: Color(red: 0.4, green: 0.95, blue: 0.75),
        good: Color(red: 0.4, green: 0.95, blue: 0.55), warn: Color(red: 1, green: 0.8, blue: 0.3), bad: Color(red: 1, green: 0.35, blue: 0.4),
        cardFill: Color(red: 0.13, green: 0.10, blue: 0.24), cardStroke: PixelPalette.dim, cardRadius: 0, shape: .pixel,
        segmentedBars: true, pixelArt: true,
        bodyFont: { size, _ in .custom("Monaco", size: size) },
        labelFont: { .custom("Monaco", size: $0) }, labelTracking: 0.5)

    static let cassette = Skin(
        id: .cassette, name: "Cassette", tagline: "Máy băng ấm áp thập niên 80",
        fg: CassettePalette.label, accent: CassettePalette.band, accent2: CassettePalette.note,
        good: Color(red: 0.62, green: 0.82, blue: 0.45), warn: CassettePalette.band, bad: CassettePalette.marker,
        cardFill: CassettePalette.plate, cardStroke: CassettePalette.shellEdge, cardRadius: 6, shape: .key,
        segmentedBars: false, pixelArt: false,
        bodyFont: { size, w in .custom(w == .regular ? "AmericanTypewriter" : "AmericanTypewriter-Semibold", size: size) },
        labelFont: { .custom("Marker Felt", size: $0 * 1.35) }, labelTracking: 0.2)

    static let aurora = Skin(
        id: .aurora, name: "Cực quang", tagline: "Kính mờ trên nền ánh sáng trôi",
        fg: .white, accent: Color(red: 0.55, green: 0.85, blue: 1.0), accent2: Color(red: 0.85, green: 0.6, blue: 1.0),
        good: Color(red: 0.45, green: 1.0, blue: 0.8), warn: Color(red: 1.0, green: 0.75, blue: 0.45), bad: Color(red: 1.0, green: 0.45, blue: 0.6),
        cardFill: .white.opacity(0.10), cardStroke: .white.opacity(0.18), cardRadius: 16, shape: .glass,
        segmentedBars: false, pixelArt: false,
        bodyFont: { .system(size: $0, weight: $1, design: .rounded) },
        labelFont: { .system(size: $0, weight: .semibold, design: .rounded) }, labelTracking: 1.2)

    static let paper = Skin(
        id: .paper, name: "Giấy", tagline: "Sổ tay giấy kem, mực đen",
        fg: Color(red: 0.16, green: 0.13, blue: 0.10), accent: Color(red: 0.75, green: 0.16, blue: 0.12), accent2: Color(red: 0.12, green: 0.32, blue: 0.55),
        good: Color(red: 0.18, green: 0.48, blue: 0.25), warn: Color(red: 0.78, green: 0.45, blue: 0.08), bad: Color(red: 0.75, green: 0.16, blue: 0.12),
        cardFill: Color(red: 0.16, green: 0.13, blue: 0.10).opacity(0.05), cardStroke: Color(red: 0.16, green: 0.13, blue: 0.10).opacity(0.25),
        cardRadius: 3, shape: .ink,
        segmentedBars: false, pixelArt: false,
        bodyFont: { size, w in .custom(w == .regular ? "Baskerville" : "Baskerville-SemiBold", size: size * 1.1) },
        labelFont: { .custom("Baskerville-SemiBoldItalic", size: $0 * 1.25) }, labelTracking: 0.3)
}

@MainActor
final class ThemeStore: ObservableObject {
    @Published var id: SkinID {
        didSet { UserDefaults.standard.set(id.rawValue, forKey: "skin") }
    }
    var skin: Skin { Skin.of(id) }

    init() {
        id = SkinID(rawValue: UserDefaults.standard.string(forKey: "skin") ?? "") ?? .standard
    }
}

private struct SkinKey: EnvironmentKey { static let defaultValue = Skin.standard }
extension EnvironmentValues {
    var skin: Skin {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}

enum CassettePalette {
    static let shell = Color(red: 0.17, green: 0.15, blue: 0.13)
    static let shellEdge = Color(red: 0.29, green: 0.25, blue: 0.22)
    static let plate = Color(red: 0.12, green: 0.105, blue: 0.095)
    static let label = Color(red: 0.94, green: 0.89, blue: 0.80)
    static let band = Color(red: 1.0, green: 0.54, blue: 0.36)
    static let key = Color(red: 0.91, green: 0.86, blue: 0.76)
    static let keyDown = Color(red: 0.79, green: 0.71, blue: 0.56)
    static let note = Color(red: 1.0, green: 0.96, blue: 0.72)
    static let marker = Color(red: 0.89, green: 0.23, blue: 0.23)
}

enum PixelPalette {
    static let border = Color(red: 0.91, green: 0.88, blue: 1.0)
    static let shadow = Color(red: 0.23, green: 0.18, blue: 0.40)
    static let pink = Color(red: 1.0, green: 0.43, blue: 0.66)
    static let dim = Color(red: 0.42, green: 0.37, blue: 0.65)
}

// MARK: - Backgrounds

/// What fills the expanded notch.
struct SkinBackdrop: View {
    @Environment(\.skin) var k

    var body: some View {
        switch k.id {
        case .standard:
            Color.black
        case .pixel:
            ZStack {
                Color(red: 0.06, green: 0.04, blue: 0.12)
                Canvas { ctx, size in   // dotted grid like an old LCD
                    for x in stride(from: 4.0, to: size.width, by: 8) {
                        for y in stride(from: 4.0, to: size.height, by: 8) {
                            ctx.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.white.opacity(0.06)))
                        }
                    }
                }
            }
        case .cassette:
            ZStack {
                LinearGradient(colors: [CassettePalette.shell, Color(red: 0.10, green: 0.09, blue: 0.08)],
                               startPoint: .top, endPoint: .bottom)
                VStack(spacing: 2) { Spacer()
                    Rectangle().fill(CassettePalette.band).frame(height: 2)
                    Rectangle().fill(CassettePalette.note.opacity(0.6)).frame(height: 1.5).padding(.bottom, 3) }
            }
        case .aurora:
            AuroraBackdrop()
        case .paper:
            ZStack {
                Color(red: 0.97, green: 0.94, blue: 0.87)
                Canvas { ctx, size in   // ruled lines
                    for y in stride(from: 50.0, to: size.height, by: 22) {
                        ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.6)),
                                 with: .color(Color(red: 0.3, green: 0.45, blue: 0.7).opacity(0.12)))
                    }
                }
            }
        }
    }
}

struct AuroraBackdrop: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate / 6
            ZStack {
                Color(red: 0.03, green: 0.03, blue: 0.08)
                blob(Color(red: 0.2, green: 0.9, blue: 0.75), x: 0.25 + 0.15 * sin(t), y: 0.75 + 0.1 * cos(t * 1.3), r: 220)
                blob(Color(red: 0.45, green: 0.35, blue: 1.0), x: 0.7 + 0.15 * cos(t * 0.8), y: 0.6 + 0.15 * sin(t * 1.1), r: 260)
                blob(Color(red: 1.0, green: 0.4, blue: 0.7), x: 0.5 + 0.25 * sin(t * 0.6), y: 1.0, r: 200)
            }
            .overlay(Color.black.opacity(0.2))
        }
    }
    func blob(_ c: Color, x: Double, y: Double, r: CGFloat) -> some View {
        GeometryReader { g in
            Circle().fill(RadialGradient(colors: [c.opacity(0.55), c.opacity(0)], center: .center, startRadius: 0, endRadius: r))
                .frame(width: r * 2, height: r * 2)
                .position(x: g.size.width * x, y: g.size.height * y)
        }
    }
}

// MARK: - Building blocks

struct SkinCard: ViewModifier {
    @Environment(\.skin) var k
    var padding: CGFloat = 10

    func body(content: Content) -> some View {
        content.padding(padding).background(background)
    }

    @ViewBuilder var background: some View {
        switch k.shape {
        case .pixel:
            ZStack {
                Rectangle().fill(PixelPalette.shadow).offset(x: 3, y: 3)
                Rectangle().fill(k.cardFill)
                Rectangle().strokeBorder(k.cardStroke, lineWidth: 2)
            }
        case .key:
            RoundedRectangle(cornerRadius: k.cardRadius).fill(k.cardFill)
                .overlay(RoundedRectangle(cornerRadius: k.cardRadius).stroke(k.cardStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 0, y: 2)
        case .glass:
            RoundedRectangle(cornerRadius: k.cardRadius, style: .continuous).fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: k.cardRadius, style: .continuous).fill(k.cardFill))
                .overlay(RoundedRectangle(cornerRadius: k.cardRadius, style: .continuous).stroke(k.cardStroke, lineWidth: 0.8))
        case .ink:
            RoundedRectangle(cornerRadius: k.cardRadius).fill(k.cardFill)
                .overlay(RoundedRectangle(cornerRadius: k.cardRadius).stroke(k.cardStroke, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
        case .capsule:
            RoundedRectangle(cornerRadius: k.cardRadius, style: .continuous).fill(k.cardFill)
        }
    }
}

extension View {
    func skinCard(padding: CGFloat = 10) -> some View { modifier(SkinCard(padding: padding)) }
}

/// Header label (small caps, tracked), in the skin's label font.
struct SkinLabel: View {
    @Environment(\.skin) var k
    let text: String
    var color: Color?
    var size: CGFloat = 9
    var body: some View {
        Text(k.id == .cassette || k.id == .paper ? Self.titleCase(text) : text.uppercased())
            .font(k.label(size)).tracking(k.labelTracking)
            .foregroundStyle(color ?? k.dim)
            .lineLimit(1)
    }

    static func titleCase(_ s: String) -> String {
        s.split(separator: " ", omittingEmptySubsequences: false).map { w -> String in
            let word = String(w)
            if word.count <= 4, word == word.uppercased(), word.contains(where: \.isLetter) { return word }
            return word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }
}

/// Progress bar: capsule, or segmented blocks for Pixel.
struct SkinBar: View {
    @Environment(\.skin) var k
    let fraction: Double
    let color: Color
    var height: CGFloat = 5

    var body: some View {
        let f = min(1, max(0, fraction))
        if k.segmentedBars {
            PixelSegments(ratio: f, accent: color, empty: k.track).frame(height: height + 2)
        } else if k.id == .paper {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(k.fg.opacity(0.15)).frame(height: 1)
                    Rectangle().fill(color).frame(width: g.size.width * f, height: height - 1)
                }.frame(maxHeight: .infinity)
            }.frame(height: height)
        } else {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(k.track)
                    Capsule().fill(color).frame(width: g.size.width * f)
                        .shadow(color: k.id == .aurora ? color.opacity(0.8) : .clear, radius: 4)
                }
            }.frame(height: height)
        }
    }
}

/// Button / chip background per skin.
struct SkinButtonBackground: View {
    @Environment(\.skin) var k
    var prominent = false
    var selected = false
    var hover = false
    var secondary = false

    var body: some View {
        let on = prominent || selected
        switch k.shape {
        case .pixel:
            ZStack {
                if on { Rectangle().fill(PixelPalette.shadow).offset(x: 2, y: 2) }
                Rectangle().fill(on ? k.accent : (hover ? k.fg.opacity(0.12) : .clear))
                Rectangle().strokeBorder(on ? k.accent : PixelPalette.dim, lineWidth: 2)
            }
        case .key:
            RoundedRectangle(cornerRadius: 3).fill(on ? CassettePalette.keyDown : CassettePalette.key.opacity(hover ? 1 : 0.9))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(red: 0.48, green: 0.42, blue: 0.32)))
                .shadow(color: .black.opacity(0.6), radius: 0, y: on ? 0.5 : 2)
                .offset(y: on ? 1.5 : 0)
        case .glass:
            Capsule().fill(on ? AnyShapeStyle(LinearGradient(colors: [k.accent, k.accent2], startPoint: .leading, endPoint: .trailing))
                              : AnyShapeStyle(Color.white.opacity(hover ? 0.18 : 0.08)))
                .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 0.6))
        case .ink:
            if on {
                Capsule().fill(k.fg)
            } else {
                Capsule().stroke(k.fg.opacity(hover ? 0.7 : 0.35), lineWidth: 1)
            }
        case .capsule:
            Capsule().fill(on ? Color.white.opacity(prominent ? (hover ? 0.85 : 1) : 0.16)
                              : Color.white.opacity(hover ? (secondary ? 0.22 : 0.12) : (secondary ? 0.13 : 0)))
        }
    }

    /// Text color to use on top of this background.
    static func ink(_ k: Skin, on: Bool) -> Color {
        guard on else { return k.fg }
        switch k.shape {
        case .key: return Color(red: 0.17, green: 0.15, blue: 0.13)
        case .pixel: return Color(red: 0.06, green: 0.04, blue: 0.12)
        case .glass: return Color(red: 0.05, green: 0.05, blue: 0.12)
        case .ink: return Color(red: 0.97, green: 0.94, blue: 0.87)
        case .capsule: return k.fg
        }
    }
}

/// SF Symbol, or a hand-placed pixel glyph in the Pixel skin.
struct SkinIcon: View {
    @Environment(\.skin) var k
    let symbol: String
    var size: CGFloat = 11

    var body: some View {
        if k.pixelArt, let rows = PixelGlyphs.rows[symbol] {
            PixelShape(rows: rows).fill(.foreground).frame(width: size + 3, height: size + 3)
        } else {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
        }
    }
}

// MARK: - Pieces adapted from Roost (github.com/letoan1/notch-app, MIT License,
// Copyright (c) 2026 letoan1 and Roost contributors). See THIRD_PARTY_NOTICES.md.

/// Segmented progress bar, Pixel style.
struct PixelSegments: View {
    let ratio: Double
    let accent: Color
    var empty: Color = .white.opacity(0.18)
    var count = 16

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { i in
                Rectangle().fill(Double(i) / Double(count) < ratio ? accent : empty)
            }
        }
    }
}

/// Draws a glyph from rows of "1"/"." cells.
struct PixelShape: SwiftUI.Shape {
    let rows: [String]
    func path(in rect: CGRect) -> Path {
        let cols = rows.map(\.count).max() ?? 1
        let cell = floor(min(rect.width / CGFloat(cols), rect.height / CGFloat(rows.count)))
        let x0 = rect.midX - cell * CGFloat(cols) / 2, y0 = rect.midY - cell * CGFloat(rows.count) / 2
        var p = Path()
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() where ch == "1" {
                p.addRect(CGRect(x: x0 + CGFloat(c) * cell, y: y0 + CGFloat(r) * cell, width: cell, height: cell))
            }
        }
        return p
    }
}

enum PixelGlyphs {
    static let rows: [String: [String]] = [
        "music.note": ["...11", "..111", "..1.1", "..1..", "111..", "111.."],
        "cpu": ["1.1.1", "11111", "1...1", "11111", "1.1.1"],
        "power": ["..1..", "1.1.1", "1...1", "1...1", ".111."],
        "sparkles": ["..1..", "..1..", "11111", "..1..", "..1.."],
        "paintpalette": [".111.", "1.1.1", "11111", "11..1", ".111."],
        "play.fill": ["1....", "111..", "11111", "111..", "1...."],
        "pause.fill": ["11.11", "11.11", "11.11", "11.11", "11.11"],
        "forward.fill": ["1.1..", "11.1.", "111.1", "11.1.", "1.1.."],
        "backward.fill": ["..1.1", ".1.11", "1.111", ".1.11", "..1.1"],
        "arrow.clockwise": [".111.", "1...1", "1..11", "1....", ".111."],
    ]
}

extension NSImage {
    private static let pixelCache = NSCache<NSImage, NSImage>()

    /// Downsample to size×size cells and posterize for an 8-bit look; show with .interpolation(.none).
    func pixelated(_ size: Int = 40) -> NSImage {
        if let cached = Self.pixelCache.object(forKey: self) { return cached }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return self }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .medium
        draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        var small = NSImage(size: NSSize(width: size, height: size))
        small.addRepresentation(rep)
        if let cg = rep.cgImage {
            let poster = CIImage(cgImage: cg).applyingFilter("CIColorPosterize", parameters: ["inputLevels": 6])
            if let out = CIContext().createCGImage(poster, from: poster.extent) {
                small = NSImage(cgImage: out, size: NSSize(width: size, height: size))
            }
        }
        Self.pixelCache.setObject(small, forKey: self)
        return small
    }
}
