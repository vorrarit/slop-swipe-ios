import Foundation

/// Kedmanee / QWERTY layouts as pure data, ported from swipe_decoder/layout.py (and the Android Layout.kt: keep all three in sync).
/// Units: 1.0 = key width. Row-0 key centres are at y = 0; y grows downward.
public struct Key {
    public let index: Int
    public let base: String
    public let shifted: String
    public let x: Float
    public let y: Float
    public let row: Int
}

public struct RowSpec {
    public let x0: Float, base: String, shifted: String
    public init(_ x0: Float, _ base: String, _ shifted: String) { self.x0 = x0; self.base = base; self.shifted = shifted }
}

public enum LayoutMetrics {
    /// Keys are keyHeight tall; rows are rowGap apart = the gap between English keys (pitch 1.2 - 1), for Thai and English.
    public static let keyHeight: Float = 1.25
    public static let rowGap: Float = 0.2
    public static let rowPitch: Float = keyHeight + rowGap
}

/// What the decoder needs from a keyboard layout: key centres and the key sequence of a word.
public class SwipeLayout {
    public let id: String
    public let width: Float
    public let pitch: Float
    public let keys: [Key]
    public let rowCount: Int
    public let centersX: [Float]
    public let centersY: [Float]
    private let swipeable: (Unicode.Scalar) -> Bool
    private let charToKey: [Unicode.Scalar: Int]

    init(id: String, width: Float, rows: [RowSpec], pitch: Float = 1, swipeable: @escaping (Unicode.Scalar) -> Bool) {
        self.id = id; self.width = width; self.pitch = pitch; self.swipeable = swipeable
        var ks: [Key] = []
        for (r, spec) in rows.enumerated() {
            let b = SwipeLayout.keyLabels(spec.base), s = SwipeLayout.keyLabels(spec.shifted)
            precondition(b.count == s.count, "row \(r): \(b.count) base keys but \(s.count) shifted")
            for i in b.indices {
                ks.append(Key(index: ks.count, base: b[i], shifted: s[i], x: (spec.x0 + Float(i)) * pitch, y: Float(r) * LayoutMetrics.rowPitch, row: r))
            }
        }
        keys = ks; rowCount = rows.count
        centersX = ks.map { $0.x }; centersY = ks.map { $0.y }
        var map: [Unicode.Scalar: Int] = [:]
        for k in ks { for s in [k.base, k.shifted] { if let ch = s.unicodeScalars.first, swipeable(ch) { map[ch] = k.index } } }
        charToKey = map
    }

    /// Split on spaces by scalar: a Thai combining mark after a space would otherwise fuse with it into one Character.
    static func keyLabels(_ row: String) -> [String] {
        row.unicodeScalars.split(separator: " ").map { String(String.UnicodeScalarView($0)) }
    }

    /// Key per char with consecutive duplicates removed (what the finger visits); nil if a char is not on the layout.
    public func keyPath(_ word: String) -> [Int]? {
        var out: [Int] = []
        out.reserveCapacity(word.unicodeScalars.count)
        for ch in word.unicodeScalars {
            guard let k = charToKey[ch] else { return nil }
            if out.last != k { out.append(k) }
        }
        return out
    }

    public func isSwipeable(_ word: String, minKeys: Int = 2) -> Bool { (keyPath(word)?.count ?? 0) >= minKeys }
}

public final class QwertyLayout: SwipeLayout {
    public static let shared = QwertyLayout()
    private init() {
        super.init(id: "qwerty-3row-v4", width: 12, rows: [
            RowSpec(0.5, "q w e r t y u i o p", "Q W E R T Y U I O P"),
            RowSpec(1.0, "a s d f g h j k l", "A S D F G H J K L"),
            RowSpec(2.0, "z x c v b n m", "Z X C V B N M"),
        ], pitch: 1.2, swipeable: { ("a"..."z").contains($0) || ("A"..."Z").contains($0) })
    }
}

public final class KedmaneeLayout: SwipeLayout {
    public static let shared = KedmaneeLayout()
    private init() {
        super.init(id: "kedmanee-4row-v6", width: 13.5, rows: [
            RowSpec(1.75, "ๅ ฃ ภ ถ ุ ึ ค ต จ ข ช", "๑ ๒ ๓ ๔ ู ฿ ๕ ๖ ๗ ๘ ๙"),
            RowSpec(1.25, "ๆ ไ ำ พ ะ ั ี ร น ย บ ล", "๐ \" ฎ ฑ ธ ํ ๊ ณ ฯ ญ ฐ ,"),
            RowSpec(1.75, "ฟ ห ก ด เ ้ ่ า ส ว ง", "ฤ ฆ ฏ โ ฌ ็ ๋ ษ ศ ซ ฅ"),
            RowSpec(2.25, "ผ ป แ อ ิ ื ท ม ใ ฝ", "( ) ฉ ฮ ฺ ์ ? ฒ ฬ ฦ"),
        ], swipeable: { (0x0E00...0x0E7F).contains($0.value) })
    }
}
