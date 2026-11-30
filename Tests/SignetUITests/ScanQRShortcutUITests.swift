import XCTest

/// The dashboard's Scan QR code shortcut: a button just left of the ••• menu that opens the
/// scan sheet (iOS only; the Mac has it in the menu).
final class ScanQRShortcutUITests: XCTestCase {
    func testScanButtonSitsLeftOfTheMenuAndOpensTheScanner() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-showsDisclaimer", "NO", "-appLockEnabled", "NO"]
        app.launch()
        if app.buttons["Watch an address"].waitForExistence(timeout: 5) {
            // Give the app an account first, so the dashboard shows.
            app.buttons["Watch an address"].tap()
            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText("tz1VSUr8wwNhLAzempoch5d6hLRiTh8Cjcjb")
            let name = app.textFields.element(boundBy: 1)
            name.tap(); name.typeText("Seed")
            app.navigationBars["Watch an address"].buttons["Add"].tap()
        }
        let scan = app.buttons["Scan QR code"]
        let more = app.buttons["More"]
        XCTAssertTrue(scan.waitForExistence(timeout: 10))
        XCTAssertTrue(more.exists)
        XCTAssertLessThanOrEqual(scan.frame.maxX, more.frame.minX, "Scan QR code should sit to the left of the ••• menu")
        scan.tap()
        XCTAssertTrue(app.navigationBars["Scan QR code"].waitForExistence(timeout: 5))
        app.navigationBars["Scan QR code"].buttons["Cancel"].tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5))
    }
}
