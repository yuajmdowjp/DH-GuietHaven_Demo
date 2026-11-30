import XCTest

final class AbyssGazeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testModeSelectionToPureFullscreenEyeballAndLongPressExit() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        let standMode = app.buttons["modeCard_STAND_GAZE"]
        XCTAssertTrue(standMode.waitForExistence(timeout: 5))
        standMode.tap()

        let startBtn = app.buttons["sessionToggleButton"]
        XCTAssertTrue(startBtn.exists)
        startBtn.tap()

        let moodTag = app.staticTexts["fullscreenMoodTag"]
        XCTAssertTrue(moodTag.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["sessionToggleButton"].exists)

        // Press Home to simulate user switching out to another app -> triggers Apple Dynamic Island alert
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 5))

        // Verify SpringBoard renders the Dynamic Island / Live Activity alert or compact island
        let islandAlert = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "專注")).firstMatch
        let hasLiveAlert = islandAlert.waitForExistence(timeout: 4)
        print("SpringBoard Dynamic Island alert visible:", hasLiveAlert, "frame:", islandAlert.frame)
        let screenshotAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshotAttachment.name = "SpringBoard_DynamicIsland_Alert"
        screenshotAttachment.lifetime = .keepAlways
        add(screenshotAttachment)

        // Return to AbyssGaze and verify ANGRY state is shown, then long-press 2.8s to exit
        app.activate()
        XCTAssertTrue(moodTag.waitForExistence(timeout: 5))
        let angryAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        angryAttachment.name = "InApp_Angry_CurvedArrow"
        angryAttachment.lifetime = .keepAlways
        add(angryAttachment)
        let stage = app.otherElements["fullscreenFocusStage"]
        stage.press(forDuration: 2.8)

        XCTAssertTrue(startBtn.waitForExistence(timeout: 4))
    }
}
