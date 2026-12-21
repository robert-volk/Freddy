import Foundation

/// Turns each word Freddy is about to say into mouth movement over time, for the talking face.
/// The speech synthesizer reports every word just before it speaks it; the letters of the word give the mouth
/// shapes (a rough English letters-to-mouth map) and the speaking rate gives how long each one lasts. Each shape
/// sets targets for jaw opening, lip rounding and lip spread, and `mouth(at:)` follows them smoothly like a real jaw.
@MainActor
final class LipSync {
    /// Mouth shapes the letters map to.
    enum Shape: String, CaseIterable {
        case rest, f, t, i, e, at, a, o, u
    }

    private struct Key {
        let time: TimeInterval
        let shape: Shape
    }

    private var keys: [Key] = []
    /// About how long one letter takes to say at the current speaking rate.
    var secondsPerLetter: Double = 0.066
    /// How quickly the mouth follows its targets (two smoothing passes, seconds each).
    private let follow: TimeInterval = 0.035
    /// Smoothed mouth (jaw, round, spread), the slow average of the jaw for nods, and when it was last updated.
    private var fast = SIMD3<Double>(repeating: 0), smooth = SIMD3<Double>(repeating: 0)
    private var jawSlow = 0.0, jawSlower = 0.0
    private var lastSample: TimeInterval = 0
    /// Times to lift the eyebrows: the start of a phrase, and long words now and then.
    private(set) var browTimes: [TimeInterval] = []
    private var lastWordStart: TimeInterval = -10

    nonisolated static var now: TimeInterval { Date().timeIntervalSinceReferenceDate }

    /// The synthesizer is about to say `word`.
    func word(_ word: String, at start: TimeInterval = LipSync.now) {
        let shapes = Self.shapes(for: word)
        let letters = max(1, word.filter { $0.isLetter || $0.isNumber }.count)
        let duration = min(1.4, max(0.14, Double(letters) * secondsPerLetter))
        let weights = shapes.map { Self.isVowel($0) ? 1.4 : 0.8 }
        let total = weights.reduce(0, +)
        if start - lastWordStart > 0.9 || (letters >= 7 && start - (browTimes.last ?? -10) > 1.6) {
            if start - (browTimes.last ?? -10) > 1.6 { browTimes.append(start) }
            if browTimes.count > 8 { browTimes.removeFirst() }
        }
        lastWordStart = start
        keys.removeAll { $0.time >= start - 0.001 }
        if keys.count > 40 { keys.removeFirst(keys.count - 40) }
        var t = start
        for (s, w) in zip(shapes, weights) {
            keys.append(Key(time: t, shape: s))
            t += duration * w / total
        }
        // between words the lips come most of the way together, unless the next word starts first
        keys.append(Key(time: t, shape: .f))
        keys.append(Key(time: t + 0.09, shape: .rest))
    }

    /// Says a whole sentence on its own (for the Settings preview).
    func sentence(_ text: String, at start: TimeInterval = LipSync.now) {
        keys = []
        var t = start
        for w in text.split(separator: " ") {
            word(String(w), at: t)
            let letters = max(1, w.filter { $0.isLetter }.count)
            t += min(1.4, max(0.14, Double(letters) * secondsPerLetter)) + 0.06
            if w.last.map({ ".,?!".contains($0) }) == true { t += 0.28 }
        }
    }

    func stop() { keys = []; browTimes = [] }

    func finished(at t: TimeInterval) -> Bool { (keys.last?.time ?? 0) < t }

    /// The mouth shape the words ask for at time `t` (before smoothing).
    private func target(at t: TimeInterval) -> SIMD3<Double> {
        guard let k = keys.last(where: { $0.time <= t }) else { return .zero }
        return Self.target(k.shape)
    }

    /// The smoothed mouth at time `t`: x = jaw opening, y = lip rounding, z = lip spread (all 0...1), plus how
    /// much the jaw is above its slow average (for a small nod on stressed sounds). Call once per frame.
    func mouth(at t: TimeInterval) -> (shape: SIMD3<Double>, emphasis: Double) {
        let dt = min(0.1, max(0, t - lastSample))
        lastSample = t
        let a = 1 - exp(-dt / follow)
        let goal = target(at: t)
        fast += (goal - fast) * a
        smooth += (fast - smooth) * a
        jawSlow += (smooth.x - jawSlow) * (1 - exp(-dt / 0.15))
        jawSlower += (smooth.x - jawSlower) * (1 - exp(-dt / 0.9))
        return (smooth, max(0, jawSlow - jawSlower))
    }

    /// Jaw opening, lip rounding and lip spread for each shape.
    static func target(_ s: Shape) -> SIMD3<Double> {
        switch s {
        case .rest: return [0, 0, 0]
        case .f: return [0.07, 0, 0.35]
        case .t: return [0.22, 0, 0.55]
        case .i: return [0.22, 0, 1]
        case .e: return [0.45, 0, 0.55]
        case .at: return [0.6, 0, 0.25]
        case .a: return [0.85, 0, 0]
        case .o: return [0.55, 0.9, 0]
        case .u: return [0.14, 1, 0]
        }
    }

    // MARK: Letters to mouth shapes

    private static func isVowel(_ s: Shape) -> Bool { [.i, .e, .at, .a, .o, .u].contains(s) }

    static func shapes(for word: String) -> [Shape] {
        let w = Array(word.lowercased().filter { $0.isLetter || $0.isNumber })
        if w.isEmpty { return [.rest] }
        if w.allSatisfy({ $0.isNumber }) {                     // "21" is spoken as words: give it a lively pattern
            return Array([Shape.t, .e, .t, .i, .at, .t, .o, .t].prefix(max(3, w.count * 3)))
        }
        var out: [Shape] = []
        var i = 0
        func next(_ k: Int) -> Character? { i + k < w.count ? w[i + k] : nil }
        while i < w.count {
            let c = w[i], n = next(1) ?? " "
            var s: Shape?
            var step = 1
            switch (c, n) {
            case ("e", "e"), ("e", "a"), ("i", "e"): s = .i; step = 2
            case ("o", "o"): s = .u; step = 2
            case ("o", "u"), ("o", "w"): out.append(.o); s = .u; step = 2
            case ("a", "i"), ("a", "y"), ("e", "i"), ("e", "y"): s = .e; step = 2
            case ("t", "h"), ("s", "h"), ("c", "h"): s = .t; step = 2
            case ("p", "h"): s = .f; step = 2
            case ("w", "h"): s = .u; step = 2
            default:
                switch c {
                case "a": s = .a
                case "e": s = (i == w.count - 1 && w.count > 2) ? nil : .e      // silent final e
                case "i": s = .i
                case "o": s = .o
                case "u": s = .at
                case "y": s = i == w.count - 1 ? .i : .t
                case "b", "m", "p": s = .rest
                case "f", "v": s = .f
                case "w", "q": s = .u
                case "r": s = .e
                default: s = .t
                }
            }
            if let s, out.last != s { out.append(s) }
            i += step
        }
        return out.isEmpty ? [.t] : out
    }
}
