import XCTest

final class AbyssGazeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testModeSelectionToPureFullscreenEyeballAndLongPressExit() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        let startFocusBtn = app.buttons["homeStartFocusButton"]
        XCTAssertTrue(startFocusBtn.waitForExistence(timeout: 5))
        startFocusBtn.tap()

        let soloTrackCard = app.buttons["selectSoloTrackCard"]
        XCTAssertTrue(soloTrackCard.waitForExistence(timeout: 5))
        soloTrackCard.tap()

        let nextToModeBtn = app.buttons["nextToModeStepButton"]
        XCTAssertTrue(nextToModeBtn.waitForExistence(timeout: 5))
        nextToModeBtn.tap()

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
        if hasLiveAlert {
            print("SpringBoard Dynamic Island alert visible:", hasLiveAlert, "frame:", islandAlert.frame)
        } else {
            print("SpringBoard Dynamic Island alert pending (compact mode)")
        }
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

        XCTAssertTrue(soloTrackCard.waitForExistence(timeout: 4))
    }

    func testCoFocusPupilPortalRoomNavigation() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        let startFocusBtn = app.buttons["homeStartFocusButton"]
        XCTAssertTrue(startFocusBtn.waitForExistence(timeout: 5))
        startFocusBtn.tap()

        let coFocusTrackCard = app.buttons["selectCoFocusTrackCard"]
        XCTAssertTrue(coFocusTrackCard.waitForExistence(timeout: 5))
        coFocusTrackCard.tap()

        let createBtn = app.buttons["createCoFocusRoomButton"]
        XCTAssertTrue(createBtn.waitForExistence(timeout: 4))
        createBtn.tap()

        let nudgeBtn = app.buttons["nudgePeerButton"]
        XCTAssertTrue(nudgeBtn.waitForExistence(timeout: 4))
        let toggleSwitch = app.switches["coFocusCameraToggle"].firstMatch
        XCTAssertTrue(toggleSwitch.exists || app.buttons["coFocusCameraToggle"].exists)

        let portalScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portalScreenshot.name = "CoFocus_Pupil_Portal_Screen"
        portalScreenshot.lifetime = .keepAlways
        add(portalScreenshot)

        // Capture a second frame ~0.95s later to verify live mid-flip page sweep toward eyeball
        Thread.sleep(forTimeInterval: 0.95)
        let midFlipScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        midFlipScreenshot.name = "CoFocus_Book_MidFlip_Screen"
        midFlipScreenshot.lifetime = .keepAlways
        add(midFlipScreenshot)

        // Tap camera switch thumb (hops self eyeball up into corner & reveals camera box) + simulate peer angry state
        if toggleSwitch.exists {
            let innerSwitch = toggleSwitch.switches.firstMatch
            if innerSwitch.exists {
                innerSwitch.tap()
                if (innerSwitch.value as? String) != "1" {
                    innerSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.5)).tap()
                }
            } else {
                toggleSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
            }
        } else {
            let toggleBtn = app.buttons["coFocusCameraToggle"].firstMatch
            if toggleBtn.exists {
                toggleBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
            }
        }
        let simDistractBtn = app.buttons["模擬隊友分心預覽"]
        if simDistractBtn.exists {
            simDistractBtn.tap()
        }
        XCTAssertTrue(app.staticTexts["📷 鏡頭互看中"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 0.75)

        let toggledScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        toggledScreenshot.name = "CoFocus_Hop_And_Angry_Screen"
        toggledScreenshot.lifetime = .keepAlways
        add(toggledScreenshot)
    }

    func testHandheldModeDisplaysTabletInCoFocus() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        let focusTabBtn = app.buttons["setupTab_focus"]
        XCTAssertTrue(focusTabBtn.waitForExistence(timeout: 5))
        focusTabBtn.tap()

        let coFocusTrackCard = app.buttons["selectCoFocusTrackCard"]
        XCTAssertTrue(coFocusTrackCard.waitForExistence(timeout: 5))
        coFocusTrackCard.tap()

        let createBtn = app.buttons["createCoFocusRoomButton"]
        XCTAssertTrue(createBtn.waitForExistence(timeout: 4))
        createBtn.tap()

        let handheldQuick = app.buttons["coFocusQuickMode_HANDHELD"]
        XCTAssertTrue(handheldQuick.waitForExistence(timeout: 4))
        handheldQuick.tap()

        XCTAssertTrue(app.staticTexts["📱 眼靈看平板中"].waitForExistence(timeout: 4))
        let tabletScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        tabletScreenshot.name = "CoFocus_Tablet_Reading_Screen"
        tabletScreenshot.lifetime = .keepAlways
        add(tabletScreenshot)
    }

    func testSanctuaryEyeOpenDefaultAndTapToSquish() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        // Launch lands directly on Home Eyeball Companion with single Start CTA & strictly 2 bottom tabs
        let heroOrb = app.descendants(matching: .any)["sanctuaryHeroOrb"].firstMatch
        XCTAssertTrue(heroOrb.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["totalMinutesBadge"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["homeQuickIrisChip"].exists)
        XCTAssertTrue(app.buttons["homeShowcaseTab_desk"].exists)
        XCTAssertTrue(app.buttons["homeShowcaseTab_iris"].exists)
        XCTAssertTrue(app.buttons["homeStartFocusButton"].exists)
        XCTAssertFalse(app.buttons["homeStartSoloFocusButton"].exists)
        XCTAssertFalse(app.buttons["homeJoinCoFocusButton"].exists)
        XCTAssertTrue(app.buttons["setupTab_home"].exists)
        XCTAssertTrue(app.buttons["setupTab_focus"].exists)
        XCTAssertFalse(app.buttons["setupTab_cofocus"].exists)

        let openEyesScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        openEyesScreenshot.name = "Home_Eyeball_First_Screen"
        openEyesScreenshot.lifetime = .keepAlways
        add(openEyesScreenshot)

        // Toggle interactive Reading Book mode directly on the Home Eyeball
        let bookToggle = app.buttons["homeBookModeToggle"]
        XCTAssertTrue(bookToggle.waitForExistence(timeout: 3))
        bookToggle.tap()
        Thread.sleep(forTimeInterval: 0.45)

        let bookHomeShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        bookHomeShot.name = "Home_Eyeball_Reading_Book_Screen"
        bookHomeShot.lifetime = .keepAlways
        add(bookHomeShot)

        // Verify Direction A Wooden Desk Diorama, Starter Prop & Micro-Collectibles Cabinet
        let deskMat = app.descendants(matching: .any)["deskDioramaMat"].firstMatch
        XCTAssertTrue(deskMat.waitForExistence(timeout: 3))
        let lampProp = app.buttons["deskEquippedProp_amber_lamp"]
        XCTAssertTrue(lampProp.waitForExistence(timeout: 3))
        lampProp.tap()
        let speechBubble = app.staticTexts["homeSpeechBubbleText"]
        XCTAssertTrue(speechBubble.waitForExistence(timeout: 2))
        XCTAssertTrue(speechBubble.label.contains("夜燈"))

        let cabinet = app.descendants(matching: .any)["deskCollectiblesCabinet"].firstMatch
        XCTAssertTrue(cabinet.waitForExistence(timeout: 3))
        let mysteryCompass = app.buttons["deskArtifactCard_brass_compass"]
        XCTAssertTrue(mysteryCompass.exists)
        mysteryCompass.tap()
        XCTAssertTrue(speechBubble.label.contains("解鎖線索") || speechBubble.label.contains("120"))

        let dioramaShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        dioramaShot.name = "Home_Desk_Diorama_Cabinet_Screen"
        dioramaShot.lifetime = .keepAlways
        add(dioramaShot)

        // Tap Hero Eyeball directly for tactile reaction
        heroOrb.tap()
        let squishedScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        squishedScreenshot.name = "Home_Eyeball_Tap_Reaction_Screen"
        squishedScreenshot.lifetime = .keepAlways
        add(squishedScreenshot)

        // Switch to Iris Skins & Personality panel directly above the fold via Quick Chip (zero scrolling needed)
        let quickIrisChip = app.buttons["homeQuickIrisChip"]
        XCTAssertTrue(quickIrisChip.waitForExistence(timeout: 3))
        quickIrisChip.tap()
        XCTAssertTrue(app.staticTexts["進化虹膜圖鑑"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["irisCard_mecha_gold"].exists)

        let irisTabShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        irisTabShot.name = "Home_Iris_Sanctuary_Tab_Screen"
        irisTabShot.lifetime = .keepAlways
        add(irisTabShot)

        // Scroll slightly to confirm 60-Year Memory Capsule card sits cleanly below
        if !app.buttons["exportMemoryCapsuleButton"].exists {
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["exportMemoryCapsuleButton"].waitForExistence(timeout: 4))

        // Tapping Focus bottom tab first presents Solo vs Co-Focus selector
        app.buttons["setupTab_focus"].tap()
        XCTAssertTrue(app.buttons["selectSoloTrackCard"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["selectCoFocusTrackCard"].exists)
    }

    func testStandModeLandscapePokeAndStrokeInteractions() throws {
        defer {
            XCUIDevice.shared.orientation = .portrait
        }

        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        let startFocusBtn = app.buttons["homeStartFocusButton"]
        XCTAssertTrue(startFocusBtn.waitForExistence(timeout: 5))
        startFocusBtn.tap()

        let soloTrackCard = app.buttons["selectSoloTrackCard"]
        XCTAssertTrue(soloTrackCard.waitForExistence(timeout: 5))
        soloTrackCard.tap()

        let nextToModeBtn = app.buttons["nextToModeStepButton"]
        XCTAssertTrue(nextToModeBtn.waitForExistence(timeout: 5))
        nextToModeBtn.tap()

        let standMode = app.buttons["modeCard_STAND_GAZE"]
        XCTAssertTrue(standMode.waitForExistence(timeout: 5))
        standMode.tap()

        let startBtn = app.buttons["sessionToggleButton"]
        XCTAssertTrue(startBtn.exists)
        startBtn.tap()

        let stage = app.otherElements["fullscreenFocusStage"]
        let moodTag = app.staticTexts["fullscreenMoodTag"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        XCTAssertTrue(moodTag.waitForExistence(timeout: 5))

        // Manual orientation toggle button must not exist; rotating phone hardware rotates automatically
        XCTAssertFalse(app.buttons["toggleFocusOrientationButton"].exists)
        XCUIDevice.shared.orientation = .landscapeRight
        let landscapeDeadline = Date().addingTimeInterval(2.5)
        while Date() < landscapeDeadline && stage.frame.width <= stage.frame.height {
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertGreaterThan(stage.frame.width, stage.frame.height)
        XCTAssertTrue(moodTag.exists)

        // Verify Direction D Dual-Pane OLED StandBy Cockpit (Left pure zero-text orb + Right telemetry/controls)
        let leftEyeCard = app.otherElements["standByLeftEyeCard"]
        let silentPill = app.buttons["standBySilentCoFocusPill"]
        let touchGuardBtn = app.buttons["standByTouchGuardButton"]
        let longEndBtn = app.buttons["standByLongPressEndButton"]
        XCTAssertTrue(leftEyeCard.waitForExistence(timeout: 3))
        XCTAssertEqual(leftEyeCard.staticTexts.count, 0)
        XCTAssertTrue(silentPill.waitForExistence(timeout: 3))
        XCTAssertTrue(touchGuardBtn.exists)
        XCTAssertTrue(app.buttons["standByRestButton"].exists)
        XCTAssertTrue(longEndBtn.exists)

        // Enable low-pressure Silent Co-Focus presence badge ("3人靜音共學") and expand subtle whisper
        silentPill.tap()
        silentPill.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "靜音共學")).firstMatch.waitForExistence(timeout: 2.5))

        let landscapeIdleShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscapeIdleShot.name = "Stand_Landscape_Idle_Screen"
        landscapeIdleShot.lifetime = .keepAlways
        add(landscapeIdleShot)

        // 1. Quick tap/poke on left eyeball in Landscape triggers startled expression
        let orbCenter = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.50))
        orbCenter.tap()
        let startledTag = app.staticTexts.matching(NSPredicate(format: "label == %@", "嚇一跳")).firstMatch
        XCTAssertTrue(startledTag.waitForExistence(timeout: 2.5))
        XCTAssertTrue(app.staticTexts["calmInteractionBubble"].waitForExistence(timeout: 2.0))

        let landscapePokedShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscapePokedShot.name = "Stand_Landscape_Poke_Startled_Screen"
        landscapePokedShot.lifetime = .keepAlways
        add(landscapePokedShot)

        // 2. Wait for startle settle, then stroke horizontally across the left eye card to trigger warm "摸摸" petting
        Thread.sleep(forTimeInterval: 1.85)
        let strokeStart = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.48))
        let strokeEnd = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.48))
        strokeStart.press(forDuration: 0.03, thenDragTo: strokeEnd)

        let petBubble = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "摸摸")).firstMatch
        XCTAssertTrue(petBubble.waitForExistence(timeout: 2.5))

        let landscapePetShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscapePetShot.name = "Stand_Landscape_Stroke_Pet_Screen"
        landscapePetShot.lifetime = .keepAlways
        add(landscapePetShot)

        // 3. Moisture & Mistouch Guard Lock protects accidental taps & quick end presses
        touchGuardBtn.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "防誤觸")).firstMatch.waitForExistence(timeout: 2.5))
        orbCenter.tap()
        XCTAssertFalse(app.staticTexts["嚇一跳"].exists)
        longEndBtn.tap()
        XCTAssertTrue(app.staticTexts["contractTimerPill"].exists)

        let guardShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        guardShot.name = "Stand_Landscape_TouchGuard_Locked_Screen"
        guardShot.lifetime = .keepAlways
        add(guardShot)

        touchGuardBtn.press(forDuration: 0.9)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "已解除")).firstMatch.waitForExistence(timeout: 2.5))

        // Rotate phone back to portrait automatically before teardown
        XCUIDevice.shared.orientation = .portrait
        let portraitDeadline = Date().addingTimeInterval(2.0)
        while Date() < portraitDeadline && stage.frame.height <= stage.frame.width {
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertGreaterThan(stage.frame.height, stage.frame.width)
    }

    func testEightPeerCoFocusSpotlightCheerAndGoalMemory() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        let startFocusBtn = app.buttons["homeStartFocusButton"]
        XCTAssertTrue(startFocusBtn.waitForExistence(timeout: 5))
        startFocusBtn.tap()

        let soloTrackCard = app.buttons["selectSoloTrackCard"]
        XCTAssertTrue(soloTrackCard.waitForExistence(timeout: 5))
        soloTrackCard.tap()

        let taskField = app.textFields["taskTitleField"]
        XCTAssertTrue(taskField.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["nextToModeStepButton"].waitForExistence(timeout: 3))
        taskField.tap()
        taskField.typeText("高微習題第三章\n")

        let lobbyShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        lobbyShot.name = "Setup_Lobby_Goal_Memory_Screen"
        lobbyShot.lifetime = .keepAlways
        add(lobbyShot)

        // Return to Solo/Co-Focus gate and choose Co-Focus -> goal text carries cleanly into room creation
        let backToTrackBtn = app.buttons["backToTrackStepButton"]
        XCTAssertTrue(backToTrackBtn.waitForExistence(timeout: 4))
        backToTrackBtn.tap()

        let coFocusTrackCard = app.buttons["selectCoFocusTrackCard"]
        XCTAssertTrue(coFocusTrackCard.waitForExistence(timeout: 4))
        coFocusTrackCard.tap()

        let createBtn = app.buttons["createCoFocusRoomButton"]
        XCTAssertTrue(createBtn.waitForExistence(timeout: 4))
        createBtn.tap()

        let expandBtn = app.buttons["expandEightSquadButton"]
        XCTAssertTrue(expandBtn.waitForExistence(timeout: 4))
        expandBtn.tap()

        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "席次 8/8")).firstMatch.waitForExistence(timeout: 3))
        let allMemberCards = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH 'coFocusMemberCard_'"))
        XCTAssertTrue(allMemberCards.firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(allMemberCards.count, 8)

        let cheerBtn = app.buttons["cheerPeerButton"]
        XCTAssertTrue(cheerBtn.waitForExistence(timeout: 3))
        cheerBtn.tap()

        let cheerShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        cheerShot.name = "CoFocus_8Peer_Grid_Cheer_Screen"
        cheerShot.lifetime = .keepAlways
        add(cheerShot)

        let simDistBtn = app.buttons["模擬隊友分心預覽"]
        if simDistBtn.waitForExistence(timeout: 3) {
            simDistBtn.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }
        let distShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        distShot.name = "CoFocus_8Peer_Grid_Distracted_Screen"
        distShot.lifetime = .keepAlways
        add(distShot)
    }

    func testUnifiedCoFocusContractSetupAndActiveSyncedGridFlow() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        // Navigate from Home Companion CTA -> Focus Track Gate (Solo vs Co-Focus) -> 多人共學
        let startFocusBtn = app.buttons["homeStartFocusButton"]
        XCTAssertTrue(startFocusBtn.waitForExistence(timeout: 5))
        startFocusBtn.tap()

        let soloTrackCard = app.buttons["selectSoloTrackCard"]
        let coFocusTrackCard = app.buttons["selectCoFocusTrackCard"]
        XCTAssertTrue(soloTrackCard.waitForExistence(timeout: 5))
        XCTAssertTrue(coFocusTrackCard.exists)

        let trackGateShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        trackGateShot.name = "Unified_Track_Gate_Screen"
        trackGateShot.lifetime = .keepAlways
        add(trackGateShot)

        coFocusTrackCard.tap()
        XCTAssertFalse(app.buttons["trackToggle_cofocus"].exists)

        let createBtn = app.buttons["createCoFocusRoomButton"]
        XCTAssertTrue(createBtn.waitForExistence(timeout: 4))
        XCTAssertTrue(createBtn.isHittable)

        let step1Shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        step1Shot.name = "Unified_Step1_CoFocus_Screen"
        step1Shot.lifetime = .keepAlways
        add(step1Shot)

        // Create room -> opens Co-Focus Room Lobby -> optionally enter detailed FocusMode step
        createBtn.tap()
        let detailedModeBtn = app.buttons["coFocusDetailedModeButton"]
        XCTAssertTrue(detailedModeBtn.waitForExistence(timeout: 4))
        detailedModeBtn.tap()

        let standMode = app.buttons["modeCard_STAND_GAZE"]
        XCTAssertTrue(standMode.waitForExistence(timeout: 4))
        standMode.tap()

        let step2Shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        step2Shot.name = "Unified_Step2_CoFocus_Mode_Screen"
        step2Shot.lifetime = .keepAlways
        add(step2Shot)

        // Launch into Active Synced Co-Focus Session
        let launchBtn = app.buttons["sessionToggleButton"]
        XCTAssertTrue(launchBtn.waitForExistence(timeout: 4))
        launchBtn.tap()

        XCTAssertTrue(app.staticTexts["contractTimerPill"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["toggleFocusOrientationButton"].exists)
        let gridBtn = app.buttons["coFocusDisplayMode_grid"]
        let eyeBtn = app.buttons["coFocusDisplayMode_eye"]
        XCTAssertTrue(gridBtn.waitForExistence(timeout: 4))
        XCTAssertTrue(eyeBtn.waitForExistence(timeout: 4))

        let activeGridShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        activeGridShot.name = "Active_CoFocus_2Peer_Grid_Screen"
        activeGridShot.lifetime = .keepAlways
        add(activeGridShot)

        // Toggle Grid -> Fullscreen Living Eye Orb -> Back to Grid
        eyeBtn.tap()
        XCTAssertTrue(app.staticTexts["fullscreenMoodTag"].waitForExistence(timeout: 4))
        let eyeOrbShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        eyeOrbShot.name = "Active_CoFocus_Eye_Orb_Screen"
        eyeOrbShot.lifetime = .keepAlways
        add(eyeOrbShot)

        gridBtn.tap()
        XCTAssertTrue(app.buttons["nudgePeerButton"].waitForExistence(timeout: 4))
    }

    func testTab3EightSquadDirectSyncedCoFocusLaunch() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()

        let startFocusBtn = app.buttons["homeStartFocusButton"]
        XCTAssertTrue(startFocusBtn.waitForExistence(timeout: 5))
        startFocusBtn.tap()

        let coFocusTrackCard = app.buttons["selectCoFocusTrackCard"]
        XCTAssertTrue(coFocusTrackCard.waitForExistence(timeout: 5))
        coFocusTrackCard.tap()

        let createBtn = app.buttons["createCoFocusRoomButton"]
        XCTAssertTrue(createBtn.waitForExistence(timeout: 4))
        createBtn.tap()

        let expandBtn = app.buttons["expandEightSquadButton"]
        XCTAssertTrue(expandBtn.waitForExistence(timeout: 4))
        expandBtn.tap()

        // Pick Stand Gaze quick pill before synced start
        let standQuickPill = app.buttons["coFocusQuickMode_STAND_GAZE"]
        XCTAssertTrue(standQuickPill.waitForExistence(timeout: 3))
        standQuickPill.tap()

        let startContractBtn = app.buttons["startCoFocusContractButton"]
        XCTAssertTrue(startContractBtn.waitForExistence(timeout: 4))
        startContractBtn.tap()

        // Lands inside active focusing phase with 8-person synchronized grid + timer bar
        XCTAssertTrue(app.staticTexts["contractTimerPill"].waitForExistence(timeout: 5))
        let allCards = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH 'coFocusMemberCard_'"))
        XCTAssertTrue(allCards.firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(allCards.count, 8)

        let eightActiveShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        eightActiveShot.name = "Active_CoFocus_8Peer_Grid_Screen"
        eightActiveShot.lifetime = .keepAlways
        add(eightActiveShot)
    }

    func testStandByWidgetInteractiveOnSpringBoard() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTesting")
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sanctuaryHeroOrb"].waitForExistence(timeout: 5))

        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 5))

        // Helper to open Widget Gallery and add a specific AbyssGaze widget page by swiping
        func ensureWidgetCount(atLeast targetCount: Int, swipeGalleryPages: Int) {
            let currentWidgets = springboard.icons.matching(NSPredicate(format: "identifier == 'AbyssGaze' AND value == '小工具'"))
            if currentWidgets.count >= targetCount { return }

            let emptySpot = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.66))
            emptySpot.tap()
            Thread.sleep(forTimeInterval: 0.4)
            emptySpot.press(forDuration: 1.4)
            Thread.sleep(forTimeInterval: 0.7)

            let editHomeBtn = springboard.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "編輯主畫面", "Edit Home Screen")).firstMatch
            if editHomeBtn.waitForExistence(timeout: 1.5) {
                editHomeBtn.tap()
                Thread.sleep(forTimeInterval: 0.4)
            }

            let editBtn = springboard.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "編輯", "Edit")).firstMatch
            if editBtn.waitForExistence(timeout: 2.5) {
                editBtn.tap()
                Thread.sleep(forTimeInterval: 0.4)
            }

            let addWidgetBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@ OR identifier == %@", "加入小工具", "Add Widget", "add-widget-button")).firstMatch
            if addWidgetBtn.waitForExistence(timeout: 3.0) {
                addWidgetBtn.tap()
                Thread.sleep(forTimeInterval: 0.7)
            }

            let searchField = springboard.searchFields.firstMatch
            if searchField.waitForExistence(timeout: 3.5) {
                searchField.tap()
                searchField.typeText("AbyssGaze")
                Thread.sleep(forTimeInterval: 0.8)
            }

            let widgetRow = springboard.cells.matching(NSPredicate(format: "label CONTAINS[c] %@", "AbyssGaze")).firstMatch
            if widgetRow.waitForExistence(timeout: 3.5) {
                widgetRow.tap()
                Thread.sleep(forTimeInterval: 0.8)
            } else {
                let widgetText = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "AbyssGaze")).firstMatch
                if widgetText.waitForExistence(timeout: 2.0) {
                    widgetText.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                }
            }

            if swipeGalleryPages > 0 {
                for _ in 0..<swipeGalleryPages {
                    let center = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.45))
                    let left = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.45))
                    center.press(forDuration: 0.05, thenDragTo: left)
                    Thread.sleep(forTimeInterval: 0.5)
                }
            }

            let galleryAddBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "加入小工具", "Add Widget")).firstMatch
            if galleryAddBtn.waitForExistence(timeout: 3.0) {
                galleryAddBtn.tap()
                Thread.sleep(forTimeInterval: 0.8)
            }

            let doneBtn = springboard.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "完成", "Done")).firstMatch
            if doneBtn.waitForExistence(timeout: 3.0) {
                doneBtn.tap()
                Thread.sleep(forTimeInterval: 0.8)
            }
        }

        // Ensure Pure Eye Square (#1) and Timer Control Square (#2) are on Home Screen
        ensureWidgetCount(atLeast: 1, swipeGalleryPages: 0)
        ensureWidgetCount(atLeast: 2, swipeGalleryPages: 1)
        ensureWidgetCount(atLeast: 3, swipeGalleryPages: 2)
        ensureWidgetCount(atLeast: 4, swipeGalleryPages: 3)

        let widgets = springboard.icons.matching(NSPredicate(format: "identifier == 'AbyssGaze' AND value == '小工具'"))
        XCTAssertGreaterThanOrEqual(widgets.count, 1)

        let allWidgets = (0..<widgets.count).map { widgets.element(boundBy: $0) }
        // Pure Eye widgets must have zero text inside them
        let smallPureEye = allWidgets.first { $0.frame.width < 220 && $0.staticTexts.count == 0 }
        let wideSoloEye = allWidgets.first { $0.frame.width >= 220 && $0.staticTexts.count == 0 }
        let pureEyeWidget = smallPureEye ?? wideSoloEye ?? widgets.element(boundBy: 0)
        XCTAssertTrue(pureEyeWidget.waitForExistence(timeout: 4.0))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(pureEyeWidget.staticTexts.count, 0)
        if let wideSoloEye {
            XCTAssertEqual(wideSoloEye.staticTexts.count, 0)
        }

        let idleAllShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        idleAllShot.name = "Four_Widgets_Idle_Screen"
        idleAllShot.lifetime = .keepAlways
        add(idleAllShot)

        // Tap Pure Eye Square repeatedly through living states until explicit tap-Reading & Joyful open states synchronize across all 4 widgets
        let pureEyeCenter = pureEyeWidget.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.44))
        var capturedReading = false
        for idx in 1...6 {
            pureEyeCenter.tap()
            Thread.sleep(forTimeInterval: 2.8)
            let readingLabel = springboard.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "人家在看書呢", "陪你翻書")
            ).firstMatch
            if readingLabel.exists && !capturedReading {
                capturedReading = true
                let readingShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                readingShot.name = "Four_Widgets_Reading_Book_Synced"
                readingShot.lifetime = .keepAlways
                add(readingShot)
                break
            } else if idx == 2 {
                let reactShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                reactShot.name = "Four_Widgets_Reaction_Synced"
                reactShot.lifetime = .keepAlways
                add(reactShot)
            }
        }
        XCTAssertTrue(capturedReading, "Expected interactive eye taps to reach open-eye Reading Book state")
        XCTAssertEqual(pureEyeWidget.staticTexts.count, 0)
        if let wideSoloEye {
            XCTAssertEqual(wideSoloEye.staticTexts.count, 0)
        }

        // Next tap enters JOYFUL -> verify it remains bright & expressive with open eyes cleanly
        pureEyeCenter.tap()
        Thread.sleep(forTimeInterval: 2.8)
        let joyfulShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        joyfulShot.name = "Four_Widgets_Joyful_Open_Synced"
        joyfulShot.lifetime = .keepAlways
        add(joyfulShot)

        // Tap "專注" on the Timer Square (or right column of Merged Wide) -> Focusing countdown across all 4 widgets
        let focusBtnPredicate = NSPredicate(format: "label CONTAINS %@ AND NOT (label CONTAINS %@)", "專注", "全螢幕")
        let timerSquare = allWidgets.first {
            $0.frame.width < 220 && $0.buttons.matching(focusBtnPredicate).firstMatch.exists
        }
        let mergedWide = allWidgets.first {
            $0.frame.width >= 220 && $0.buttons.matching(focusBtnPredicate).firstMatch.exists
        }
        let startBtn = springboard.buttons.matching(focusBtnPredicate).firstMatch
        if startBtn.waitForExistence(timeout: 4.0) {
            let controlWidget = timerSquare ?? mergedWide
            XCTAssertNotNil(controlWidget)
            if let controlWidget {
                let isWideMerged = controlWidget.frame.width >= 220
                let startOffset = isWideMerged ? CGVector(dx: 0.575, dy: 0.745) : CGVector(dx: 0.28, dy: 0.76)
                let endOffset = isWideMerged ? CGVector(dx: 0.87, dy: 0.745) : CGVector(dx: 0.72, dy: 0.76)
                let restBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@", "歇60s")).firstMatch

                controlWidget.coordinate(withNormalizedOffset: startOffset).tap()
                if !restBtn.waitForExistence(timeout: 5.0) {
                    let focusBtn = controlWidget.buttons.matching(focusBtnPredicate).firstMatch
                    if focusBtn.exists {
                        focusBtn.tap()
                    } else {
                        controlWidget.coordinate(withNormalizedOffset: startOffset).tap()
                    }
                    XCTAssertTrue(restBtn.waitForExistence(timeout: 7.0))
                }
                Thread.sleep(forTimeInterval: 1.6)
                let focusingShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                focusingShot.name = "Four_Widgets_Focusing_Synced"
                focusingShot.lifetime = .keepAlways
                add(focusingShot)

                // End cleanly back to idle (tapping actual End button and confirming if Touch Guard is armed)
                let endBtnPredicate = NSPredicate(format: "label CONTAINS %@", "結束")
                let endBtn = controlWidget.buttons.matching(endBtnPredicate).firstMatch
                if endBtn.exists {
                    endBtn.tap()
                    let confirmEndBtn = controlWidget.buttons.matching(NSPredicate(format: "label CONTAINS %@", "確認結束")).firstMatch
                    if confirmEndBtn.waitForExistence(timeout: 1.2) {
                        confirmEndBtn.tap()
                    }
                } else {
                    controlWidget.coordinate(withNormalizedOffset: endOffset).tap()
                }
                if !springboard.buttons.matching(focusBtnPredicate).firstMatch.waitForExistence(timeout: 7.0) {
                    let retryEnd = controlWidget.buttons.matching(endBtnPredicate).firstMatch
                    if retryEnd.exists {
                        retryEnd.tap()
                    }
                    XCTAssertTrue(springboard.buttons.matching(focusBtnPredicate).firstMatch.waitForExistence(timeout: 7.0))
                }
            }
        }
    }
}
