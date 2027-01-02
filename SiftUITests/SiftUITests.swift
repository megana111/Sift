import XCTest

final class SiftUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testManualTaskAppearsInTasksAndCanBeDeleted() throws {
        let app = launchPastOnboarding()

        // Deleting from the task's own screen asks first.
        let first = addManualTask(in: app)
        first.tap()
        XCTAssertTrue(app.navigationBars["Task"].waitForExistence(timeout: 5))
        let delete = app.buttons["Delete task"]
        for _ in 0..<6 where !delete.exists || !delete.isHittable { app.swipeUp() }
        delete.tap()
        confirmDeletion(of: first, in: app)
        XCTAssertTrue(app.navigationBars["Task"].waitForNonExistence(timeout: 5), "Task screen should close")

        // So does swiping in the list, and Cancel keeps the task.
        app.tabBars.buttons["Dashboard"].tap()
        let second = addManualTask(in: app)
        second.swipeLeft(velocity: .slow)
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 5), "Deleting should ask first")
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5), "Cancel should keep the task")

        second.swipeLeft(velocity: .slow)
        app.buttons["Delete"].tap()
        confirmDeletion(of: second, in: app)
    }

    @MainActor
    func testSaveAndNextOpensNextDraft() throws {
        let run = UUID().uuidString.prefix(6)
        let older = "Water the ferns \(run)"
        let newer = "Order printer paper \(run)"

        let app = launchPastOnboarding()
        // Two separate imports: OCR-only makes one draft each, so "next" has to cross imports.
        for text in [older, newer] { paste(text, in: app) }

        app.tabBars.buttons["Inbox"].tap()
        XCTAssertTrue(app.staticTexts[older].waitForExistence(timeout: 15), "Older draft should be in Inbox")
        XCTAssertTrue(app.staticTexts[newer].waitForExistence(timeout: 15), "Newer draft should be in Inbox")
        app.buttons["Review draft"].firstMatch.tap() // newest first

        XCTAssertTrue(field(showing: newer, in: app).waitForExistence(timeout: 5), "Newest draft should open")
        app.buttons["Save and review next"].tap()

        XCTAssertTrue(field(showing: older, in: app).waitForExistence(timeout: 8), "Next draft should open")
        XCTAssertFalse(field(showing: newer, in: app).exists)
        XCTAssertTrue(app.navigationBars["Review"].exists)

        XCTAssertTrue(app.buttons["Category Task"].isHittable, "Current category should be visible")

        // Empty fields stay out of the way until asked for.
        XCTAssertFalse(app.textFields["Eligibility"].exists)
        let more = app.buttons["More details"]
        let bottomBar = app.buttons["Approve and save"].frame
        for _ in 0..<4 where !more.exists || more.frame.maxY > bottomBar.minY { app.swipeUp() }
        more.tap()
        XCTAssertTrue(app.textFields["Eligibility"].waitForExistence(timeout: 5), "More details should expand")
        XCTAssertTrue(app.navigationBars["Review"].exists, "Should still be reviewing")

        app.navigationBars["Review"].buttons["More actions"].tap()
        app.buttons["Dismiss draft"].tap()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 5), "Closing should return to Inbox")
        XCTAssertFalse(app.staticTexts[newer].exists, "Saved draft should have left Inbox")
    }

    @MainActor
    func testDeletingAnImportAsksFirst() throws {
        let text = "Return the ladder \(UUID().uuidString.prefix(6))"
        let app = launchPastOnboarding()
        paste(text, in: app)

        app.tabBars.buttons["Inbox"].tap()
        XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 15), "Draft should be in Inbox")

        app.buttons["More actions"].firstMatch.tap() // newest first
        app.buttons["Delete source"].tap()
        let confirm = app.buttons["Delete import"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Deleting should ask first")
        XCTAssertTrue(app.staticTexts[text].exists, "Nothing should be deleted before confirming")

        confirm.tap()
        XCTAssertTrue(app.staticTexts[text].waitForNonExistence(timeout: 5), "Confirming should delete the draft")
    }

    @MainActor
    func testSettingsHidesUnavailableSearch() throws {
        let app = launchPastOnboarding()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()

        // The key field follows the chosen AI provider.
        XCTAssertTrue(app.secureTextFields["Claude API key"].waitForExistence(timeout: 5))
        app.buttons["OpenAI"].tap()
        XCTAssertTrue(app.secureTextFields["OpenAI API key"].waitForExistence(timeout: 5))
        app.buttons["Claude"].tap()
        XCTAssertTrue(app.secureTextFields["Claude API key"].waitForExistence(timeout: 5))

        // Import comes right after where Search used to be, so reaching it means Search would have been seen.
        let importSetting = app.switches["Auto-check screenshots on launch"]
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !importSetting.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(importSetting.exists, "Import settings should be reachable")
        XCTAssertFalse(app.secureTextFields["Search API key"].exists)
        XCTAssertFalse(app.buttons["Test connection"].exists)
    }

    // MARK: - Helpers

    /// Starts on the Dashboard, ends on the Tasks list, and returns the new task's row.
    @MainActor
    private func addManualTask(in app: XCUIApplication) -> XCUIElement {
        // Unique per run, so a task left by an earlier run can't satisfy the checks.
        let title = "UI Test Task \(UUID().uuidString.prefix(8))"
        openAddMenuItem("Add manually", in: app)

        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        type(title, into: titleField)
        app.buttons["Save manual task"].tap()

        // Saving switches to Tasks and opens the new task; close it to reach the list.
        XCTAssertTrue(app.navigationBars["Task"].waitForExistence(timeout: 8), "Saved task should open")
        app.navigationBars["Task"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 5), "Tasks tab should be showing")

        // Each row is one button labelled "<title>, <category>, <status>".
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "New task should be listed in Tasks")
        return row
    }

    @MainActor
    private func confirmDeletion(of row: XCUIElement, in app: XCUIApplication) {
        let confirm = app.alerts.buttons["Delete permanently"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Deleting should ask first")
        confirm.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "Deleted task should leave the list")
    }

    @MainActor
    private func launchPastOnboarding() -> XCUIApplication {
        let app = XCUIApplication()
        // Always start at onboarding, whatever this simulator has stored.
        app.launchArguments += ["-sift.hasCompletedOnboarding", "NO"]
        app.launch()

        let next = app.buttons["Next onboarding screen"]
        for page in 1...3 {
            XCTAssertTrue(next.waitForExistence(timeout: 10), "Onboarding page \(page) should have a next button")
            next.tap()
        }
        let skip = app.buttons["Skip and use OCR-only"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "Last onboarding page should offer OCR-only")
        skip.tap()
        return app
    }

    @MainActor
    private func openAddMenuItem(_ item: String, in app: XCUIApplication) {
        let addButton = app.buttons["Add or import"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 8), "Dashboard should show add button")
        addButton.tap()

        // The Dashboard has quick actions with the same names, so look only inside the menu.
        let button = app.sheets["Add to Sift"].buttons[item]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Add menu should offer \(item)")
        button.tap()
    }

    @MainActor
    private func paste(_ text: String, in app: XCUIApplication) {
        openAddMenuItem("Paste text or URL", in: app)
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ AND elementType IN %@", "Paste text or URL",
                        [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue])
        ).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        type(text, into: field)
        app.buttons["Add pasted content to Sift"].tap()
        XCTAssertTrue(app.navigationBars["Paste"].waitForNonExistence(timeout: 8), "Paste screen should close")
    }

    /// A tap that lands while a sheet is still sliding up is lost, so tap again until the field has focus.
    @MainActor
    private func type(_ text: String, into field: XCUIElement) {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for _ in 0..<3 {
            field.tap()
            let focus = XCTNSPredicateExpectation(predicate: focused, object: field)
            if XCTWaiter().wait(for: [focus], timeout: 3) == .completed { break }
        }
        field.typeText(text)
    }

    @MainActor
    private func field(showing value: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", value)).firstMatch
    }
}
