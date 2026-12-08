import XCTest
@testable import SwipeCore

private final class FakeProxy: TextProxy {
    var text = ""
    var contextBefore: String? { text }
    func insert(_ t: String) { text += t }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }   // grapheme-wise, like a real editor
}

final class ModelTests: XCTestCase {
    // ---- geometry --------------------------------------------------------------------------------
    private func rows(_ b: [KeyButton]) -> [Int: (Float, Float)] {
        Dictionary(grouping: b, by: { $0.row }).mapValues { ($0.map { $0.x0 }.min()!, $0.map { $0.x1 }.max()!) }
    }

    func testBottomRowIsIdenticalInEveryLetterLayerAndFullWidth() {
        var sigs: [[Float]] = []
        for l in [KeyLayer.thai, .english, .symbols] {
            let b = KeyboardGeometry(layer: l).build().buttons.filter { $0.row == 4 }
            XCTAssertEqual(b.map { $0.kind }, [.layer, .char, .space, .char, .enter])
            sigs.append(b.flatMap { [$0.x0, $0.x1] })
            XCTAssertEqual(b.first!.x0, 0.25, accuracy: 1e-4); XCTAssertEqual(b.last!.x1, 12.25, accuracy: 1e-4)
        }
        XCTAssertEqual(sigs[0], sigs[1]); XCTAssertEqual(sigs[0], sigs[2])
    }

    func testRowsAreCentredOnOneAxis() {
        for l in [KeyLayer.thai, .english, .symbols] {
            for (r, (a, b)) in rows(KeyboardGeometry(layer: l).build().buttons) where !(l == .symbols && r == 3) { XCTAssertEqual((a + b) / 2, KeyboardGeometry(layer: l).viewWidth / 2, accuracy: 0.01, "\(l) row \(r)") }
        }
    }

    func testEnglishShiftRowIsAsWideAsTheBottomRow() {
        let r = rows(KeyboardGeometry(layer: .english).build().buttons)
        XCTAssertEqual(r[3]!.0, r[4]!.0, accuracy: 1e-4); XCTAssertEqual(r[3]!.1, r[4]!.1, accuracy: 1e-4)
    }

    func testHandednessLeavesAQuarterKeyMargin() {
        let l = KeyboardGeometry(layer: .thai, hand: .left).build().buttons, r = KeyboardGeometry(layer: .thai, hand: .right).build().buttons
        XCTAssertEqual(l.map { $0.x0 }.min()!, 0.25, accuracy: 1e-4)
        XCTAssertEqual(13.5 - r.map { $0.x1 }.max()!, 0.25, accuracy: 1e-4)
        // centred: the widest row is a quarter key from both edges of a 12.5-key view
        for layer in [KeyLayer.thai, .english, .numpad] {
            let c = KeyboardGeometry(layer: layer).build().buttons
            XCTAssertEqual(c.map { $0.x0 }.min()!, 0.25, accuracy: 1e-4); XCTAssertEqual(12.5 - c.map { $0.x1 }.max()!, 0.25, accuracy: 1e-4)
        }
    }

    func testSnugKeepsOnlyAHairlineMargin() {
        var g = KeyboardGeometry(layer: .thai); g.snug = true
        let b = g.build().buttons
        XCTAssertEqual(g.viewWidth, 12.1, accuracy: 1e-4)
        XCTAssertEqual(b.map { $0.x0 }.min()!, 0.05, accuracy: 1e-4); XCTAssertEqual(12.1 - b.map { $0.x1 }.max()!, 0.05, accuracy: 1e-4)
    }

    func testNumpadHasFourRowsAndNoBottomRow() {
        let b = KeyboardGeometry(layer: .numpad).build().buttons
        XCTAssertEqual(Set(b.map { $0.row }), [0, 1, 2, 3])
        XCTAssertEqual(b.filter { $0.row == 3 }.map { $0.label }.sorted(), [",", "0"])
        XCTAssertTrue(KeyboardGeometry(layer: .numpad, showGlobe: true).build().buttons.contains { $0.kind == .globe })
    }

    func testGlobeKeepsTheBottomRowFullWidth() {
        let b = KeyboardGeometry(layer: .thai, showGlobe: true).build().buttons.filter { $0.row == 4 }
        XCTAssertEqual(b.map { $0.kind }, [.globe, .layer, .char, .space, .char, .enter])
        XCTAssertEqual(b.first!.x0, 0.25, accuracy: 1e-4); XCTAssertEqual(b.last!.x1, 12.25, accuracy: 1e-4)
    }

    func testLanguageToggleFromSymbolsKeepsSymbols() {
        var g = KeyboardGeometry(layer: .thai)
        g.setLayer(.symbols); g.toggleLanguage()
        XCTAssertEqual(g.layer, .symbols); g.showLetters(); XCTAssertEqual(g.layer, .english)
    }

