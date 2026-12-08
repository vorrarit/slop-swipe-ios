import Foundation

/// SHARK2-style dictionary decoder, ported from swipe_decoder (Python) and the Android SwipeDecoder.kt.
/// Pure logic. Input points are in key-width units, same frame as the layouts.
///
///   score = exp(-(alpha*loc + beta*shape)) * (1 + user_boost) * freq_weight
public struct DecoderConfig {
    public var nPoints = 50
    public var alpha = 1.0
    public var beta = 1.0
    public var locRadius = 0.5
    public var pruneRadius = 1.75
    public var shapeSize = 1.0
    public var freqFloor = 0.3
    public var defaultUserBoost = 4.0
    public var minKeys = 2
    public var minPathLength = 0.5
    public init() {}
}

public struct Candidate {
    public let word: String, loc: Double, shape: Double, cost: Double, pathScore: Double
    public let boostFactor: Double, freq: Int64, freqWeight: Double, score: Double, isUser: Bool
}

public struct DecodeResult { public let candidates: [Candidate]; public let prunedCount: Int }

private struct WordIndex {
    var words: [String] = [], tpl: [Float] = [], first: [Int] = [], last: [Int] = [], freq: [Int64] = []
    var size: Int { words.count }
}

private struct Snapshot {
    let main: WordIndex, mainBoost: [Float], mainIsUser: [Bool], extra: WordIndex, extraBoost: [Float], fmax: Int64
}

public final class SwipeDecoder {
    public let layout: SwipeLayout
    public let config: DecoderConfig
    private var snap: Snapshot?
    private var mainIndexByWord: [String: Int] = [:]
    public private(set) var skippedCount = 0

    public init(layout: SwipeLayout, config: DecoderConfig = DecoderConfig()) { self.layout = layout; self.config = config }

    public var size: Int { snap.map { $0.main.size + $0.extra.size } ?? 0 }
    public var isReady: Bool { snap != nil }

    /// Heavy (resamples every word). Call once, off the main thread. Replaces user words with an empty set.
    public func loadMain(_ entries: [WordEntry]) {
        let n = config.nPoints
        var idx = WordIndex(); var paths: [[Int]] = []; var skipped = 0
        var seen = Set<String>()
        for e in entries {
            if !seen.insert(e.word).inserted { continue }
            guard let kp = layout.keyPath(e.word), kp.count >= config.minKeys else { skipped += 1; continue }
            idx.words.append(e.word); paths.append(kp); idx.first.append(kp.first!); idx.last.append(kp.last!); idx.freq.append(e.freq)
        }
        idx.tpl = [Float](repeating: 0, count: idx.words.count * n * 2)
        var buf = [Double](repeating: 0, count: 2 * n)
        for i in idx.words.indices {
            SwipeDecoder.resampleKeys(layout, paths[i], n, &buf)
            let o = i * n * 2
            for j in 0..<(2 * n) { idx.tpl[o + j] = Float(buf[j]) }
        }
        var byWord = [String: Int](minimumCapacity: idx.words.count * 2)
        for (i, w) in idx.words.enumerated() { byWord[w] = i }
        mainIndexByWord = byWord; skippedCount = skipped
        snap = Snapshot(main: idx, mainBoost: [Float](repeating: 0, count: idx.size), mainIsUser: [Bool](repeating: false, count: idx.size),
                        extra: WordIndex(), extraBoost: [], fmax: max(idx.freq.max() ?? 1, 1))
    }

    /// Cheap (user dictionaries are small). Words already in the main dictionary get a boost, others are added. Returns rejected words.
    @discardableResult
    public func setUserWords(_ userWords: [UserWord], defaultBoost: Double? = nil) -> [String] {
        guard let s = snap else { return [] }
        let defBoost = defaultBoost ?? config.defaultUserBoost
        let n = config.nPoints
        var mainBoost = [Float](repeating: 0, count: s.main.size), mainIsUser = [Bool](repeating: false, count: s.main.size)
        var extraOrder: [String] = [], extraBoost: [String: Float] = [:], rejected: [String] = []
        for u in userWords {
            let b = Float(u.boost ?? defBoost)
            if let i = mainIndexByWord[u.word] { mainBoost[i] = max(mainBoost[i], b); mainIsUser[i] = true; continue }
            guard let kp = layout.keyPath(u.word), kp.count >= config.minKeys else { rejected.append(u.word); continue }
            if extraBoost[u.word] == nil { extraOrder.append(u.word) }
            extraBoost[u.word] = max(extraBoost[u.word] ?? 0, b)
        }
        var extra = WordIndex(); extra.words = extraOrder
        extra.tpl = [Float](repeating: 0, count: extraOrder.count * n * 2); extra.freq = [Int64](repeating: 0, count: extraOrder.count)
        var buf = [Double](repeating: 0, count: 2 * n)
        for (i, w) in extraOrder.enumerated() {
            let kp = layout.keyPath(w)!
            extra.first.append(kp.first!); extra.last.append(kp.last!)
            SwipeDecoder.resampleKeys(layout, kp, n, &buf)
            for j in 0..<(2 * n) { extra.tpl[i * n * 2 + j] = Float(buf[j]) }
        }
        snap = Snapshot(main: s.main, mainBoost: mainBoost, mainIsUser: mainIsUser, extra: extra, extraBoost: extraOrder.map { extraBoost[$0]! }, fmax: s.fmax)
        return rejected
    }

