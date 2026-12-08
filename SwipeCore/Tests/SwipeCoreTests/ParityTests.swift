import XCTest
@testable import SwipeCore

/// The Swift decoder must rank and score like swipe_decoder (Python) and the Kotlin port. Fixtures: tools/gen_android_assets.py -> ios/Resources
final class ParityTests: XCTestCase {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")

    private func check(_ layout: SwipeLayout, dict: String, fixture: String) throws {
        let fx = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.resources.appendingPathComponent(fixture))) as! [String: Any]
        let dec = SwipeDecoder(layout: layout)
        dec.loadMain(DictionaryFormat.readMain(try Data(contentsOf: Self.resources.appendingPathComponent(dict))))
        let users = (fx["user"] as! [[Any]]).map { UserWord(word: $0[0] as! String, boost: $0[1] is NSNull ? nil : ($0[1] as! NSNumber).doubleValue) }
        XCTAssertEqual(dec.setUserWords(users), [], "user words rejected")
        XCTAssertEqual(dec.size, fx["dict_size"] as! Int, "dictionary size")
        let cases = fx["cases"] as! [[String: Any]]
        var rankMismatch = 0, worst = 0.0, top1 = 0
        for c in cases {
            let pts = (c["points"] as! [[Double]]).flatMap { $0 }
            let exp = c["expected"] as! [[Any]]
            let got = dec.decode(pts, k: 5).candidates
            XCTAssertEqual(got.count, exp.count, "result count for \(c["word"] as! String)")
            var same = true
            for i in got.indices where i < exp.count {
                let e = exp[i][1] as! Double
                let rel = abs(got[i].score - e) / max(1e-12, abs(e))
                worst = max(worst, rel)
                if got[i].word != (exp[i][0] as! String) && rel > 1e-6 { same = false }
            }
            if !same { rankMismatch += 1 }
            if let g = got.first, g.word == (exp[0][0] as! String) { top1 += 1 }
        }
        print("\(layout.id): cases=\(cases.count) rank mismatches=\(rankMismatch) top1 same=\(top1) worst rel score diff=\(worst)")
        XCTAssertEqual(rankMismatch, 0)
        XCTAssertLessThan(worst, 1e-4)
    }

    func testThaiMatchesPython() throws { try check(KedmaneeLayout.shared, dict: "dict_th.tsv", fixture: "parity.json") }
    func testEnglishMatchesPython() throws { try check(QwertyLayout.shared, dict: "dict_en.tsv", fixture: "parity_en.json") }

    func testEmptyInputIsNoOp() throws {
        let dec = SwipeDecoder(layout: QwertyLayout.shared)
        dec.loadMain(DictionaryFormat.readMain(try Data(contentsOf: Self.resources.appendingPathComponent("dict_en.tsv"))))
        XCTAssertTrue(dec.decode([]).candidates.isEmpty)
        XCTAssertTrue(dec.decode([1.0, 0.0]).candidates.isEmpty)
    }

    func testLayoutsDoNotMix() {
        XCTAssertNil(QwertyLayout.shared.keyPath("กา")); XCTAssertNil(KedmaneeLayout.shared.keyPath("go"))
        XCTAssertEqual(QwertyLayout.shared.keyPath("iPhone"), QwertyLayout.shared.keyPath("iphone"))
        // Thai marks combine with their consonant into one grapheme; the path must still visit every key.
        XCTAssertEqual(KedmaneeLayout.shared.keyPath("กุ")?.count, 2)
    }

    func testUserTextParsing() {
        let p = DictionaryFormat.parseUserText("# c\nสวัสดี\t6\nบิทแฟคตอรี่\n\nคำ 2.5\nwifi 6\n")
        XCTAssertEqual(p.map { $0.word }, ["สวัสดี", "บิทแฟคตอรี่", "คำ", "wifi"])
        XCTAssertEqual(p.map { $0.boost }, [6.0, nil, 2.5, 6.0])
    }
}
