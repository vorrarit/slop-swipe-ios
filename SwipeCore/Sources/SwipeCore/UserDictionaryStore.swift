import Foundation

public enum DictLanguage: String, CaseIterable { case thai, english }

/// The user's own words in `word` / `word<TAB>boost` lines (same format as Android and data/user_dict.txt).
/// Written by the app (settings, import) and the keyboard (long press), read by the keyboard; [version] tells it when to reload.
public final class UserDictionaryStore {
    public struct Entry: Equatable { public let word: String; public let boost: Double?
        public var language: DictLanguage? { UserDictionaryStore.language(of: word) } }
    public struct AddReport { public var added = 0, updated = 0, rejected: [(String, String)] = [] }

    private let file: URL
    private let lock = NSLock()

    public init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("user_dict.txt")
    }

    public static func language(of word: String) -> DictLanguage? {
        if KedmaneeLayout.shared.keyPath(word) != nil { return .thai }
        if QwertyLayout.shared.keyPath(word) != nil { return .english }
        return nil
    }

    public func version() -> Double {
        guard let a = try? FileManager.default.attributesOfItem(atPath: file.path) else { return 0 }
        return ((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 31 + Double((a[.size] as? NSNumber)?.intValue ?? 0)
    }

    public func entries() -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        return readLocked()
    }
    public func entries(_ language: DictLanguage) -> [Entry] { entries().filter { $0.language == language } }
    public func userWords() -> [UserWord] { entries().map { UserWord(word: $0.word, boost: $0.boost) } }

    private func readLocked() -> [Entry] {
        guard let d = try? Data(contentsOf: file) else { return [] }
        return DictionaryFormat.parseUserText(String(decoding: d, as: UTF8.self)).map { Entry(word: $0.word, boost: $0.boost) }
    }
    private func saveLocked(_ list: [Entry]) { try? Self.format(list).write(to: file, atomically: true, encoding: .utf8) }
    private static func fmt(_ d: Double) -> String { d == d.rounded() ? String(Int64(d)) : String(d) }
    private static func format(_ list: [Entry]) -> String {
        list.map { $0.boost == nil ? "\($0.word)\n" : "\($0.word)\t\(fmt($0.boost!))\n" }.joined()
    }

    /// Whole dictionary in the file format: what export writes and import reads.
    public func exportText() -> String { Self.format(entries()) }

    /// [text] may hold many lines. Words that can't be swiped are rejected with a reason; `only` rejects the other language.
    @discardableResult
    public func add(_ text: String, only: DictLanguage? = nil) -> AddReport {
        lock.lock(); defer { lock.unlock() }
        var order: [String] = [], map: [String: Entry] = [:]
        for e in readLocked() { if map[e.word] == nil { order.append(e.word) }; map[e.word] = e }
        var r = AddReport()
        for line in DictionaryFormat.parseUserText(text.replacingOccurrences(of: "\u{FEFF}", with: "")) {
            let w = line.word
            let lang = Self.language(of: w)
            if w.isEmpty { continue }
            if let only = only, let lang = lang, lang != only {
                r.rejected.append((w, only == .thai ? "ไม่ใช่คำไทย (เลือกภาษาอังกฤษถ้าต้องการเพิ่มคำนี้)" : "ไม่ใช่คำอังกฤษ (เลือกภาษาไทยถ้าต้องการเพิ่มคำนี้)"))
            } else if lang == nil {
                r.rejected.append((w, "ต้องเป็นอักษรไทยล้วน หรือ a-z ล้วน"))
            } else if (KedmaneeLayout.shared.keyPath(w) ?? QwertyLayout.shared.keyPath(w) ?? []).count < 2 {
                r.rejected.append((w, "ใช้ปุ่มเดียวกันทั้งคำ swipe ไม่ได้"))
            } else {
                if map[w] != nil { r.updated += 1 } else { r.added += 1; order.append(w) }
                map[w] = Entry(word: w, boost: line.boost)
            }
        }
        saveLocked(order.map { map[$0]! })
        return r
    }

    public func remove(_ word: String) {
        lock.lock(); defer { lock.unlock() }
        saveLocked(readLocked().filter { $0.word != word })
    }
    public func clear() { lock.lock(); defer { lock.unlock() }; try? FileManager.default.removeItem(at: file) }
    public func clear(_ language: DictLanguage) {
        lock.lock(); defer { lock.unlock() }
        saveLocked(readLocked().filter { $0.language != language })
    }
}
