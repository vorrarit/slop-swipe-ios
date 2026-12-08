import Foundation

public enum KeyLayer { case thai, english, symbols, numpad }
public enum Hand: Int { case center = 0, left = 1, right = 2 }
public enum ShiftState { case off, once, lock }
public enum KeyKind { case letter, char, shift, backspace, space, enter, layer, globe }

/// One key in key-width units of the current layer (13.5 wide). `row` is the visual row.
public struct KeyButton: Equatable {
    public let kind: KeyKind
    public let label: String
    public let x0: Float, x1: Float
    public let row: Int
    public let shifted: String?
    public var cx: Float { (x0 + x1) / 2 }
}

/// Everything about where keys are (port of the Android KeyboardView layout code). No UIKit: testable with `swift test`.
/// Every layer uses the Thai key size (unit = width / 13.5), rows are centred on one axis, the bottom row is identical in all letter layers.
public struct KeyboardGeometry {
    /// Width the rows are designed in (Thai: 13.5 keys, the widest row is 12 keys wide).
    public static let layoutWidth = KedmaneeLayout.shared.width          // 13.5
    /// Centred keyboards use the whole screen: the widest row (12 keys) plus a quarter key on each side.
    /// Left/right-handed keep the full 13.5, so the block can be pushed to one edge with room left on the other.
    public static let tightWidth = KeyboardGeometry.layoutWidth - 1       // 12.5
    /// Floating (narrow) keyboards give up almost all margin: the widest row is 12 keys plus 0.05 key on each side.
    public static let snugWidth: Float = 12.1
    public static let edgeMargin: Float = 0.25      // left/right-handed gap to the screen edge, in keys
    public static let blockLeft: Float = 0.75       // left edge of the widest rows; the right edge mirrors it
    public static let rowCount = 5

    public var layer: KeyLayer
    public var lastLetterLayer: KeyLayer
    public var hand: Hand
    /// iOS requires a next-keyboard key where the system has no other way to switch (needsInputModeSwitchKey).
    public var showGlobe: Bool
    /// Floating keyboard: keep the margin to a minimum so the keys get as much of the small panel as possible.
    public var snug = false

    public init(layer: KeyLayer = .thai, hand: Hand = .center, showGlobe: Bool = false) {
        self.layer = layer; self.hand = hand; self.showGlobe = showGlobe
        lastLetterLayer = layer == .english ? .english : .thai
    }

    /// Width of the keyboard view in key units.
    public var viewWidth: Float { hand == .center ? (snug ? Self.snugWidth : Self.tightWidth) : Self.layoutWidth }

    public var currentLanguage: KeyLayer { layer == .thai || layer == .english ? layer : lastLetterLayer }
    public var swipeLayout: SwipeLayout? { switch layer { case .thai: return KedmaneeLayout.shared; case .english: return QwertyLayout.shared; default: return nil } }
    /// English: 10-key rows are centred and a digit row sits above the decoder's row 0.
    public var centeringOffset: Float { layer == .english ? (Self.layoutWidth - QwertyLayout.shared.width) / 2 : 0 }
    public var rowOffset: Int { layer == .english ? 1 : 0 }
    /// Visual rows of this layer; numpad has 4 and is stretched to the same total height as the 5-row layers.
    public var rowsInLayer: Int { layer == .numpad ? 4 : Self.rowCount }

    public mutating func setLayer(_ v: KeyLayer) {
        if layer == v { return }
        if v == .thai || v == .english { lastLetterLayer = v }
        layer = v
    }

    /// Swiping across the space bar switches Thai <-> English (also while the symbols layer is showing).
    public mutating func toggleLanguage() {
        let other: KeyLayer = currentLanguage == .english ? .thai : .english
        if layer == .symbols || layer == .numpad { lastLetterLayer = other } else { setLayer(other) }
    }
    public mutating func showLetters() { setLayer(currentLanguage) }

