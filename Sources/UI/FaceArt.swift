import SwiftUI

/// Everything about one moment of Freddy's face. All 0...1 except tilt (degrees), dx/dy/breath (points in the
/// 800 x 984 drawing) and lookX/lookY (-1...1).
struct FacePose {
    var jaw = 0.0, round = 0.0, spread = 0.0, smile = 0.35
    var blink = 0.0, brow = 0.0
    var tilt = 0.0, dx = 0.0, dy = 0.0, breath = 0.0
    var lookX = 0.0, lookY = 0.0
}

/// Freddy's animated face, drawn entirely from shapes so it moves smoothly at any frame rate: a woman with an
/// auburn bob, brown eyes and a warm smile. A straight port of FreddyFace/cartoon/face.js (style "bob", nose C,
/// mouth version 2); the drawing space is 800 x 984 and is scaled to fit.
enum FaceArt {
    static let canvasSize = CGSize(width: 800, height: 984)

    private static let CX = 400.0
    private static let skin = hex(0xf2c4a3), skinL = hex(0xfbdcc6), skinD = hex(0xd99a7c)
    private static let hair = hex(0x8a3f22), hairD = hex(0x4e1f10), hairL = hex(0xc4703f)
    private static let iris = [hex(0xd2a066), hex(0x9a6532), hex(0x61391b), hex(0x2e1a0c)]
    private static let lips = [hex(0xc0605a), hex(0xa94a45), hex(0xd0766c), hex(0xbb5f57)]
    private static let top = [hex(0xe8dcc8), hex(0xc9b99f)]
    private static let mouthSmile = 0.45, mouthWidth = 1.0, mouthFull = 1.0, mouthMove = 1.0

    // MARK: Small helpers

