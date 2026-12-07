import XCTest

/// Explicitly opt in: these captures are local App Store assets, not regression tests.
final class MacAppStoreScreenshotTests: XCTestCase {
    @MainActor
    func testCaptureMacAppStoreScreenshots() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FORUM_INDEX_CAPTURE_SCREENSHOTS"] == "1")
        continueAfterFailure = false

        let feed = try fixture("Feed", extension: "json")
        let taxonomy = try fixture("Subjects", extension: "json")
        let markdown = try fixture("Reader", extension: "md")
        let forumDetail = try fixture("Forum", extension: "json")

        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-appearance-mode", appearance, "-reader-typography", "compact"]
            app.launchEnvironment = [
                "FORUM_INDEX_UI_TESTING": "1",
                "FORUM_INDEX_UI_TEST_MAC_APPSTORE_CAPTURE": "1",
                "FORUM_INDEX_UI_TEST_RESET_SUBJECTS": "1",
                "FORUM_INDEX_UI_TEST_RESET_BOOKMARKS": "1",
                "FORUM_INDEX_UI_TEST_RESET_OPENED_TOPICS": "1",
                "FORUM_INDEX_UI_TEST_RESET_TYPOGRAPHY": "1",
                "FORUM_INDEX_UI_TEST_FEED": feed,
                "FORUM_INDEX_UI_TEST_TAXONOMY": taxonomy,
                "FORUM_INDEX_UI_TEST_MARKDOWN": markdown,
                "FORUM_INDEX_UI_TEST_FORUM_DETAIL": forumDetail
            ]
            app.launch()
            app.activate()
            if app.windows.count == 0 {
                app.typeKey("n", modifierFlags: .command)
            }

            let first = app.buttons["topic-952-105238"].firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 20), app.debugDescription)

            let window = app.windows.firstMatch
            XCTAssertEqual(window.frame.width, 1440, accuracy: 1)
            XCTAssertEqual(window.frame.height, 900, accuracy: 1)

            // 1. Discover + Reader hero (3-column view with Markdown topic open).
            let wanikaniRow = app.buttons["topic-674-103187"].firstMatch
            XCTAssertTrue(wanikaniRow.waitForExistence(timeout: 5))
            wanikaniRow.click()
            let previewTitle = app.descendants(matching: .any)["topic-preview-title"].firstMatch
            XCTAssertTrue(previewTitle.waitForExistence(timeout: 15), app.debugDescription)
            Thread.sleep(forTimeInterval: 4)
            capture(window, "01-discover", appearance)

            // 2. Focused wide reading (sidebar hidden).
            app.buttons["Hide Sidebar"].firstMatch.click()
            XCTAssertTrue(app.buttons["Show Sidebar"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 2)
            capture(window, "02-reader", appearance)

            // 3. Community info popover (restore sidebar, bookmark topic, show forum overview).
            app.buttons["Show Sidebar"].firstMatch.click()
            XCTAssertTrue(app.scrollViews["mac-sidebar-subjects"].waitForExistence(timeout: 5))
            let bookmarkButton = app.buttons["topic-web-star"].firstMatch
            XCTAssertTrue(bookmarkButton.waitForExistence(timeout: 5))
            bookmarkButton.click()
            app.buttons["topic-header-forum-overview"].firstMatch.click()
            let forumLink = app.descendants(matching: .any)["forum-overview-forum-link"].firstMatch
            XCTAssertTrue(forumLink.waitForExistence(timeout: 10), app.debugDescription)
            Thread.sleep(forTimeInterval: 3)
            capture(window, "03-community", appearance)

            // 4. Bookmarks view + open bookmarked discussion.
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(forumLink.waitForNonExistence(timeout: 5))
            for identifier in ["topic-952-105238", "topic-961-103830", "topic-1131-103320", "topic-1133-103321", "topic-999-105303"] {
                let row = app.buttons[identifier].firstMatch
                if row.exists && row.isHittable {
                    row.rightClick()
                    let item = app.menuItems["Bookmark"].firstMatch
                    if item.waitForExistence(timeout: 5) {
                        item.click()
                    } else {
                        app.typeKey(.escape, modifierFlags: [])
                    }
                }
            }
            app.buttons["mac-sidebar-starred"].firstMatch.click()
            XCTAssertTrue(app.staticTexts["bookmark-tracking-note"].waitForExistence(timeout: 5))
            let savedWaniKani = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "How to stay consistent")).firstMatch
            XCTAssertTrue(savedWaniKani.waitForExistence(timeout: 5), app.debugDescription)
            savedWaniKani.click()
            XCTAssertTrue(previewTitle.waitForExistence(timeout: 15))
            Thread.sleep(forTimeInterval: 2)
            capture(window, "04-starred", appearance)

            // 5. Customize subjects popover.
            app.buttons["Trending"].firstMatch.click()
            XCTAssertTrue(wanikaniRow.waitForExistence(timeout: 10))
            wanikaniRow.click()
            XCTAssertTrue(previewTitle.waitForExistence(timeout: 15))
            app.buttons["Customize subjects"].firstMatch.click()
            XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "subject-toggle-")).firstMatch.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 2)
            capture(window, "05-subjects", appearance)

            app.terminate()
        }
    }

    private func fixture(_ name: String, extension suffix: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("ForumIndexAppUITests/Fixtures/AppStore")
            .appendingPathComponent("\(name).\(suffix)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @MainActor
    private func capture(_ window: XCUIElement, _ name: String, _ appearance: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "appstore-\(appearance)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
