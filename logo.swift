// Ajan Paneli logosu:  swift logo.swift <klasör>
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
    /// Aynı şekli yüzün iki yanına çizer.
    func both(_ f: () -> Void) {
        f(); c.saveGState(); c.translateBy(x: 1024, y: 0); c.scaleBy(x: -1, y: 1); f(); c.restoreGState()
    }
    func shadow(_ blur: CGFloat, _ dy: CGFloat, _ a: CGFloat, _ f: () -> Void) {
        c.saveGState(); c.setShadow(offset: .init(width: 0, height: -dy), blur: blur, color: cg(0x1A0B20, a))
        c.beginTransparencyLayer(auxiliaryInfo: nil); f(); c.endTransparencyLayer(); c.restoreGState()
    }

    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath { CGPath(ellipseIn: R(x - w / 2, y - h / 2, w, h), transform: nil) }
    func eye(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        fill(rr(R(x - w / 2, y - h / 2, w, h), w / 2), cg(0x2A1A2E))
        fill(oval(x - w * 0.12, y - h * 0.24, w * 0.42, w * 0.42), cg(0xFFFFFF))
    }
    func happyEye(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ t: CGFloat) {
        line(path { $0.move(to: P(x - w / 2, y + w * 0.22)); $0.addQuadCurve(to: P(x + w / 2, y + w * 0.22), control: P(x, y - w * 0.65)) }, cg(0x2A1A2E), t)
    }
    func smile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ t: CGFloat) {
        line(path { $0.move(to: P(x - w / 2, y)); $0.addQuadCurve(to: P(x + w / 2, y), control: P(x, y + w * 0.75)) }, cg(0x2A1A2E), t)
    }
    func mouth(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        let m = path { p in p.move(to: P(x - w / 2, y)); p.addLine(to: P(x + w / 2, y)); p.addCurve(to: P(x - w / 2, y), control1: P(x + w / 2, y + h * 1.3), control2: P(x - w / 2, y + h * 1.3)) }
        fill(m, cg(0x5A1F35)); c.saveGState(); c.addPath(m); c.clip(); fill(oval(x, y + h, w * 0.8, h * 0.8), cg(0xFF7D92)); c.restoreGState()
    }
    func cheeks(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat, _ w: CGFloat, _ color: UInt32) {
        for m in [-1.0, 1.0] as [CGFloat] { fill(oval(x + m * d, y, w, w * 0.62), cg(color, 0.75)) }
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



extension Art {
    /// Geometrik ajan; (x, y) gövdenin ortası, u bir hücre.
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
let blue: UInt32 = 0x4C9DFF, amber: UInt32 = 0xFFB32E, green: UInt32 = 0x3DD68C, coral: UInt32 = 0xE9805A

// 1) İpler: kontrol çubuğuna bağlı üç ajan
icon("ipler", 0x3A2F6B, 0x191433) { a in
    a.glow(P(512, 300), 380, 0x8F7BFF, 0.35)
    let team: [(CGFloat, CGFloat, UInt32)] = [(262, 640, blue), (512, 740, coral), (762, 640, green)]
    for (x, y, _) in team {
        for d in [-66.0, 66] as [CGFloat] { a.line(a.path { $0.move(to: P(x + d * 0.6, 290)); $0.addLine(to: P(x + d, y - 70)) }, cg(0xFFFFFF, 0.75), 9) }
    }
    a.shadow(24, 12, 0.5) {
        a.line(a.path { $0.move(to: P(512, 196)); $0.addLine(to: P(512, 350)) }, cg(0xE7E2FF), 58)
        a.line(a.path { $0.move(to: P(208, 274)); $0.addLine(to: P(816, 274)) }, cg(0xFFFFFF), 66)
    }
    for (x, y, k) in team { a.shadow(14, 7, 0.4) { a.agent(x, y, 19, k) } }
}
// 2) Ekip seçimi: strateji oyunundaki gibi ajanları seçen imleç
icon("secim", 0x22C7A5, 0x0A7C74) { a in
    let box = a.rr(R(186, 196, 560, 500), 44)
    a.fill(box, cg(0xFFFFFF, 0.20)); a.c.saveGState(); a.c.setLineDash(phase: 0, lengths: [62, 46]); a.line(box, cg(0xFFFFFF), 20); a.c.restoreGState()
    for (x, y, k) in [(328.0, 322.0, UInt32(0xFFFFFF)), (604, 322, 0xFFFFFF), (328, 570, 0xFFFFFF), (604, 570, 0xFFD23F)] as [(CGFloat, CGFloat, UInt32)] { a.shadow(12, 6, 0.25) { a.agent(x, y, 18, k, eyes: 0x0B5F5C) } }
    let cur = a.path { p in
        p.move(to: P(628, 566)); for q in [P(628, 830), P(690, 771), P(734, 862), P(791, 835), P(747, 746), P(835, 742)] { p.addLine(to: q) }; p.closeSubpath()
    }
    a.shadow(24, 12, 0.45) { a.line(cur, cg(0xFFFFFF), 44); a.fill(cur, cg(0x15161D)) }
}
// 3) Komuta merkezi: bir merkezden ajanlara giden hatlar
icon("merkez", 0x20243A, 0x0C0E1A) { a in
    let c = P(512, 512)
    a.glow(c, 380, 0xFF7A45, 0.45)
    let team: [(CGFloat, CGFloat, UInt32)] = [(268, 272, blue), (756, 272, green), (268, 768, amber), (756, 768, blue)]
    for (x, y, k) in team {
        a.line(a.path { $0.move(to: c); $0.addLine(to: P(x, y)) }, cg(k, 0.35), 40); a.line(a.path { $0.move(to: c); $0.addLine(to: P(x, y)) }, cg(k), 16)
    }
    for (x, y, k) in team { a.fill(a.rr(R(x - 132, y - 104, 264, 208), 54), cg(0x171A2B)); a.agent(x, y, 20, k) }
    a.shadow(30, 10, 0.5) { a.grad(a.oval(512, 512, 236, 236), 0xFFA47A, 0xE4602F) }
    // >_ : komut veren sensin
    a.line(a.path { $0.move(to: P(458, 466)); $0.addLine(to: P(504, 512)); $0.addLine(to: P(458, 558)) }, cg(0xFFFFFF), 26)
    a.line(a.path { $0.move(to: P(530, 560)); $0.addLine(to: P(574, 560)) }, cg(0xFFFFFF), 26)
}
// 4) Operatör: kulaklıklı lider, arkasında ekibi
icon("operator", 0xF08A5F, 0xC24E2B) { a in
    for (x, k) in [(262.0, UInt32(0x7A2B14)), (512, 0x7A2B14), (762, 0x7A2B14)] as [(CGFloat, UInt32)] { a.agent(x, 262, 17, k, eyes: 0xF5A27E) }
    a.c.saveGState(); a.c.translateBy(x: 512, y: 640); a.c.scaleBy(x: 0.86, y: 0.86); a.c.translateBy(x: -512, y: -576)
    a.shadow(34, 14, 0.4) { a.agent(512, 606, 52, 0xFFF6EE, eyes: 0x2A1720) }
    let ink = cg(0x1C1826)
    a.line(a.path { $0.move(to: P(286, 500)); $0.addCurve(to: P(738, 500), control1: P(286, 250), control2: P(738, 250)) }, ink, 40)
    for x in [250, 694] as [CGFloat] { a.shadow(14, 6, 0.4) { a.fill(a.rr(R(x, 462, 80, 168), 38), ink) } }
    a.line(a.path { $0.move(to: P(292, 610)); $0.addQuadCurve(to: P(452, 682), control: P(306, 690)) }, ink, 24)
    a.fill(a.rr(R(436, 656, 92, 52), 26), ink); a.fill(a.oval(734, 546, 34, 34), cg(green))
    a.c.restoreGState()
}
