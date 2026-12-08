import UIKit

/// Strip above the keys: top-5 words for the last swipe (first = already inserted), a hand-typed word to add, or a status message.
final class CandidateBar: UIView {
    var onPick: ((Int) -> Void)?
    var onAddTyped: (() -> Void)?
    var debug = false { didSet { heightConstraint.constant = debug ? 78 : 44; invalidateIntrinsicContentSize() } }
    /// The bar is exactly this tall whatever it shows, so the keys below never move when suggestions appear.
    private lazy var heightConstraint: NSLayoutConstraint = { let c = heightAnchor.constraint(equalToConstant: 44); c.priority = .required; return c }()

    private let labels: [UILabel] = (0..<5).map { _ in
        let l = UILabel(); l.textAlignment = .center; l.numberOfLines = 3; l.font = .systemFont(ofSize: 18)
        l.adjustsFontSizeToFitWidth = true; l.minimumScaleFactor = 0.5; l.isUserInteractionEnabled = true
        l.setContentCompressionResistancePriority(.defaultLow, for: .vertical); l.setContentHuggingPriority(.defaultLow, for: .vertical); return l
    }
    private let stack = UIStackView()
    private var tappable: [Bool] = Array(repeating: false, count: 5)
    private var addable = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.label.withAlphaComponent(0.06)
        heightConstraint.isActive = true
        clipsToBounds = true
        stack.axis = .horizontal; stack.distribution = .fill; stack.spacing = 0
        addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                                     stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor)])
        for (i, l) in labels.enumerated() {
            stack.addArrangedSubview(l)
            l.tag = i
            l.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
            if i == 0 { l.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))) }
        }
        equalWidths(); clear()
    }
    required init?(coder: NSCoder) { fatalError() }

    private var widthConstraints: [NSLayoutConstraint] = []
    private func equalWidths(first: CGFloat = 1, rest: CGFloat = 1) {
        NSLayoutConstraint.deactivate(widthConstraints); widthConstraints = []
        for l in labels.dropFirst() where !l.isHidden {
            widthConstraints.append(l.widthAnchor.constraint(equalTo: labels[0].widthAnchor, multiplier: rest / first))
        }
        NSLayoutConstraint.activate(widthConstraints)
    }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: debug ? 78 : 44) }

    @objc private func tapped(_ g: UITapGestureRecognizer) { if let i = g.view?.tag, tappable[i] { onPick?(i) } }
    @objc private func longPressed(_ g: UILongPressGestureRecognizer) { if g.state == .began, addable { onAddTyped?() } }

    private func reset() {
        addable = false
        for (i, l) in labels.enumerated() { l.isHidden = false; l.attributedText = nil; l.text = ""; l.font = .systemFont(ofSize: 18); l.textColor = .label; tappable[i] = false }
    }
    func clear() {
        reset(); equalWidths()
        labels[0].text = "ลากนิ้วผ่านตัวอักษรเพื่อพิมพ์"; labels[0].font = .systemFont(ofSize: 13); labels[0].textColor = .tertiaryLabel
        labels.dropFirst().forEach { $0.isHidden = true }
        equalWidths()
    }

    func showMessage(_ msg: String) {
        reset()
        labels[0].text = msg; labels[0].font = .systemFont(ofSize: 14); labels[0].textColor = .secondaryLabel
        labels.dropFirst().forEach { $0.isHidden = true }
        equalWidths()
    }

    /// Hand-typed word with a hint about long-pressing it.
    func showTyped(_ word: String) {
        reset(); addable = true
        labels[0].text = word; labels[0].font = .boldSystemFont(ofSize: 18); labels[0].textColor = tintColor
        labels[1].text = "กดค้างที่คำเพื่อเพิ่มใน “คำศัพท์ของฉัน”"; labels[1].font = .systemFont(ofSize: 12); labels[1].textColor = .secondaryLabel
        labels.dropFirst(2).forEach { $0.isHidden = true }
        equalWidths(first: 1, rest: 4)
    }

    func show(words: [String], details: [(String, String)], selected: Int) {
        reset(); equalWidths()
        for (i, l) in labels.enumerated() {
            guard i < words.count else { continue }
            let main = NSMutableAttributedString(string: words[i], attributes: [.font: i == selected ? UIFont.boldSystemFont(ofSize: 18) : UIFont.systemFont(ofSize: 18),
                                                                                .foregroundColor: i == selected ? tintColor! : UIColor.label])
            if debug {
                main.append(NSAttributedString(string: "\n" + details[i].0, attributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.secondaryLabel]))
                main.append(NSAttributedString(string: "\n" + details[i].1, attributes: [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.secondaryLabel]))
            }
            l.attributedText = main; tappable[i] = true
        }
    }
}
