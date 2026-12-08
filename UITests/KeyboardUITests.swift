import XCTest

/// Smoke test on a simulator: switch to the keyboard, look at it, type a swipe-like drag. Screenshots are attached to the result bundle.
final class KeyboardUITests: XCTestCase {
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testKeyboardShowsAndSwipes() throws {
        let app = XCUIApplication(); app.launch()
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        sleep(1)
        let globe = app.buttons["Next keyboard"]
        XCTAssertTrue(globe.exists)
        globe.press(forDuration: 1.2)
        sleep(1); shot("menu")
        let item = app.staticTexts["Slop Swipe Keyboard"].firstMatch
        if item.waitForExistence(timeout: 3) { item.tap() } else { XCTFail("keyboard not in the globe menu") }
        sleep(2)
        shot("keyboard")
        let w = app.windows.firstMatch
        // swipe along the space bar: Thai -> English
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.878)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.70, dy: 0.878)))
        sleep(1); shot("english")
        // a straight drag along the home row, a ... l
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.148, dy: 0.765)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.765)))
        sleep(2); shot("swiped")
    }

    /// iPad: select our keyboard from the globe menu (docked), then pinch it to float.
    func testIPadFloatingAndDocked() throws {
        let app = XCUIApplication(); app.launch()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); sleep(2)
        let globe = app.buttons["Next keyboard"].firstMatch
        XCTAssertTrue(globe.waitForExistence(timeout: 5), "no globe")
        globe.press(forDuration: 1.5); sleep(1); shot("ipad-menu")
        let names = app.staticTexts.allElementsBoundByIndex.map { $0.label }
        print("STATIC TEXTS: \(names)")
        let items = app.staticTexts.matching(NSPredicate(format: "label == 'Slop Swipe Keyboard'")).allElementsBoundByIndex
        XCTAssertFalse(items.isEmpty); items.last!.tap()
        sleep(3); shot("ipad-docked")
        let kb = app.keyboards.firstMatch
        kb.pinch(withScale: 0.4, velocity: -1); sleep(3); shot("ipad-after-pinch")
        print("KEYBOARD FLOATING? frame=\(app.keyboards.firstMatch.frame)")
    }

    /// Symbols layer: a tap in the empty space beside "1" must not type anything; a tap on the key must.
    func testEmptySpaceBesideKeyTypesNothing() throws {
        let app = XCUIApplication(); app.launch()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); sleep(1)
        let globe = app.buttons["Next keyboard"]
        globe.press(forDuration: 1.2); sleep(1)
        app.staticTexts.matching(NSPredicate(format: "label == 'Slop Swipe Keyboard'")).allElementsBoundByIndex.last!.tap(); sleep(2)
        let w = app.windows.firstMatch
        func tap(_ x: Double, _ y: Double) { w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap(); usleep(300_000) }
        tap(0.07, 0.878)                    // ?123
        sleep(1); shot("symbols")
        let before = (field.value as? String) ?? ""
        tap(0.06, 0.70)                     // empty space left of "1" (first symbols row)
        XCTAssertEqual((field.value as? String) ?? "", before, "typed something from empty space")
        tap(0.5, 0.70); shot("after")
    }
}