    private struct Entry { let score: Double; let group: Int; let index: Int; let loc: Double; let shape: Double }

    /// points = [x0, y0, x1, y1, ...] in key-width units.
    public func decode(_ points: [Double], k: Int = 5) -> DecodeResult {
        guard let s = snap else { return DecodeResult(candidates: [], prunedCount: 0) }
        let cfg = config, n = cfg.nPoints
        let p = SwipeDecoder.dedupe(points)
        if p.count < 4 || SwipeDecoder.pathLength(p) < cfg.minPathLength { return DecodeResult(candidates: [], prunedCount: 0) }
        var u = [Double](repeating: 0, count: 2 * n); SwipeDecoder.resample(p, n, &u)
        var un = [Double](repeating: 0, count: 2 * n); SwipeDecoder.normalizeShape(u, n, cfg.shapeSize, &un)

        let cxs = layout.centersX, cys = layout.centersY
        let nearS = (0..<cxs.count).map { SwipeDecoder.dist(Double(cxs[$0]) - u[0], Double(cys[$0]) - u[1]) <= cfg.pruneRadius }
        let nearE = (0..<cxs.count).map { SwipeDecoder.dist(Double(cxs[$0]) - u[2 * n - 2], Double(cys[$0]) - u[2 * n - 1]) <= cfg.pruneRadius }

        var top: [Entry] = []
        func offer(_ e: Entry) {
            if top.count == k, e.score <= top.last!.score { return }
            var pos = top.count
            while pos > 0 && top[pos - 1].score < e.score { pos -= 1 }
            top.insert(e, at: pos)
            if top.count > k { top.removeLast() }
        }
        var pruned = 0
        var tpl = [Double](repeating: 0, count: 2 * n)
        func scan(_ idx: WordIndex, _ boost: [Float], _ fwOf: (Int) -> Double, _ group: Int) {
            for w in 0..<idx.size {
                if !nearS[idx.first[w]] || !nearE[idx.last[w]] { continue }
                pruned += 1
                let base = w * n * 2
                var cx = 0.0, cy = 0.0
                var minx = Double.greatestFiniteMagnitude, maxx = -Double.greatestFiniteMagnitude
                var miny = Double.greatestFiniteMagnitude, maxy = -Double.greatestFiniteMagnitude
                for i in 0..<n {
                    let x = Double(idx.tpl[base + 2 * i]), y = Double(idx.tpl[base + 2 * i + 1])
                    tpl[2 * i] = x; tpl[2 * i + 1] = y
                    cx += x; cy += y
                    if x < minx { minx = x }; if x > maxx { maxx = x }; if y < miny { miny = y }; if y > maxy { maxy = y }
                }
                cx /= Double(n); cy /= Double(n)
                let ext = max(maxx - minx, maxy - miny)
                let sc = ext > 1e-6 ? cfg.shapeSize / ext : 1.0
                var l = 0.0, sh = 0.0
                for i in 0..<n {
                    let x = tpl[2 * i], y = tpl[2 * i + 1]
                    l += max(SwipeDecoder.dist(x - u[2 * i], y - u[2 * i + 1]) - cfg.locRadius, 0.0)
                    sh += SwipeDecoder.dist((x - cx) * sc - un[2 * i], (y - cy) * sc - un[2 * i + 1])
                }
                l /= Double(n); sh /= Double(n)
                let cost = cfg.alpha * l + cfg.beta * sh
                let score = exp(-cost) * (1.0 + Double(boost[w])) * fwOf(w)
                offer(Entry(score: score, group: group, index: w, loc: l, shape: sh))
            }
        }
        let fmaxLog = log(1.0 + Double(s.fmax))
        scan(s.main, s.mainBoost, { w in s.mainIsUser[w] ? 1.0 : cfg.freqFloor + (1 - cfg.freqFloor) * log(1.0 + Double(s.main.freq[w])) / fmaxLog }, 0)
        scan(s.extra, s.extraBoost, { _ in 1.0 }, 1)

        let out = top.map { e -> Candidate in
            let idx = e.group == 0 ? s.main : s.extra
            let boost = Double(e.group == 0 ? s.mainBoost[e.index] : s.extraBoost[e.index])
            let user = e.group == 1 || s.mainIsUser[e.index]
            let cost = cfg.alpha * e.loc + cfg.beta * e.shape
            let fw = user ? 1.0 : cfg.freqFloor + (1 - cfg.freqFloor) * log(1.0 + Double(idx.freq[e.index])) / fmaxLog
            return Candidate(word: idx.words[e.index], loc: e.loc, shape: e.shape, cost: cost, pathScore: exp(-cost),
                             boostFactor: 1.0 + boost, freq: idx.freq[e.index], freqWeight: fw, score: e.score, isUser: user)
        }
        return DecodeResult(candidates: out, prunedCount: pruned)
    }

