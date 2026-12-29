import XCTest

final class PlaybackTests: XCTestCase {
    @MainActor
    func testImportPlaybackAndPersistence() {
        let app = XCUIApplication()
        app.launchEnvironment["PIXELPLAYER_TEST_LIBRARY"] = UUID().uuidString
        app.launchArguments = ["--seed-playback-test"]
        app.launch()

        let trackA = app.buttons.matching(identifier: "songRow")
            .matching(NSPredicate(format: "label CONTAINS %@", "Playback Check A")).firstMatch
        XCTAssertTrue(trackA.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "songRow").count, 2)
        trackA.tap()
        let transport = app.buttons["miniPlayback"]
        XCTAssertTrue(transport.waitForExistence(timeout: 5))
        XCTAssertEqual(transport.label, "Pause")
        transport.tap()
        XCTAssertEqual(transport.label, "Play")
        transport.tap()
        XCTAssertEqual(transport.label, "Pause")

        let libraryAttachment = XCTAttachment(screenshot: app.screenshot())
        libraryAttachment.name = "iOS 27 Library"
        libraryAttachment.lifetime = .keepAlways
        add(libraryAttachment)

        app.buttons["Now playing, Playback Check A"].tap()
        XCTAssertTrue(app.staticTexts["Now Playing"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["Playback position"].exists)
        app.buttons["Next track"].tap()
        XCTAssertTrue(app.staticTexts["Playback Check B"].exists)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "iOS 27 Now Playing"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(trackA.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "songRow").count, 2)
    }

    @MainActor
    func testEmptyLibraryOpensFilesPicker() {
        let app = XCUIApplication()
        app.launchEnvironment["PIXELPLAYER_TEST_LIBRARY"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.staticTexts["Your library is empty"].waitForExistence(timeout: 5))
        app.buttons["Import audio"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5) ||
                      app.navigationBars["Browse"].exists ||
                      app.navigationBars["Recents"].exists)
    }
}