    private static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255, opacity: a)
    }
    private static func rgba(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }
    private static func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
    private static func radial(_ x: Double, _ y: Double, _ r0: Double, _ r1: Double, _ stops: [(Double, Color)]) -> GraphicsContext.Shading {
        .radialGradient(Gradient(stops: stops.map { .init(color: $0.1, location: $0.0) }), center: P(x, y), startRadius: r0, endRadius: r1)
    }
    private static func linear(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ stops: [(Double, Color)]) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops.map { .init(color: $0.1, location: $0.0) }), startPoint: P(x0, y0), endPoint: P(x1, y1))
    }
    private static func circle(_ x: Double, _ y: Double, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }
    private static func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ angle: Double = 0) -> Path {
        Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            .applying(CGAffineTransform(translationX: x, y: y).rotated(by: angle))
    }
    private static func line(_ w: Double) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
    private static var skinFill: GraphicsContext.Shading {
        radial(CX - 25, 440, 40, 360, [(0, skinL), (0.6, skin), (1, skinD)])
    }

    // MARK: Drawing

    /// Draws the face to fill `size` (keeping its proportions, anchored at the top).
    static func draw(_ g: inout GraphicsContext, size: CGSize, pose p: FacePose) {
        let s = min(size.width / canvasSize.width, size.height / canvasSize.height)
        g.translateBy(x: (size.width - canvasSize.width * s) / 2, y: 0)
        g.scaleBy(x: s, y: s)

        background(&g)
        do { var c = g; faceScale(&c); hairBack(&c) }
        body(&g, breath: p.breath)
        var h = g
        h.translateBy(x: CX + p.dx, y: 880 + p.dy - p.breath * 0.6)
        h.rotate(by: .degrees(p.tilt))
        h.translateBy(x: -CX, y: -880)
        faceScale(&h)
        head(&h, p)
        nose(&h)
        for sd in [-1.0, 1.0] { brow(&h, CX + sd * 92, 492, sd, p.brow) }
        eye(&h, CX - 92, 492, -1, p)
        eye(&h, CX + 92, 492, 1, p)
        mouth(&h, p)
        hairFront(&h)
    }

    /// A slightly wider, shorter face than the drawing coordinates, for a rounder, friendlier look.
    private static func faceScale(_ g: inout GraphicsContext) {
        g.translateBy(x: CX, y: 480); g.scaleBy(x: 1.1, y: 0.95); g.translateBy(x: -CX, y: -480)
    }

    private static func background(_ g: inout GraphicsContext) {
        g.fill(Path(CGRect(origin: .zero, size: canvasSize)),
               with: radial(CX, 360, 40, 760, [(0, hex(0xf7f0e7)), (0.6, hex(0xe3d3c1)), (1, hex(0xb9a48f))]))
    }

    private static func hairGrad(_ y0: Double, _ y1: Double) -> GraphicsContext.Shading {
        linear(0, y0, 0, y1, [(0, hairL), (0.3, hair), (1, hairD)])
    }

    private static func hairBack(_ g: inout GraphicsContext) {
        var p = Path()
        p.move(to: P(CX, 160))
        p.addCurve(to: P(640, 450), control1: P(570, 160), control2: P(646, 280))
        p.addCurve(to: P(686, 770), control1: P(636, 600), control2: P(650, 700))
        p.addCurve(to: P(520, 780), control1: P(640, 800), control2: P(560, 790))
        p.addLine(to: P(280, 780))
        p.addCurve(to: P(114, 770), control1: P(240, 790), control2: P(160, 800))
        p.addCurve(to: P(160, 450), control1: P(150, 700), control2: P(164, 600))
        p.addCurve(to: P(CX, 160), control1: P(154, 280), control2: P(230, 160))
        g.fill(p, with: hairGrad(140, 820))
    }

    private static func body(_ g: inout GraphicsContext, breath: Double) {
        var c = g
        c.translateBy(x: 0, y: -breath)
        var neck = Path()
        neck.move(to: P(342, 690)); neck.addLine(to: P(340, 900)); neck.addLine(to: P(460, 900)); neck.addLine(to: P(458, 690))
        neck.closeSubpath()
        c.fill(neck, with: linear(340, 0, 460, 0, [(0, skinD), (0.35, skin), (0.7, skin), (1, skinD)]))
        c.fill(neck, with: linear(0, 760, 0, 840, [(0, rgba(140, 70, 55, 0.45)), (1, rgba(140, 70, 55, 0))]))
        var top = Path()
        top.move(to: P(60, 984))
        top.addCurve(to: P(300, 822), control1: P(90, 880), control2: P(170, 832))
        top.addCurve(to: P(500, 822), control1: P(330, 872), control2: P(470, 872))
        top.addCurve(to: P(740, 984), control1: P(630, 832), control2: P(710, 880))
        top.closeSubpath()
        c.fill(top, with: linear(0, 822, 0, 984, [(0, Self.top[0]), (1, Self.top[1])]))
        var neckline = Path()
        neckline.move(to: P(300, 822)); neckline.addCurve(to: P(500, 822), control1: P(330, 872), control2: P(470, 872))
        c.stroke(neckline, with: .color(rgba(20, 50, 55, 0.5)), lineWidth: 6)
    }

    private static func headShape(_ cj: Double) -> Path {
        var p = Path()
        p.move(to: P(CX, 214))
        p.addCurve(to: P(588, 432), control1: P(526, 214), control2: P(590, 300))
        p.addCurve(to: P(516, 700 + cj * 0.5), control1: P(586, 556), control2: P(564, 640))
        p.addCurve(to: P(CX, 776 + cj), control1: P(478, 750 + cj), control2: P(440, 774 + cj))
        p.addCurve(to: P(284, 700 + cj * 0.5), control1: P(360, 774 + cj), control2: P(322, 750 + cj))
        p.addCurve(to: P(212, 432), control1: P(236, 640), control2: P(214, 556))
        p.addCurve(to: P(CX, 214), control1: P(210, 300), control2: P(274, 214))
        p.closeSubpath()
        return p
    }

    private static func head(_ g: inout GraphicsContext, _ p: FacePose) {
        g.fill(headShape(p.jaw * 16), with: skinFill)
        let cl = mouthSmile * 10 + p.smile * 6
        for s in [-1.0, 1.0] {
            g.fill(circle(CX + s * 125, 578 - cl, 66),
                   with: radial(CX + s * 125, 578 - cl, 0, 66, [(0, rgba(232, 128, 128, 0.32)), (1, rgba(232, 128, 128, 0))]))
        }
    }

    private static func nose(_ g: inout GraphicsContext) {
        var bridge = Path()
        bridge.move(to: P(384, 470)); bridge.addCurve(to: P(372, 585), control1: P(382, 520), control2: P(378, 555))
        bridge.addLine(to: P(392, 585)); bridge.addCurve(to: P(398, 470), control1: P(394, 555), control2: P(396, 520))
        bridge.closeSubpath()
        g.fill(bridge, with: linear(372, 0, 400, 0, [(0, rgba(195, 115, 90, 0)), (0.6, rgba(195, 115, 90, 0.22)), (1, rgba(195, 115, 90, 0))]))
        var edge = Path()
        edge.move(to: P(386, 478)); edge.addCurve(to: P(374, 584), control1: P(384, 525), control2: P(380, 556))
        g.stroke(edge, with: .color(rgba(185, 110, 88, 0.42)), style: line(2.6))
        g.fill(circle(CX + 2, 588, 30), with: radial(CX + 2, 588, 2, 30, [(0, rgba(255, 236, 222, 0.75)), (1, rgba(255, 236, 222, 0))]))
        g.fill(ellipse(CX + 4, 584, 7, 4.5, -0.3), with: .color(rgba(255, 248, 240, 0.7)))
        g.fill(ellipse(CX, 612, 30, 11), with: radial(CX, 612, 2, 30, [(0, rgba(170, 90, 70, 0.35)), (1, rgba(170, 90, 70, 0))]))
        var wings = Path()
        wings.move(to: P(368, 590)); wings.addCurve(to: P(380, 610), control1: P(358, 600), control2: P(366, 612))
        wings.move(to: P(432, 590)); wings.addCurve(to: P(420, 610), control1: P(442, 600), control2: P(434, 612))
        g.stroke(wings, with: .color(rgba(165, 90, 70, 0.6)), style: line(3))
        g.fill(ellipse(388, 608, 6, 3, 0.25), with: .color(rgba(120, 55, 45, 0.55)))
        g.fill(ellipse(412, 608, 6, 3, -0.25), with: .color(rgba(120, 55, 45, 0.55)))
        var dip = Path()
        dip.move(to: P(392, 618)); dip.addLine(to: P(393, 632)); dip.move(to: P(408, 618)); dip.addLine(to: P(407, 632))
        g.stroke(dip, with: .color(rgba(190, 115, 92, 0.25)), style: line(2))
    }

    private static func brow(_ g: inout GraphicsContext, _ cx: Double, _ cy: Double, _ s: Double, _ raise: Double) {
        let y = cy - 82 - raise * 16
        var p = Path()
        p.move(to: P(cx - s * 58, y + 22 + raise * 3))
        p.addCurve(to: P(cx + s * 66, y + 12), control1: P(cx - s * 25, y - 4), control2: P(cx + s * 22, y - 10))
        p.addCurve(to: P(cx - s * 58, y + 28 + raise * 2), control1: P(cx + s * 22, y + 1), control2: P(cx - s * 25, y + 6))
        p.closeSubpath()
        g.fill(p, with: .color(hex(0x5b3923)))
    }

    private static func eye(_ g: inout GraphicsContext, _ cx: Double, _ cy: Double, _ s: Double, _ p: FacePose) {
        let w = 60.0, up = 40.0, lo = 25.0
        let open = 1 - p.blink
        g.fill(ellipse(cx, cy - 10, 80, 55), with: radial(cx, cy - 12, 10, 80, [(0, rgba(190, 120, 100, 0.22)), (1, rgba(190, 120, 100, 0))]))
        var almond = Path()
        almond.move(to: P(cx - w, cy + 2))
        almond.addCurve(to: P(cx + w, cy - 2 * s), control1: P(cx - w * 0.5, cy - up * 1.25), control2: P(cx + w * 0.55, cy - up * 1.25))
        almond.addCurve(to: P(cx - w, cy + 2), control1: P(cx + w * 0.5, cy + lo * 1.2), control2: P(cx - w * 0.5, cy + lo * 1.2))
        almond.closeSubpath()
        var e = g
        e.clip(to: almond)
        e.fill(Path(CGRect(x: cx - w, y: cy - up * 1.3, width: w * 2, height: up * 1.3 + lo * 1.3)), with: .color(hex(0xfbf7f3)))
        let ix = cx + p.lookX * 15, iy = cy + 2 + p.lookY * 7
        e.fill(circle(ix, iy, 32), with: radial(ix, iy, 2, 32, [(0, iris[0]), (0.45, iris[1]), (0.85, iris[2]), (1, iris[3])]))
        e.fill(circle(ix, iy, 13.5), with: .color(hex(0x14110f)))
        e.fill(circle(ix - 11, iy - 12, 8), with: .color(.white.opacity(0.95)))
        e.fill(circle(ix + 11, iy + 10, 3.5), with: .color(.white.opacity(0.7)))
        e.fill(Path(CGRect(x: cx - w, y: cy - up * 1.3, width: w * 2, height: up * 1.3)),
               with: linear(0, cy - up, 0, cy - 4, [(0, rgba(120, 70, 60, 0.45)), (1, rgba(120, 70, 60, 0))]))
        // upper eyelid: skin coming down as she blinks
        let lidY = cy - up * 1.25 * open + (lo * 1.2) * (1 - open)
        var lidSkin = Path()
        lidSkin.move(to: P(cx - w - 2, cy - 60))
        lidSkin.addLine(to: P(cx + w + 2, cy - 60))
        lidSkin.addLine(to: P(cx + w + 2, cy - 2 * s))
        lidSkin.addCurve(to: P(cx - w - 2, cy + 2), control1: P(cx + w * 0.55, lidY), control2: P(cx - w * 0.5, lidY))
        lidSkin.closeSubpath()
        e.fill(lidSkin, with: skinFill)
        e.fill(lidSkin, with: .color(rgba(190, 120, 100, 0.12)))
        // lash line, outer lashes, lower lid, crease
        var lash = Path()
        lash.move(to: P(cx - w, cy + 2))
        lash.addCurve(to: P(cx + w, cy - 2 * s), control1: P(cx - w * 0.5, lidY), control2: P(cx + w * 0.55, lidY))
        g.stroke(lash, with: .color(hex(0x2a1912)), style: line(5.5))
        let ox = cx + s * w
        var flicks = Path()
        for k in 0..<2 {
            let kk = Double(k)
            let yb = cy - 4 - kk * 9 * open + (1 - open) * 6
            flicks.move(to: P(ox - s * (4 + kk * 12), yb))
            flicks.addQuadCurve(to: P(ox + s * (12 - kk * 6), yb - 14 * open - 2), control: P(ox + s * (6 - kk * 4), yb - 6))
        }
        g.stroke(flicks, with: .color(hex(0x2a1912)), style: line(3.2))
        var lower = Path()
        lower.move(to: P(cx - w * 0.9, cy + 6))
        lower.addCurve(to: P(cx + w * 0.9, cy + 2), control1: P(cx - w * 0.4, cy + lo * 1.15), control2: P(cx + w * 0.45, cy + lo * 1.15))
        g.stroke(lower, with: .color(rgba(150, 90, 75, 0.45)), style: line(2))
        var crease = Path()
        crease.move(to: P(cx - w * 0.85, cy - 20))
        crease.addCurve(to: P(cx + w * 0.95, cy - 16), control1: P(cx - w * 0.4, cy - up * 1.55), control2: P(cx + w * 0.45, cy - up * 1.55))
        g.stroke(crease, with: .color(rgba(160, 95, 80, 0.35)), style: line(2.5))
    }

    private static func mouth(_ g: inout GraphicsContext, _ p0: FacePose) {
        var p = p0
        p.smile = min(1, p.smile + mouthSmile)
        p.jaw = min(1, p.jaw * mouthMove)
        let cy = 656.0
        let mw = 68 * mouthWidth * (1 + 0.3 * p.spread - 0.36 * p.round + 0.08 * p.smile)
        let open = p.jaw * 48 * (1 - 0.15 * p.spread)
        let lift = 22 * p.smile + 4 * p.spread - 2 * p.round
        let L = P(CX - mw, cy - lift), R = P(CX + mw, cy - lift)
        let top = cy - 0.1 * open, bot = cy + 0.9 * open + 1
        let kx = 0.55 + 0.4 * p.round
        func ctl(_ want: Double) -> Double { L.y + (want - L.y) / 0.75 }
        let thickU = 19 * mouthFull * (1 + 0.35 * p.round - 0.2 * p.spread)
        let thickL = 27 * mouthFull * (1 + 0.3 * p.round - 0.15 * p.spread)

        // the opening, with the tongue and teeth inside it
        var opening = Path()
        opening.move(to: L)
        opening.addCurve(to: R, control1: P(CX - mw * kx, ctl(top)), control2: P(CX + mw * kx, ctl(top)))
        opening.addCurve(to: L, control1: P(CX + mw * kx, ctl(bot)), control2: P(CX - mw * kx, ctl(bot)))
        opening.closeSubpath()
        g.fill(opening, with: linear(0, top, 0, bot, [(0, hex(0x4a1518)), (1, hex(0x2a0a0c))]))
        var m = g
        m.clip(to: opening)
        m.fill(ellipse(CX, bot + 4, mw * 0.6, max(4, open * 0.35)), with: .color(hex(0xc4545a)))
        if open > 22 {
            var lowTeeth = Path()
            let a = mw * 0.45, b = 6.0
            lowTeeth.move(to: P(CX - a, bot))
            lowTeeth.addCurve(to: P(CX + a, bot), control1: P(CX - a, bot - b * 1.33), control2: P(CX + a, bot - b * 1.33))
            lowTeeth.closeSubpath()
            m.fill(lowTeeth, with: .color(rgba(232, 225, 215, min(0.85, (open - 22) / 16))))
        }
        let th = 4 + min(1, open / 30) * 7
        var teeth = Path()
        teeth.move(to: P(L.x, L.y - 8))
        teeth.addCurve(to: P(R.x, R.y - 8), control1: P(CX - mw * kx, ctl(top) - 8), control2: P(CX + mw * kx, ctl(top) - 8))
        teeth.addLine(to: P(R.x, R.y + th * 0.3))
        teeth.addCurve(to: P(L.x, L.y + th * 0.3), control1: P(CX + mw * kx, ctl(top + th)), control2: P(CX - mw * kx, ctl(top + th)))
        teeth.closeSubpath()
        m.fill(teeth, with: linear(0, top - 4, 0, top + th, [(0, hex(0xe9e2d8)), (1, hex(0xfbf8f2))]))
        var gaps = Path()
        for x in [-0.36, -0.12, 0.12, 0.36] {
            gaps.move(to: P(CX + x * mw, top - 4)); gaps.addLine(to: P(CX + x * mw, top + th - 1))
        }
        m.stroke(gaps, with: .color(rgba(170, 160, 150, 0.35)), lineWidth: 1)

        // upper lip, with a cupid's bow
        let t0 = top
        var upper = Path()
        upper.move(to: P(L.x - 3, L.y))
        upper.addCurve(to: P(CX - mw * 0.2, t0 - thickU), control1: P(L.x + mw * 0.3, t0 - thickU * 0.45), control2: P(CX - mw * 0.4, t0 - thickU * 1.05))
        upper.addQuadCurve(to: P(CX, t0 - thickU * 0.72), control: P(CX - mw * 0.07, t0 - thickU))
        upper.addQuadCurve(to: P(CX + mw * 0.2, t0 - thickU), control: P(CX + mw * 0.07, t0 - thickU))
        upper.addCurve(to: P(R.x + 3, R.y), control1: P(CX + mw * 0.4, t0 - thickU * 1.05), control2: P(R.x - mw * 0.3, t0 - thickU * 0.45))
        upper.addCurve(to: P(L.x - 3, L.y), control1: P(CX + mw * kx, ctl(top)), control2: P(CX - mw * kx, ctl(top)))
        upper.closeSubpath()
        g.fill(upper, with: linear(0, t0 - thickU, 0, t0, [(0, lips[0]), (1, lips[1])]))

        // lower lip, with a little shine
        var lower = Path()
        lower.move(to: P(L.x - 3, L.y))
        lower.addCurve(to: P(R.x + 3, R.y), control1: P(CX - mw * kx, ctl(bot)), control2: P(CX + mw * kx, ctl(bot)))
        lower.addCurve(to: P(L.x - 3, L.y), control1: P(CX + mw * 0.7, bot + thickL * 1.25), control2: P(CX - mw * 0.7, bot + thickL * 1.25))
        lower.closeSubpath()
        g.fill(lower, with: linear(0, bot, 0, bot + thickL, [(0, lips[2]), (1, lips[3])]))
        g.fill(ellipse(CX - 8, bot + thickL * 0.42, mw * 0.32, thickL * 0.3),
               with: radial(CX - 8, bot + thickL * 0.42, 1, mw * 0.32, [(0, rgba(255, 235, 235, 0.3)), (1, rgba(255, 235, 235, 0))]))

        // the seam when the lips meet, the corners, and a soft shadow under the lower lip
        if open < 3 {
            var seam = Path()
            seam.move(to: L)
            seam.addCurve(to: R, control1: P(CX - mw * kx, ctl(cy)), control2: P(CX + mw * kx, ctl(cy)))
            g.stroke(seam, with: .color(rgba(110, 40, 45, 0.7)), style: line(2.4))
        }
        var corners = Path()
        for (pt, s) in [(L, -1.0), (R, 1.0)] {
            corners.move(to: P(pt.x - s * 2, pt.y - 4))
            corners.addQuadCurve(to: P(pt.x + s * 2, pt.y + 8), control: P(pt.x + s * 6, pt.y + 2))
        }
        g.stroke(corners, with: .color(rgba(160, 80, 70, 0.35)), style: line(2))
        g.fill(ellipse(CX, bot + thickL + 12, 44, 14),
               with: radial(CX, bot + thickL + 12, 2, 40, [(0, rgba(180, 100, 80, 0.3)), (1, rgba(180, 100, 80, 0))]))
    }

    private static func hairFront(_ g: inout GraphicsContext) {
        // side part on her right; a swept fringe across the forehead, sides curving in toward the jaw
        var p = Path()
        p.move(to: P(CX - 70, 196))
        p.addCurve(to: P(CX - 240, 420), control1: P(CX - 180, 200), control2: P(CX - 238, 290))
        p.addCurve(to: P(CX - 280, 772), control1: P(CX - 242, 560), control2: P(CX - 230, 690))
        p.addCurve(to: P(CX - 168, 720), control1: P(CX - 230, 790), control2: P(CX - 180, 760))
        p.addCurve(to: P(CX - 170, 380), control1: P(CX - 180, 620), control2: P(CX - 186, 470))
        p.addCurve(to: P(CX + 150, 300), control1: P(CX - 120, 330), control2: P(CX + 40, 330))
        p.addCurve(to: P(CX + 172, 620), control1: P(CX + 172, 360), control2: P(CX + 182, 470))
        p.addCurve(to: P(CX + 232, 784), control1: P(CX + 172, 690), control2: P(CX + 186, 760))
        p.addCurve(to: P(CX + 284, 772), control1: P(CX + 250, 784), control2: P(CX + 270, 780))
        p.addCurve(to: P(CX + 240, 420), control1: P(CX + 230, 690), control2: P(CX + 242, 560))
        p.addCurve(to: P(CX - 70, 196), control1: P(CX + 238, 260), control2: P(CX + 150, 176))
        p.closeSubpath()
        g.fill(p, with: hairGrad(160, 800))
        var shine = Path()
        for q in [[CX - 60, 210, CX - 20, 250, CX + 80, 270, CX + 160, 290],
                  [CX - 40, 200, CX + 40, 210, CX + 160, 230, CX + 205, 330],
                  [CX - 150, 250, CX - 205, 330, CX - 215, 480, CX - 205, 640]] {
            shine.move(to: P(q[0], q[1]))
            shine.addCurve(to: P(q[6], q[7]), control1: P(q[2], q[3]), control2: P(q[4], q[5]))
        }
        g.stroke(shine, with: .color(rgba(255, 235, 200, 0.22)), style: line(3))
    }
}
