import UIKit
import XCTest

final class IPadReaderUITests: XCTestCase {
    override func tearDownWithError() throws {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .portrait
        }
        try super.tearDownWithError()
    }

    @MainActor
    func testThreeColumnLandscapeBookmarksPortraitPopoverAndFocusMode() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Requires iPad simulator")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft

        let app = XCUIApplication()
        app.launchEnvironment = [
            "FORUM_INDEX_UI_TESTING": "1",
            "FORUM_INDEX_UI_TEST_RESET_SUBJECTS": "1",
            "FORUM_INDEX_UI_TEST_RESET_BOOKMARKS": "1",
            "FORUM_INDEX_UI_TEST_RESET_APPEARANCE": "1",
            "FORUM_INDEX_UI_TEST_RESET_OPENED_TOPICS": "1",
            "FORUM_INDEX_UI_TEST_FEED": try fixture("Feed", extension: "json"),
            "FORUM_INDEX_UI_TEST_TAXONOMY": try fixture("Subjects", extension: "json"),
            "FORUM_INDEX_UI_TEST_MARKDOWN": try fixture("Reader", extension: "md"),
            "FORUM_INDEX_UI_TEST_FORUM_DETAIL": try fixture("Forum", extension: "json"),
            "FORUM_INDEX_UI_TEST_HTML": "<html><body><h1>Arduino Forum</h1><p>Topic preview</p></body></html>"
        ]
        app.launch()

        let waniRow = app.buttons["topic-674-103187"].firstMatch
        XCTAssertTrue(waniRow.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.scrollViews["ipad-sidebar-subjects"].waitForExistence(timeout: 5))

        // Select topic inline and verify 3-column workspace.
        waniRow.tap()
        XCTAssertTrue(app.staticTexts["topic-preview-title"].waitForExistence(timeout: 15))
        XCTAssertTrue(waniRow.isHittable)
        attachScreenshot(app, name: "ipad-live-01-3col-landscape-light")

        // Collapse and restore sidebar in wide landscape layout.
        app.buttons["ipad-sidebar-toggle"].firstMatch.tap()
        XCTAssertTrue(app.scrollViews["ipad-sidebar-subjects"].waitForNonExistence(timeout: 5))
        app.buttons["ipad-sidebar-toggle"].firstMatch.tap()
        XCTAssertTrue(app.scrollViews["ipad-sidebar-subjects"].waitForExistence(timeout: 5))

        // Bookmark open topic, switch to Bookmarks + Dark appearance, and collapse sidebar for 2-column view.
        app.buttons["topic-web-star"].firstMatch.tap()
        app.buttons["ipad-sidebar-bookmarks"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["bookmark-tracking-note"].waitForExistence(timeout: 5))

        app.buttons["settings-button"].firstMatch.tap()
        let picker = app.segmentedControls["appearance-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.buttons["Dark"].tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))

        app.buttons["ipad-sidebar-toggle"].firstMatch.tap()
        XCTAssertTrue(app.scrollViews["ipad-sidebar-subjects"].waitForNonExistence(timeout: 5))

        let savedURL = "https://community.wanikani.com/t/how-to-stay-consistent-when-youve-got-a-new-obsession-taking-over-your-mind/75843"
        let savedBookmark = app.buttons["bookmark-\(savedURL)"].firstMatch
        XCTAssertTrue(savedBookmark.waitForExistence(timeout: 5))
        savedBookmark.tap()
        XCTAssertTrue(app.staticTexts["topic-preview-title"].waitForExistence(timeout: 15))
        attachScreenshot(app, name: "ipad-live-02-2col-bookmarks-dark")

        // Restore Light appearance and switch back to Trending before rotating to Portrait.
        app.buttons["ipad-sidebar-toggle"].firstMatch.tap()
        XCTAssertTrue(app.scrollViews["ipad-sidebar-subjects"].waitForExistence(timeout: 5))
        app.buttons["settings-button"].firstMatch.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.buttons["Light"].tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))

        app.scrollViews["ipad-sidebar-subjects"].buttons["Trending"].firstMatch.tap()
        XCTAssertTrue(waniRow.waitForExistence(timeout: 10))

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.scrollViews["ipad-sidebar-subjects"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(waniRow.waitForExistence(timeout: 5))
        waniRow.tap()
        XCTAssertTrue(app.staticTexts["topic-preview-title"].waitForExistence(timeout: 15))

        app.buttons["topic-header-forum-overview"].firstMatch.tap()
        XCTAssertTrue(app.buttons["forum-overview-forum-link"].waitForExistence(timeout: 10))
        attachScreenshot(app, name: "ipad-live-03-portrait-popover-light")

        // Dismiss popover, rotate back to Landscape, and test Focus Mode + Paging.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.85)).tap()
        XCTAssertTrue(app.buttons["forum-overview-forum-link"].waitForNonExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.scrollViews["ipad-sidebar-subjects"].waitForExistence(timeout: 5))

        app.buttons["topic-header-focus-toggle"].firstMatch.tap()
        let focusBack = app.buttons["ipad-focus-back"].firstMatch
        XCTAssertTrue(focusBack.waitForExistence(timeout: 5))
        XCTAssertTrue(waniRow.waitForNonExistence(timeout: 5))
        attachScreenshot(app, name: "ipad-live-04-focused-reader-light")

        let nextButton = app.buttons["ipad-focus-next"].firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5))
        nextButton.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
        focusBack.tap()

        let arduinoRow = app.buttons["topic-961-103830"].firstMatch
        XCTAssertTrue(arduinoRow.waitForExistence(timeout: 5))
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: arduinoRow)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testPortraitOverlaySidebarDrawerSelectsSubject() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Requires iPad simulator")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait

        let app = XCUIApplication()
        app.launchEnvironment = [
            "FORUM_INDEX_UI_TESTING": "1",
            "FORUM_INDEX_UI_TEST_RESET_SUBJECTS": "1",
            "FORUM_INDEX_UI_TEST_PAGING": "1"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["topic-1-1"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.scrollViews["ipad-sidebar-subjects"].exists)

        app.buttons["ipad-sidebar-toggle"].firstMatch.tap()
        let sidebar = app.scrollViews["ipad-sidebar-subjects"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5))

        sidebar.buttons["AI"].firstMatch.tap()
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["topic-2-1"].firstMatch.waitForExistence(timeout: 10))
    }

    private func fixture(_ name: String, extension suffix: String) throws -> String {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: suffix,
                                                         subdirectory: "Fixtures/AppStore"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        Thread.sleep(forTimeInterval: 2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
