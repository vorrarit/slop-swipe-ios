import Foundation

/// The slice of UITextDocumentProxy we need (so this logic is testable without UIKit).
public protocol TextProxy: AnyObject {
    var contextBefore: String? { get }
    func insert(_ text: String)
    func deleteBackward()
}

/// iOS keyboards cannot use composing (underlined) text, so we emulate the Android behaviour that matters:
/// the last swiped word (plus its auto-space) is remembered, so Backspace removes it whole and another candidate can replace it.
/// If the text before the cursor no longer ends with it (cursor moved, app changed the text) we forget it and Backspace is normal.
public final class SwipeTextTracker {
    private let proxy: TextProxy
    public private(set) var word: String?
    private var suffix = ""
    public private(set) var alternatives: [String] = []
    /// Hand-typed word in progress (or just finished by space), offered for "add to my words".
    public private(set) var typedWord: String?

    public init(proxy: TextProxy) { self.proxy = proxy }

    public var active: Bool { word != nil }

    /// Forget everything tracked (cursor moved, new field).
    public func forget() { word = nil; suffix = ""; alternatives = []; typedWord = nil }

    private var tail: String { (word ?? "") + suffix }

    private func tailIntact() -> Bool { guard let w = word else { return false }; return (proxy.contextBefore ?? "").hasSuffix(w + suffix) }

    /// Delete exactly the last `scalars` unicode scalars, however the editor groups them per deleteBackward().
    private func deleteScalars(_ scalars: Int) {
        let start = proxy.contextBefore?.unicodeScalars.count
        var n = 0
        while n < scalars {
            if let s = start, let now = proxy.contextBefore?.unicodeScalars.count, s - now >= scalars { break }
            proxy.deleteBackward(); n += 1
        }
    }

    /// Call when the editor says the selection/text changed: forgets the word if the text before the cursor no longer ends with it.
    public func revalidate() { if active && !tailIntact() { forget() } }

    /// Insert a decoded word (the previous swiped word is simply left in the text).
    public func swipe(_ alternatives: [String], suffix: String) {
        typedWord = nil
        word = alternatives[0]; self.suffix = suffix; self.alternatives = alternatives
        proxy.insert(alternatives[0] + suffix)
    }

    /// Replace the last swiped word with another candidate.
    @discardableResult
    public func pick(_ index: Int) -> Bool {
        guard let w = word, alternatives.indices.contains(index), tailIntact() else { forget(); return false }
        deleteScalars((w + suffix).unicodeScalars.count)
        word = alternatives[index]
        proxy.insert(word! + suffix)
        return true
    }

    /// True if a swiped word was removed whole (the key press is consumed).
    public func backspace() -> Bool {
        typedWord = typedWord.flatMap { $0.count > 1 ? String($0.dropLast()) : nil }
        guard let w = word else { return false }
        let ok = tailIntact()
        let n = (w + suffix).unicodeScalars.count
        word = nil; suffix = ""; alternatives = []
        guard ok else { return false }
        deleteScalars(n)
        return true
    }

    /// Any other input ends the swiped word's special status.
    public func commit(_ text: String) {
        word = nil; suffix = ""; alternatives = []
        if text.count == 1, SwipeTextTracker.isWordChar(text.unicodeScalars.first!) { typedWord = (typedWord ?? "") + text }
        else { typedWord = nil }
        proxy.insert(text)
    }

    /// Space: finishes the hand-typed word (kept for "add to my words" until the next input).
    public func space() {
        let hadWord = active
        let suffixIsSpace = suffix == " "
        word = nil; suffix = ""; alternatives = []
        if hadWord && suffixIsSpace { return }   // the swipe's own space counts as this press (no double space)
        proxy.insert(" ")
    }

    public func clearTyped() { typedWord = nil }

    public static func isWordChar(_ s: Unicode.Scalar) -> Bool {
        s.properties.isAlphabetic || (0x0E01...0x0E4E).contains(s.value) && s.value != 0x0E3F
    }
}