    /// Buttons and the total horizontal shift between decoder key units and view units (centring of English + handedness).
    public func build(enterLabel: String = "⏎") -> (buttons: [KeyButton], frameOffset: Float) {
        var list: [KeyButton] = []
        let centre = Self.layoutWidth / 2
        let bl = Self.blockLeft
        func add(_ kind: KeyKind, _ label: String, _ x0: Float, _ x1: Float, _ row: Int, _ shifted: String? = nil) {
            list.append(KeyButton(kind: kind, label: label, x0: x0, x1: x1, row: row, shifted: shifted))
        }
        let en = QwertyLayout.shared
        switch layer {
        case .thai:
            for k in KedmaneeLayout.shared.keys { add(.letter, k.base, k.x - 0.5, k.x + 0.5, k.row, k.shifted) }
            add(.shift, "⇧", 0.75, 1.75, 3); add(.backspace, "⌫", 11.75, 12.75, 3)
        case .english:
            let o = centeringOffset, p = en.pitch, g = p - 1
            for (i, ch) in "1234567890".enumerated() { let cx = o + (Float(i) + 0.5) * p; add(.char, String(ch), cx - 0.5, cx + 0.5, 0) }
            for k in en.keys { add(.letter, k.base, o + k.x - 0.5, o + k.x + 0.5, k.row + 1, k.shifted) }
            let z = en.keys.first { $0.row == 2 }!, m = en.keys.last { $0.row == 2 }!
            // shift/backspace stretch outwards so this row is exactly as wide as the bottom row
            add(.shift, "⇧", bl, o + z.x - 0.5 - g, 3); add(.backspace, "⌫", o + m.x + 0.5 + g, Self.layoutWidth - bl, 3)
        case .symbols:
            let rows = ["1234567890", "๑๒๓๔๕๖๗๘๙๐", "@#฿%&*-+()", "!?,.:;\"'"]
            for (r, str) in rows.enumerated() {
                let chars = Array(str)
                let x0 = centre - Float(chars.count) / 2
                for (i, ch) in chars.enumerated() { add(.char, String(ch), x0 + Float(i), x0 + Float(i) + 1, r) }
            }
            add(.backspace, "⌫", 11.75, 12.75, 3)
        case .numpad:
            // digits only, 4 columns x 4 rows, block 12 wide; no bottom row
            let g = en.pitch - 1, w = (Self.layoutWidth - 2 * bl - 3 * g) / 4
            func nk(_ kind: KeyKind, _ label: String, _ col: Int, _ row: Int) { add(kind, label, bl + Float(col) * (w + g), bl + Float(col) * (w + g) + w, row) }
            for (r, str) in ["123", "456", "789"].enumerated() { for (c, ch) in str.enumerated() { nk(.char, String(ch), c, r) } }
            nk(.backspace, "⌫", 3, 0); nk(.enter, enterLabel, 3, 1); nk(.char, ".", 3, 2)
            nk(.char, "0", 1, 3); nk(.char, ",", 3, 3)
            if showGlobe { nk(.globe, "🌐", 0, 3) }
        }
        if layer != .numpad {
            // Bottom row = the full block width, identical in every letter layer: [globe] ?123 , space . enter, 0.2 gaps.
            let x0 = bl, total = Self.layoutWidth - 2 * bl, g = en.pitch - 1
            let fixed: Float = showGlobe ? 6 : 5
            let spaceW = total - fixed - Float(showGlobe ? 5 : 4) * g
            var x = x0
            func bb(_ kind: KeyKind, _ label: String, _ w: Float) { add(kind, label, x, x + w, Self.rowCount - 1); x += w + g }
            if showGlobe { bb(.globe, "🌐", 1) }
            bb(.layer, layer == .symbols ? (lastLetterLayer == .english ? "abc" : "ก") : "?123", 1)
            bb(.char, ",", 1); bb(.space, "", spaceW); bb(.char, ".", 1)
            add(.enter, enterLabel, x, x0 + total, Self.rowCount - 1)
        }
        // Handedness: slide the whole key block so it sits a quarter key from the chosen screen edge.
        let left = list.map { $0.x0 }.min()!, right = list.map { $0.x1 }.max()!
        let dx: Float
        switch hand {
        case .center: dx = (viewWidth - (left + right)) / 2
        case .left: dx = Self.edgeMargin - left
        case .right: dx = (viewWidth - Self.edgeMargin) - right
        }
        let shifted = dx == 0 ? list : list.map { KeyButton(kind: $0.kind, label: $0.label, x0: $0.x0 + dx, x1: $0.x1 + dx, row: $0.row, shifted: $0.shifted) }
        return (shifted, centeringOffset + dx)
    }

    /// View position (points) -> decoder frame (key-width units, row-0 key centres at y = 0).
    public func decoderPoint(x: Double, y: Double, padX: Double, padTop: Double, unit: Double, rowPx: Double, frameOffset: Float) -> (Double, Double) {
        ((x - padX) / unit - Double(frameOffset),
         ((y - padTop) / rowPx - 0.5 - Double(rowOffset)) * Double(LayoutMetrics.rowPitch))
    }
}