    // ---- geometry (geometry.py) -----------------------------------------------------------------
    static func dist(_ dx: Double, _ dy: Double) -> Double { (dx * dx + dy * dy).squareRoot() }

    /// Drop consecutive duplicate points. Flat [x0,y0,x1,y1,...].
    public static func dedupe(_ p: [Double], eps: Double = 1e-9) -> [Double] {
        if p.count < 4 { return p }
        var out = [p[0], p[1]]
        for i in 1..<(p.count / 2) {
            if dist(p[2 * i] - out[out.count - 2], p[2 * i + 1] - out[out.count - 1]) > eps { out.append(p[2 * i]); out.append(p[2 * i + 1]) }
        }
        return out
    }

    public static func pathLength(_ p: [Double]) -> Double {
        var s = 0.0
        if p.count >= 4 { for i in 1..<(p.count / 2) { s += dist(p[2 * i] - p[2 * i - 2], p[2 * i + 1] - p[2 * i - 1]) } }
        return s
    }

    /// Resample to n points equally spaced by arc length (endpoints kept) into out (len 2n).
    public static func resample(_ pts: [Double], _ n: Int, _ out: inout [Double]) {
        let p = dedupe(pts); let m = p.count / 2
        if m == 1 { for i in 0..<n { out[2 * i] = p[0]; out[2 * i + 1] = p[1] }; return }
        var d = [Double](repeating: 0, count: m)
        for i in 1..<m { d[i] = d[i - 1] + dist(p[2 * i] - p[2 * i - 2], p[2 * i + 1] - p[2 * i - 1]) }
        let total = d[m - 1]; var j = 0
        for i in 0..<n {
            let t = n == 1 ? 0.0 : total * Double(i) / Double(n - 1)
            while j < m - 2 && d[j + 1] < t { j += 1 }
            let seg = d[j + 1] - d[j]
            let f = seg > 0 ? min(1.0, max(0.0, (t - d[j]) / seg)) : 0.0
            out[2 * i] = p[2 * j] + (p[2 * j + 2] - p[2 * j]) * f
            out[2 * i + 1] = p[2 * j + 1] + (p[2 * j + 3] - p[2 * j + 1]) * f
        }
    }

    static func resampleKeys(_ layout: SwipeLayout, _ keyPath: [Int], _ n: Int, _ out: inout [Double]) {
        var pts = [Double](repeating: 0, count: keyPath.count * 2)
        for (i, k) in keyPath.enumerated() { pts[2 * i] = Double(layout.centersX[k]); pts[2 * i + 1] = Double(layout.centersY[k]) }
        resample(pts, n, &out)
    }

    /// centroid -> origin, longest bbox side -> size.
    static func normalizeShape(_ src: [Double], _ n: Int, _ size: Double, _ dst: inout [Double]) {
        var cx = 0.0, cy = 0.0
        var minx = Double.greatestFiniteMagnitude, maxx = -Double.greatestFiniteMagnitude
        var miny = Double.greatestFiniteMagnitude, maxy = -Double.greatestFiniteMagnitude
        for i in 0..<n {
            let x = src[2 * i], y = src[2 * i + 1]
            cx += x; cy += y
            if x < minx { minx = x }; if x > maxx { maxx = x }; if y < miny { miny = y }; if y > maxy { maxy = y }
        }
        cx /= Double(n); cy /= Double(n)
        let ext = max(maxx - minx, maxy - miny); let s = ext > 1e-6 ? size / ext : 1.0
        for i in 0..<n { dst[2 * i] = (src[2 * i] - cx) * s; dst[2 * i + 1] = (src[2 * i + 1] - cy) * s }
    }
}
