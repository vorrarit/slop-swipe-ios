import Foundation

public struct WordEntry { public let word: String; public let freq: Int64
    public init(word: String, freq: Int64) { self.word = word; self.freq = freq } }

/// boost == nil -> DecoderConfig.defaultUserBoost
public struct UserWord: Equatable { public let word: String; public let boost: Double?
    public init(word: String, boost: Double?) { self.word = word; self.boost = boost } }

/// Parsing for the bundled dictionary (word<TAB>freq) and for user-dictionary text (word or word<TAB>boost).
public enum DictionaryFormat {
    public static func nfc(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping }

    public static func readMain(_ data: Data) -> [WordEntry] {
        var out: [WordEntry] = []; out.reserveCapacity(62000)
        let text = String(decoding: data, as: UTF8.self)
        text.enumerateLines { line, _ in
            guard let t = line.firstIndex(of: "\t"), t != line.startIndex else { return }
            let f = Int64(line[line.index(after: t)...].trimmingCharacters(in: .whitespaces)) ?? 0
            out.append(WordEntry(word: String(line[..<t]), freq: f))
        }
        return out
    }

    /// One entry per line. `word`, `word<TAB>boost` or `word boost` (last token numeric). `#` starts a comment line.
    public static func parseUserText(_ text: String) -> [UserWord] {
        var out: [UserWord] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init)
            if parts.count >= 2, let b = Double(parts.last!) { out.append(UserWord(word: nfc(parts.dropLast().joined()), boost: b)) }
            else { out.append(UserWord(word: nfc(parts.joined()), boost: nil)) }
        }
        return out
    }
}
