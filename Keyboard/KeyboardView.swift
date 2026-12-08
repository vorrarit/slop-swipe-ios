import UIKit
import SwipeCore

protocol KeyboardViewDelegate: AnyObject {
    func keyboardText(_ text: String)
    func keyboardBackspace()
    func keyboardSpace()
    func keyboardEnter()
    func keyboardGlobe()
    func keyboardSwipe(points: [Double], layer: KeyLayer, shifted: Bool)
}

/// The key area: draws the keys of `geometry`, turns touches into taps, a swipe path (key-width units for the decoder), or a language switch.
final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?
    var swipeEnabled = true
    var hapticEnabled = true
    var showTrail = true
    var heightScale: CGFloat = 1.15 { didSet { setNeedsLayout(); invalidateIntrinsicContentSize() } }
    var enterLabel = "⏎" { didSet { rebuild() } }
    var geometry = KeyboardGeometry() { didSet { rebuild() } }
    var shift = ShiftState.off { didSet { setNeedsDisplay() } }

    private var padX: CGFloat { geometry.snug ? 2 : 3 }
    private let padTop: CGFloat = 4, padBottom: CGFloat = 6, gap: CGFloat = 1.5
    /// Keys never get taller than this however wide the keyboard is (iPad full width), so the key area stays reachable.
    static let maxRowPx: CGFloat = 62

    private var buttons: [KeyButton] = []
    private var rects: [CGRect] = []
    private var frameOffset: Float = 0
    private var unit: CGFloat = 1, rowPx: CGFloat = 1
    private var lastShiftTap = Date.distantPast
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    private final class Touch {
        let btn: Int?; let start: CGPoint
        var pts: [CGPoint] = []
        var swiping = false, langSwitch = false
        var pressed: Int?
        init(btn: Int?, start: CGPoint) { self.btn = btn; self.start = start; pressed = btn; pts = [start] }
    }
    private var touches_: [ObjectIdentifier: Touch] = [:]
    private var repeatTimer: Timer?
    private var trail: [CGPoint] = []
    private var clearTrailWork: DispatchWorkItem?

    override init(frame: CGRect) { super.init(frame: frame); commonInit() }
    required init?(coder: NSCoder) { super.init(coder: coder); commonInit() }
    private func commonInit() { isMultipleTouchEnabled = true; backgroundColor = .clear; rebuild() }

    // ---- layout -----------------------------------------------------------------------------------
    func rebuild() {
        let r = geometry.build(enterLabel: enterLabel)
        buttons = r.buttons; frameOffset = r.frameOffset
        touches_.removeAll(); trail = []
        layoutRects(); setNeedsDisplay()
    }

    private func metrics(width: CGFloat) -> (unit: CGFloat, rowPx: CGFloat) {
        let u = max(width - 2 * padX, 1) / CGFloat(geometry.viewWidth)
        return (u, min(u * CGFloat(LayoutMetrics.rowPitch) * heightScale, Self.maxRowPx * heightScale))
    }

    /// Height of the key area for a given width (every layer has the same height).
    func preferredHeight(width: CGFloat) -> CGFloat { padTop + CGFloat(KeyboardGeometry.rowCount) * metrics(width: width).rowPx + padBottom }

    private func layoutRects() {
        guard bounds.width > 0 else { return }
        let m = metrics(width: bounds.width); unit = m.unit
        // Rows are stretched so a 4-row layer (numpad) has the same total height as the 5-row layers.
        rowPx = m.rowPx * CGFloat(KeyboardGeometry.rowCount) / CGFloat(geometry.rowsInLayer)
        let keyH = rowPx * CGFloat(LayoutMetrics.keyHeight / LayoutMetrics.rowPitch), inset = (rowPx - keyH) / 2
        rects = buttons.map { b in
            CGRect(x: padX + CGFloat(b.x0) * unit + gap / 2, y: padTop + CGFloat(b.row) * rowPx + inset + gap / 2,
                   width: CGFloat(b.x1 - b.x0) * unit - gap, height: keyH - gap)
        }
    }

    override func layoutSubviews() { super.layoutSubviews(); layoutRects(); setNeedsDisplay() }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: preferredHeight(width: bounds.width > 0 ? bounds.width : 390)) }

    func toggleLanguage() { var g = geometry; g.toggleLanguage(); geometry = g }
    func showLetters() { var g = geometry; g.showLetters(); geometry = g }
    func setLayer(_ l: KeyLayer) { var g = geometry; g.setLayer(l); geometry = g }

    // ---- drawing ---------------------------------------------------------------------------------------
    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }
    private var cKey: UIColor { dark ? UIColor(white: 0.40, alpha: 1) : .white }
    private var cFunc: UIColor { dark ? UIColor(white: 0.27, alpha: 1) : UIColor(white: 0.68, alpha: 1) }
    private var cPressed: UIColor { dark ? UIColor(white: 0.55, alpha: 1) : UIColor(white: 0.80, alpha: 1) }
    private var cText: UIColor { dark ? .white : .black }
    private var cHint: UIColor { dark ? UIColor(white: 0.7, alpha: 1) : UIColor(white: 0.35, alpha: 1) }

    override func draw(_ rect: CGRect) {
        let pressed = Set(touches_.values.compactMap { $0.pressed })
        let shifted = shift != .off
        for (i, b) in buttons.enumerated() where i < rects.count {
            let r = rects[i]
            let color: UIColor
            switch b.kind {
            case _ where pressed.contains(i): color = cPressed
            case .letter, .char, .space: color = cKey
            case .shift where shift != .off: color = cPressed
            default: color = cFunc
            }
            color.setFill(); UIBezierPath(roundedRect: r, cornerRadius: 5).fill()
            switch b.kind {
            case .letter: drawLabel(shifted ? (b.shifted ?? b.label) : b.label, in: r, size: unit * 0.62, color: cText)
            case .space: drawLabel(geometry.currentLanguage == .english ? "EN  ⇄  ไทย" : "ไทย  ⇄  EN", in: r, size: unit * 0.4, color: cHint)
            case .shift: drawLabel(shift == .lock ? "⇪" : "⇧", in: r, size: unit * 0.55, color: cText)
            case .layer: drawLabel(b.label, in: r, size: unit * 0.4, color: cText)
            default: drawLabel(b.label, in: r, size: unit * 0.55, color: cText)
            }
        }
        if showTrail, trail.count > 1 {
            let p = UIBezierPath(); p.move(to: trail[0]); trail.dropFirst().forEach { p.addLine(to: $0) }
            p.lineWidth = 5; p.lineCapStyle = .round; p.lineJoinStyle = .round
            tintColor.withAlphaComponent(0.8).setStroke(); p.stroke()
        }
    }

    private func drawLabel(_ s: String, in r: CGRect, size: CGFloat, color: UIColor) {
        let text = s   // iOS draws a dotted circle under a lone Thai mark by itself
        let para = NSMutableParagraphStyle(); para.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: para]
        let h = (text as NSString).size(withAttributes: attrs).height
        (text as NSString).draw(in: CGRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h), withAttributes: attrs)
    }

    // ---- touch -------------------------------------------------------------------------------------------
    /// The key under a touch: the nearest key of that row, but only if the touch is within a fraction of a key of it.
    /// Keys at the edge of a full row still catch taps in the margin; the empty space of short rows (symbols) catches nothing.
    private func hit(_ p: CGPoint) -> Int? {
        guard !buttons.isEmpty else { return nil }
        let reach = unit * 0.4
        let top = padTop, bottom = padTop + CGFloat(geometry.rowsInLayer) * rowPx
        guard p.y >= top - reach, p.y <= bottom + reach else { return nil }
        let row = min(max(Int((p.y - padTop) / rowPx), 0), geometry.rowsInLayer - 1)
        var best: Int?; var bestD = CGFloat.greatestFiniteMagnitude
        for (i, b) in buttons.enumerated() where b.row == row && i < rects.count {
            let r = rects[i]
            let d = p.x < r.minX ? r.minX - p.x : (p.x > r.maxX ? p.x - r.maxX : 0)
            if d < bestD { bestD = d; best = i }
        }
        return bestD <= reach ? best : nil
    }

    private func buzz() { if hapticEnabled { haptic.impactOccurred() } }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)      // keep the responder chain intact so the system can see the touches too
        for t in touches {
            let p = t.location(in: self)
            let ptr = Touch(btn: hit(p), start: p)
            touches_[ObjectIdentifier(t)] = ptr
            buzz()
            if let b = ptr.btn, buttons[b].kind == .backspace {
                delegate?.keyboardBackspace()
                repeatTimer?.invalidate()
                repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                    self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.055, repeats: true) { _ in self?.delegate?.keyboardBackspace() }
                }
            }
        }
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        for t in touches {
            guard let ptr = touches_[ObjectIdentifier(t)] else { continue }
            for c in event?.coalescedTouches(for: t) ?? [t] { ptr.pts.append(c.location(in: self)) }
            let now = t.location(in: self)
            let kind = ptr.btn.map { buttons[$0].kind }
            if !ptr.swiping, swipeEnabled, geometry.swipeLayout != nil, kind == .letter, hypot(now.x - ptr.start.x, now.y - ptr.start.y) > unit * 0.9 {
                ptr.swiping = true; ptr.pressed = nil
                clearTrailWork?.cancel()
            }
            if kind == .space, !ptr.langSwitch {
                let dx = abs(now.x - ptr.start.x), dy = abs(now.y - ptr.start.y)
                if dx > unit * 2 && dx > dy * 1.5 { ptr.langSwitch = true; ptr.pressed = nil; buzz() }   // clearly horizontal drag along the space bar
            }
            if ptr.swiping { trail = ptr.pts }
        }
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        for t in touches {
            guard let ptr = touches_.removeValue(forKey: ObjectIdentifier(t)) else { continue }
            ptr.pts.append(t.location(in: self))
            finish(ptr)
        }
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        cancelAll()
    }

    private func cancelAll() {
        repeatTimer?.invalidate(); repeatTimer = nil; clearTrailWork?.cancel()
        touches_.removeAll(); trail = []; setNeedsDisplay()
    }

    private func finish(_ p: Touch) {
        if let b = p.btn, buttons[b].kind == .backspace { repeatTimer?.invalidate(); repeatTimer = nil; return }   // acted on press
        if p.langSwitch { toggleLanguage(); return }
        if p.swiping {
            var pts: [Double] = []; pts.reserveCapacity(p.pts.count * 2)
            for q in p.pts {
                let (x, y) = geometry.decoderPoint(x: Double(q.x), y: Double(q.y), padX: Double(padX), padTop: Double(padTop), unit: Double(unit), rowPx: Double(rowPx), frameOffset: frameOffset)
                pts.append(x); pts.append(y)
            }
            let work = DispatchWorkItem { [weak self] in self?.trail = []; self?.setNeedsDisplay() }
            clearTrailWork = work; DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
            let wasShifted = shift != .off
            if shift == .once { shift = .off }
            delegate?.keyboardSwipe(points: pts, layer: geometry.layer, shifted: wasShifted)
            return
        }
        guard let bi = p.btn else { return }
        let b = buttons[bi]
        switch b.kind {
        case .letter:
            delegate?.keyboardText(shift != .off ? (b.shifted ?? b.label) : b.label)
            if shift == .once { shift = .off }
        case .char: delegate?.keyboardText(b.label)
        case .space: delegate?.keyboardSpace()
        case .enter: delegate?.keyboardEnter()
        case .globe: delegate?.keyboardGlobe()
        case .layer: if geometry.layer == .symbols || geometry.layer == .numpad { showLetters() } else { setLayer(.symbols) }
        case .shift:
            let now = Date()
            shift = shift == .lock ? .off : (shift == .once && now.timeIntervalSince(lastShiftTap) < 0.35 ? .lock : (shift == .once ? .off : .once))
            lastShiftTap = now
        case .backspace: break
        }
    }
}
