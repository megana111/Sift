import XCTest

final class SiftUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testManualTaskAppearsInTasks() throws {
        let app = XCUIApplication()
        app.launch()

        // Advance onboarding if shown
        for _ in 0..<4 {
            if app.buttons["Next"].waitForExistence(timeout: 1) {
                app.buttons["Next"].tap()
            } else if app.buttons["Continue"].waitForExistence(timeout: 1) {
                app.buttons["Continue"].tap()
            } else {
                break
            }
        }
        if app.buttons["Skip and use OCR-only"].waitForExistence(timeout: 3) {
            app.buttons["Skip and use OCR-only"].tap()
        }

        let addButton = app.buttons["Add or import"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 8), "Dashboard should show add button")
        addButton.tap()
        app.buttons["Add manually"].tap()

        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("UI Test Task")
        app.buttons["Save manual task"].tap()

        app.tabBars.buttons["Tasks"].tap()
        XCTAssertTrue(app.staticTexts["UI Test Task"].waitForExistence(timeout: 5))
    }
}
