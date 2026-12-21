import SwiftUI

/// Freddy's talking face: an animated woman (auburn bob, brown eyes, warm smile) drawn live by FaceArt, so
/// every part moves smoothly. Her mouth follows each word Freddy speaks (LipSync); she blinks, glances around,
/// lifts her eyebrows at the start of phrases, nods on stressed sounds, sways and breathes, tilts her head while
/// thinking and glows while listening.
@MainActor
struct FaceView: View {
    var lipSync: LipSync?
    var accent: Color = .blue
    var isDark = false
    var phase: Phase = .idle
    var level: Float = 0
    var animation: Double = 1
    var size: CGFloat = 260
    /// Settings preview: speak a sample sentence over and over while "Speaking" is chosen.
    var demo = false

    private static let demoLips = LipSync()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { ctx in
            face(t: ctx.date.timeIntervalSinceReferenceDate)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var height: CGFloat { size * 0.98 }
    private var width: CGFloat { height * FaceArt.canvasSize.width / FaceArt.canvasSize.height }

    private var lips: LipSync? {
        if demo { return Self.demoLips }
        return lipSync
    }

    /// 0 = open ... 1 = closed. A blink every few seconds (slightly irregular), a little more often while talking.
    private func blink(t: Double) -> Double {
        let period = phase == .speaking ? 3.4 : 4.6
        let n = floor(t / period)
        let jitter = abs((sin(n * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1))
        let d = t - (n * period + jitter * (period - 0.3))
        if d < 0 || d > 0.2 { return 0 }
        if d < 0.06 { return d / 0.06 }
        if d < 0.1 { return 1 }
        return 1 - (d - 0.1) / 0.1
    }

    /// Small eye movements: a new resting point every second or two, eased into.
    private func look(t: Double) -> (Double, Double) {
        func spot(_ n: Double) -> (Double, Double) {
            let a = (sin(n * 78.233) * 43758.5453).truncatingRemainder(dividingBy: 1)
            let b = (sin(n * 39.425) * 24634.6345).truncatingRemainder(dividingBy: 1)
            return (a * 0.25, b * 0.12 - 0.02)
        }
        let period = 1.6
        let n = floor(t / period), f = min(1, (t - n * period) / 0.12)
        let (x0, y0) = spot(n - 1), (x1, y1) = spot(n)
        return (x0 + (x1 - x0) * f, y0 + (y1 - y0) * f)
    }

    /// Eyebrow lift: rises over 0.15 s at each cue, holds, then settles.
    private func brow(t: Double, lips: LipSync?) -> Double {
        guard let times = lips?.browTimes else { return 0 }
        var v = 0.0
        for (i, bt) in times.enumerated() {
            let d = t - bt + 0.1
            if d < 0 || d > 1.0 { continue }
            let amp = (i == 0 || bt - times[i - 1] > 2.5) ? 0.8 : 0.5
            let e = d < 0.15 ? d / 0.15 : (d < 0.55 ? 1 : max(0, 1 - (d - 0.55) / 0.45))
            v = max(v, amp * e)
        }
        return v
    }

    private func pose(t: Double) -> FacePose {
        let k = animation
        var p = FacePose()
        let lips = self.lips
        var talking = 0.0
        if phase == .speaking, let lips {
            if demo, lips.finished(at: t) { lips.sentence("Hello, I'm Freddy. How can I help you today?", at: t + 0.4) }
            let (m, emphasis) = lips.mouth(at: t)
            p.jaw = m.x; p.round = m.y; p.spread = m.z
            p.dy = emphasis * 18 * k
            talking = 1
        } else if let lips {
            _ = lips.mouth(at: t)                      // keep the smoothing settling toward closed
        }
        p.smile = 0.35 - 0.15 * talking
        p.blink = k > 0 ? blink(t: t) : 0
        p.brow = phase == .speaking ? brow(t: t, lips: lips) * k : 0
        let thinking = phase == .thinking ? 3.2 * sin(t * 0.9) + 2 : 0
        p.tilt = (1.4 * sin(2 * .pi * 0.11 * t) + 0.8 * sin(2 * .pi * 0.27 * t + 1) * (0.4 + talking) + thinking) * k
        p.dx = (5 * sin(2 * .pi * 0.07 * t + 2) + 3 * sin(2 * .pi * 0.23 * t) * talking) * k
        p.breath = 2.5 * sin(2 * .pi * 0.22 * t) * k
        let (lx, ly) = look(t: t)
        p.lookX = phase == .thinking ? 0.3 : lx * k
        p.lookY = phase == .thinking ? -0.35 : ly * k
        return p
    }

    @ViewBuilder
    private func face(t: Double) -> some View {
        let k = animation
        let p = pose(t: t)
        let lift = phase == .listening ? 1.02 + Double(level) * 0.025 * k : 1
        let corner = width * 0.16
        ZStack {
            if phase == .listening && k > 0 {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(accent.opacity(0.35 + Double(level) * 0.5), lineWidth: 3 + CGFloat(level) * 6)
                    .frame(width: width + 10, height: height + 10)
                    .blur(radius: 6 + CGFloat(level) * 8)
            }
            Canvas { g, sz in
                FaceArt.draw(&g, size: sz, pose: p)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(accent.opacity(phase == .speaking ? 0.55 : 0.25), lineWidth: 1.5))
            .shadow(color: .black.opacity(isDark ? 0.5 : 0.2), radius: 10, x: 0, y: 5)
            .scaleEffect(lift)
        }
        .frame(width: size, height: size)
    }
}
