import UIKit
import SwipeCore

/// Adapts the real text proxy to the tracker's protocol.
private final class ProxyAdapter: TextProxy {
    weak var vc: UIInputViewController?
    var contextBefore: String? { vc?.textDocumentProxy.documentContextBeforeInput }
    func insert(_ text: String) { vc?.textDocumentProxy.insertText(text) }
    func deleteBackward() { vc?.textDocumentProxy.deleteBackward() }
}

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate {
    private enum DictState { case loading, ready, failed }
    private final class Engine {
        let name: String, decoder: SwipeDecoder, resource: String
        var state = DictState.loading
        var userVersion = -1.0, userBoost = Double.nan
        init(name: String, layout: SwipeLayout, resource: String) { self.name = name; decoder = SwipeDecoder(layout: layout); self.resource = resource }
    }

    private let settings = SharedSettings()
    private let store = UserDictionaryStore(directory: SharedSettings.sharedDirectory())
    private let thai = Engine(name: "th", layout: KedmaneeLayout.shared, resource: "dict_th")
    private let english = Engine(name: "en", layout: QwertyLayout.shared, resource: "dict_en")
    private let worker = DispatchQueue(label: "swipe-decoder", qos: .userInitiated)
    private let adapter = ProxyAdapter()
    private lazy var tracker = SwipeTextTracker(proxy: adapter)

    private let keys = KeyboardView()
    private let bar = CandidateBar()
    private var heightConstraint: NSLayoutConstraint?
    private var keysHeight: NSLayoutConstraint?
    private var shownLabels: [String] = [], shownDetails: [(String, String)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        adapter.vc = self
        keys.delegate = self
        bar.onPick = { [weak self] i in self?.pick(i) }
        bar.onAddTyped = { [weak self] in self?.addTypedWord() }
        let stack = UIStackView(arrangedSubviews: [bar, keys]); stack.axis = .vertical
        view.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: view.leadingAnchor), stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                     stack.topAnchor.constraint(equalTo: view.topAnchor), stack.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        let h = view.heightAnchor.constraint(equalToConstant: 300); h.priority = .required - 1; h.isActive = true; heightConstraint = h
        // The key area has an explicit height (updated from the width), the bar a fixed one: nothing can collapse or stretch.
        let k = keys.heightAnchor.constraint(equalToConstant: 250); k.priority = .required - 1; k.isActive = true; keysHeight = k
        worker.async { [weak self] in guard let self else { return }; self.load(self.thai); self.load(self.english) }
    }

    private func load(_ e: Engine) {
        guard let url = Bundle(for: KeyboardViewController.self).url(forResource: e.resource, withExtension: "tsv"), let data = try? Data(contentsOf: url) else { e.state = .failed; return }
        e.decoder.loadMain(DictionaryFormat.readMain(data))
        refreshUserWords(e)
        e.state = .ready
        DispatchQueue.main.async { [weak self] in if self?.tracker.active == false { self?.bar.clear() } }
    }

    /// Each engine only receives the user words that can be swiped on its layout. Runs on the worker queue.
    private func refreshUserWords(_ e: Engine) {
        let boost = settings.defaultBoost, v = store.version()
        if v == e.userVersion && boost == e.userBoost { return }
        e.decoder.setUserWords(store.userWords().filter { e.decoder.layout.isSwipeable($0.word) }, defaultBoost: boost)
        e.userVersion = v; e.userBoost = boost
    }

    // ---- lifecycle ---------------------------------------------------------------------------------------
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applySettings()
        tracker.forget(); bar.clear()
        worker.async { [weak self] in guard let self else { return }; for e in [self.thai, self.english] where e.state == .ready { self.refreshUserWords(e) } }
    }

    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); updateHeight() }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateHeight()
    }

    /// Height follows the width, so a narrow floating keyboard on iPad gets proportionally small keys.
    /// Our own globe is needed wherever the system draws none: iPhones that report needsInputModeSwitchKey, and the docked iPad keyboard.
    /// The floating iPad keyboard has the system's globe at the bottom left (it still reports true there), so we leave ours out.
    private var isFloating: Bool {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return false }
        let w = view.bounds.width, screenW = view.window?.screen.bounds.width ?? UIScreen.main.bounds.width
        return w > 50 && w < screenW * 0.9
    }

    private func wantsGlobe() -> Bool {
        guard needsInputModeSwitchKey else { return false }
        return !isFloating
    }

    private func updateHeight() {
        let want = wantsGlobe(), snug = isFloating
        if keys.geometry.showGlobe != want || keys.geometry.snug != snug { var g = keys.geometry; g.showGlobe = want; g.snug = snug; keys.geometry = g }
        let w = view.bounds.width
        guard w > 50 else { return }      // not laid out yet: keep the previous height instead of computing a degenerate one
        let kh = keys.preferredHeight(width: w), h = (bar.debug ? 78 : 44) + kh
        if keysHeight?.constant != kh { keysHeight?.constant = kh }
        if heightConstraint?.constant != h { heightConstraint?.constant = h }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.keys.setNeedsLayout() }, completion: { _ in self.updateHeight() })
    }

    private func applySettings() {
        keys.hapticEnabled = settings.haptic; keys.showTrail = settings.showTrail
        keys.heightScale = CGFloat(settings.heightPercent) / 100
        bar.debug = settings.debugScores
        let traits = textDocumentProxy
        let type = traits.keyboardType ?? .default
        var g = keys.geometry
        g.snug = isFloating
        g.hand = UIDevice.current.userInterfaceIdiom == .pad ? .center : settings.hand   // iPad floats instead
        g.showGlobe = wantsGlobe()
        switch type {
        case .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad: g.setLayer(.numpad)
        case .numbersAndPunctuation: g.setLayer(.symbols)
        default: if g.layer == .numpad || g.layer == .symbols { g.showLetters() }
        }
        keys.shift = .off
        keys.swipeEnabled = !(traits.isSecureTextEntry ?? false)
        keys.enterLabel = {
            switch traits.returnKeyType ?? .default {
            case .go: return "ไป"; case .search, .google, .yahoo: return "ค้นหา"; case .send: return "ส่ง"
            case .next: return "ถัดไป"; case .done: return "เสร็จ"; case .continue: return "ต่อไป"; default: return "⏎"
            }
        }()
        keys.geometry = g
        updateHeight()
    }

    override func textDidChange(_ textInput: UITextInput?) { super.textDidChange(textInput); tracker.revalidate() }
    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        // The cursor left the swiped word (or the app changed the text): stop treating it specially.
        tracker.revalidate()
    }

    // ---- KeyboardViewDelegate ------------------------------------------------------------------------------
    func keyboardText(_ text: String) {
        tracker.commit(text)
        if let w = tracker.typedWord { bar.showTyped(w) } else { bar.clear() }
    }

    func keyboardSpace() {
        tracker.space()
        if let w = tracker.typedWord { bar.showTyped(w) } else { bar.clear() }
    }

    func keyboardBackspace() {
        if tracker.backspace() { bar.clear(); return }       // removed the whole swiped word
        textDocumentProxy.deleteBackward()
        if let w = tracker.typedWord { bar.showTyped(w) } else { bar.clear() }
    }

    func keyboardEnter() { tracker.forget(); bar.clear(); textDocumentProxy.insertText("\n") }
    func keyboardGlobe() { advanceToNextInputMode() }

    func keyboardSwipe(points: [Double], layer: KeyLayer, shifted: Bool) {
        let engine = layer == .english ? english : thai
        switch engine.state {
        case .loading: bar.showMessage("กำลังโหลดดิกชันนารี…"); return
        case .failed: bar.showMessage("swipe ใช้ไม่ได้ (ดิกชันนารีโหลดไม่สำเร็จ)"); return
        case .ready: break
        }
        worker.async { [weak self] in
            let result = engine.decoder.decode(points, k: 5)
            DispatchQueue.main.async { self?.apply(result.candidates, engine: engine, shifted: shifted) }
        }
    }

    private func apply(_ cands: [Candidate], engine: Engine, shifted: Bool) {
        if cands.isEmpty { bar.showMessage("ไม่พบคำ (ลาก swipe ให้ยาวขึ้น)"); return }
        let isEnglish = engine === english
        let suffix = isEnglish ? (settings.spaceAfterSwipeEnglish ? " " : "") : (settings.spaceAfterSwipeThai ? " " : "")
        // Shift on an English swipe capitalises the first letter (words that already have capitals are left alone).
        let words = cands.map { c -> String in
            if isEnglish && shifted && !c.word.contains(where: { $0.isUppercase }) { return c.word.prefix(1).uppercased() + c.word.dropFirst() }
            return c.word
        }
        shownLabels = words.enumerated().map { cands[$0.offset].isUser ? "\($0.element) ★" : $0.element }
        shownDetails = cands.map { (String(format: "%.3f", $0.score), String(format: "l%.2f s%.2f", $0.loc, $0.shape)) }
        tracker.swipe(words, suffix: suffix)
        bar.show(words: shownLabels, details: shownDetails, selected: 0)
    }

    private func pick(_ i: Int) { if tracker.pick(i) { bar.show(words: shownLabels, details: shownDetails, selected: i) } }

    /// Long press on the hand-typed word in the bar: add it to "คำศัพท์ของฉัน".
    private func addTypedWord() {
        guard let w = tracker.typedWord else { return }
        let r = store.add(w)
        if let bad = r.rejected.first { bar.showMessage("เพิ่มไม่ได้: \(bad.1)"); return }
        tracker.clearTyped()
        bar.showMessage("เพิ่ม “\(w)” ใน คำศัพท์ของฉัน แล้ว")
        worker.async { [weak self] in guard let self else { return }; for e in [self.thai, self.english] where e.state == .ready { self.refreshUserWords(e) } }
    }
}
