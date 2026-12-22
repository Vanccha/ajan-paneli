// Agent Panel icon:  swift icon.swift <folder>
import AppKit

let out = CommandLine.arguments[1]
func cg(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: x, y: y) }
func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { .init(x: x, y: y, width: w, height: h) }

struct Art {
    let c: CGContext
    func rr(_ r: CGRect, _ k: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil) }
    func path(_ f: (CGMutablePath) -> Void) -> CGPath { let p = CGMutablePath(); f(p); return p }
    func fill(_ p: CGPath, _ color: CGColor) { c.addPath(p); c.setFillColor(color); c.fillPath() }
    func grad(_ p: CGPath, _ top: UInt32, _ bottom: UInt32) {
        c.saveGState(); c.addPath(p); c.clip()
        let b = p.boundingBox
        let g = CGGradient(colorsSpace: nil, colors: [cg(top), cg(bottom)] as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: P(b.midX, b.minY), end: P(b.midX, b.maxY), options: [])
        c.restoreGState()
    }
    func glow(_ p: CGPoint, _ r: CGFloat, _ color: UInt32, _ a: CGFloat) {
        let g = CGGradient(colorsSpace: nil, colors: [cg(color, a), cg(color, 0)] as CFArray, locations: nil)!
        c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }
    func line(_ p: CGPath, _ color: CGColor, _ w: CGFloat) {
        c.addPath(p); c.setStrokeColor(color); c.setLineWidth(w); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
    }
    func shadow(_ blur: CGFloat, _ dy: CGFloat, _ a: CGFloat, _ f: () -> Void) {
        c.saveGState(); c.setShadow(offset: .init(width: 0, height: -dy), blur: blur, color: cg(0x1A0B20, a))
        c.beginTransparencyLayer(auxiliaryInfo: nil); f(); c.endTransparencyLayer(); c.restoreGState()
    }

    /// A geometric agent; (x, y) is the middle of the body, u is one cell.
    func agent(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ color: UInt32, eyes: UInt32 = 0x14151C) {
        let m = path { p in
            for r in [R(-4, -4, 8, 6), R(-6, -2, 12, 2), R(-4, 2, 1, 2), R(-2, 2, 1, 2), R(1, 2, 1, 2), R(3, 2, 1, 2)] {
                p.addRect(R(x + r.minX * u, y + r.minY * u, r.width * u, r.height * u))
            }
        }
        fill(m, cg(color))
        for ex in [-2.5, 1.5] as [CGFloat] { fill(CGPath(rect: R(x + ex * u, y - 2.5 * u, u, 2 * u), transform: nil), cg(eyes)) }
    }
}

func icon(_ name: String, _ top: UInt32, _ bottom: UInt32, _ draw: (Art) -> Void) {
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
    let a = Art(c: ctx), base = a.rr(R(100, 100, 824, 824), 186)
    a.shadow(24, 10, 0.35) { a.fill(base, cg(bottom)) }
    ctx.addPath(base); ctx.clip()
    a.grad(base, top, bottom)
    draw(a)
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: out + "/\(name).png"))
}

// Three agents hanging from one control bar
icon("icon", 0x3A2F6B, 0x191433) { a in
    a.glow(P(512, 300), 380, 0x8F7BFF, 0.35)
    let team: [(CGFloat, CGFloat, UInt32)] = [(262, 640, UInt32(0x4C9DFF)), (512, 740, UInt32(0xE9805A)), (762, 640, UInt32(0x3DD68C))]
    for (x, y, _) in team {
        for d in [-66.0, 66] as [CGFloat] { a.line(a.path { $0.move(to: P(x + d * 0.6, 290)); $0.addLine(to: P(x + d, y - 70)) }, cg(0xFFFFFF, 0.75), 9) }
    }
    a.shadow(24, 12, 0.5) {
        a.line(a.path { $0.move(to: P(512, 196)); $0.addLine(to: P(512, 350)) }, cg(0xE7E2FF), 58)
        a.line(a.path { $0.move(to: P(208, 274)); $0.addLine(to: P(816, 274)) }, cg(0xFFFFFF), 66)
    }
    for (x, y, k) in team { a.shadow(14, 7, 0.4) { a.agent(x, y, 19, k) } }
}
