// Draws the Notchy app icon at 1024×1024.  Usage: swift scripts/make_icon.swift out.png
import AppKit
import CoreGraphics

let S: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Work in top-left coordinates.
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
}

// 1. Squircle body (macOS grid: 824pt body, ~185pt corner)
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: rgb(0x000000, 0.45))
ctx.addPath(squircle); ctx.setFillColor(rgb(0x14102A)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(0x3A2C78), rgb(0x1B1440), rgb(0x0B0918)], [0, 0.55, 1]),
                       start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])

// warm glow rising from the bottom, like a screen lit by the notch
ctx.drawRadialGradient(gradient([rgb(0xFF8A4C, 0.75), rgb(0xFF4F8B, 0.35), rgb(0xFF4F8B, 0)], [0, 0.45, 1]),
                       startCenter: CGPoint(x: 512, y: 980), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 980), endRadius: 560, options: [])
// cool rim light at the top
ctx.drawRadialGradient(gradient([rgb(0x8FA8FF, 0.35), rgb(0x8FA8FF, 0)], [0, 1]),
                       startCenter: CGPoint(x: 512, y: 60), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 60), endRadius: 520, options: [])

// 2. The notch, dropping open from the top edge
func notchPath(_ r: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX, y: r.minY))
    p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
    p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - bottom))
    p.addQuadCurve(to: CGPoint(x: r.minX + top + bottom, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
    p.addLine(to: CGPoint(x: r.maxX - top - bottom, y: r.maxY))
    p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - bottom), control: CGPoint(x: r.maxX - top, y: r.maxY))
    p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
    p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
    p.closeSubpath()
    return p
}
let notchRect = CGRect(x: 232, y: 100, width: 560, height: 360)
let notch = notchPath(notchRect, top: 44, bottom: 120)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 24), blur: 60, color: rgb(0x000000, 0.7))
ctx.addPath(notch); ctx.setFillColor(rgb(0x050407)); ctx.fillPath()
ctx.restoreGState()
// faint edge highlight on the notch
ctx.addPath(notch); ctx.setStrokeColor(rgb(0xFFFFFF, 0.08)); ctx.setLineWidth(3); ctx.strokePath()

// 3. Inside the notch: equalizer bars (music) + sparkle (Claude)
let barW: CGFloat = 30
let bars: [(x: CGFloat, h: CGFloat)] = [(352, 96), (398, 160), (444, 120), (490, 72)]
let barMid: CGFloat = 290
for b in bars {
    let r = CGRect(x: b.x, y: barMid - b.h / 2, width: barW, height: b.h)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil))
    ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(0x7CFFB2), rgb(0x2BD97C)], [0, 1]),
                           start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: [])
    ctx.restoreGState()
}

func sparkle(center c: CGPoint, radius R: CGFloat, waist w: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: c.x, y: c.y - R))
    p.addQuadCurve(to: CGPoint(x: c.x + R, y: c.y), control: CGPoint(x: c.x + w, y: c.y - w))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + R), control: CGPoint(x: c.x + w, y: c.y + w))
    p.addQuadCurve(to: CGPoint(x: c.x - R, y: c.y), control: CGPoint(x: c.x - w, y: c.y + w))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - R), control: CGPoint(x: c.x - w, y: c.y - w))
    p.closeSubpath()
    return p
}
let star = sparkle(center: CGPoint(x: 628, y: 284), radius: 86, waist: 16)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: rgb(0xFF9A4D, 0.9))
ctx.addPath(star); ctx.setFillColor(rgb(0xFFB066)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(star); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(0xFFE2B0), rgb(0xFF8A3D)], [0, 1]),
                       start: CGPoint(x: 628, y: 198), end: CGPoint(x: 628, y: 370), options: [])
ctx.restoreGState()
let small = sparkle(center: CGPoint(x: 694, y: 196), radius: 24, waist: 5)
ctx.addPath(small); ctx.setFillColor(rgb(0xFFD9A8)); ctx.fillPath()

// 4. Three status dots under the notch (music · Claude · system)
let dots: [(CGFloat, UInt32)] = [(452, 0x2BD97C), (512, 0xFF8A3D), (572, 0x6E8BFF)]
for (x, c) in dots {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: rgb(c, 0.9))
    ctx.addEllipse(in: CGRect(x: x - 17, y: 560, width: 34, height: 34))
    ctx.setFillColor(rgb(c)); ctx.fillPath()
    ctx.restoreGState()
}
ctx.restoreGState()

// subtle top highlight on the squircle edge
ctx.addPath(squircle); ctx.setStrokeColor(rgb(0xFFFFFF, 0.10)); ctx.setLineWidth(4); ctx.strokePath()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