    // ---- swipe through the geometry into the decoder ------------------------------------------------
    func testKeyCentresMapBackToDecoderCoordinates() {
        for layer in [KeyLayer.thai, .english] {
            for hand in [Hand.center, .left, .right] {
                let g = KeyboardGeometry(layer: layer, hand: hand)
                let (buttons, off) = g.build()
                let unit = 25.0, padX = 3.0, padTop = 4.0, rowPx = unit * 1.45 * 1.15
                let layout = g.swipeLayout!
                for k in layout.keys {
                    let b = buttons.first { $0.kind == .letter && $0.label == k.base }!
                    let px = padX + Double(b.cx) * unit, py = padTop + (Double(b.row) + 0.5) * rowPx
                    let (x, y) = g.decoderPoint(x: px, y: py, padX: padX, padTop: padTop, unit: unit, rowPx: rowPx, frameOffset: off)
                    XCTAssertEqual(x, Double(k.x), accuracy: 1e-3, "\(layer) \(hand) \(k.base) x"); XCTAssertEqual(y, Double(k.y), accuracy: 1e-3, "\(layer) \(hand) \(k.base) y")
                }
            }
        }
    }

    // ---- tracker ----------------------------------------------------------------------------------------
    func testBackspaceRemovesWholeSwipedWordWithItsSpace() {
        let p = FakeProxy(); p.text = "hi "; let t = SwipeTextTracker(proxy: p)
        t.swipe(["hello", "help"], suffix: " ")
        XCTAssertEqual(p.text, "hi hello ")
        XCTAssertTrue(t.backspace()); XCTAssertEqual(p.text, "hi ")
        XCTAssertFalse(t.backspace(), "second backspace is left to the app")
    }

    func testThaiWordWithCombiningMarksIsRemovedWhole() {
        let p = FakeProxy(); let t = SwipeTextTracker(proxy: p)
        t.swipe(["ขอบคุณ"], suffix: " ")
        XCTAssertTrue(t.backspace()); XCTAssertEqual(p.text, "")
    }

    func testPickReplacesTheWordInPlace() {
        let p = FakeProxy(); let t = SwipeTextTracker(proxy: p)
        t.swipe(["hello", "help"], suffix: " ")
        XCTAssertTrue(t.pick(1)); XCTAssertEqual(p.text, "help ")
        XCTAssertTrue(t.backspace()); XCTAssertEqual(p.text, "")
    }

    func testMovedCursorMakesBackspaceNormal() {
        let p = FakeProxy(); let t = SwipeTextTracker(proxy: p)
        t.swipe(["hello"], suffix: " ")
        p.text = "hel"                                  // the user moved the cursor into the word
        XCTAssertFalse(t.backspace()); XCTAssertEqual(p.text, "hel")
    }

    func testSpaceAfterSwipeIsNotDoubled() {
        let p = FakeProxy(); let t = SwipeTextTracker(proxy: p)
        t.swipe(["hello"], suffix: " "); t.space()
        XCTAssertEqual(p.text, "hello ")
        t.space(); XCTAssertEqual(p.text, "hello  ")
    }

    func testTypedWordIsTrackedForAddToMyWords() {
        let p = FakeProxy(); let t = SwipeTextTracker(proxy: p)
        t.commit("a"); t.commit("b"); XCTAssertEqual(t.typedWord, "ab")
        t.backspace(); XCTAssertEqual(t.typedWord, "a")
        t.commit("1"); XCTAssertNil(t.typedWord)
    }

    // ---- user dictionary ------------------------------------------------------------------------------------
    private func store() -> UserDictionaryStore {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return UserDictionaryStore(directory: d)
    }

    func testWordsAreGroupedByLanguageAndRoundTrip() {
        let s = store()
        s.add("บิทแฟคตอรี่\nสวัสดี 6\nbitfactory\niPhone 2.5")
        XCTAssertEqual(s.entries(.thai).map { $0.word }, ["บิทแฟคตอรี่", "สวัสดี"])
        XCTAssertEqual(s.entries(.english).map { $0.word }, ["bitfactory", "iPhone"])
        let text = s.exportText(); s.clear()
        XCTAssertEqual(s.add(text).added, 4)
        XCTAssertEqual(s.entries().map { $0.boost }, [nil, 6, nil, 2.5])
    }

    func testWrongLanguageIsRejectedAndClearKeepsTheOther() {
        let s = store()
        let r = s.add("hello\nสวัสดี", only: .thai)
        XCTAssertEqual(r.added, 1); XCTAssertEqual(r.rejected.map { $0.0 }, ["hello"])
        s.add("hello"); s.clear(.english)
        XCTAssertEqual(s.entries().map { $0.word }, ["สวัสดี"])
    }
}
