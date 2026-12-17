import XCTest
@testable import AbyssGaze

final class AbyssGazeTests: XCTestCase {

    func testFocusedGazeAndSteadyMotionMetrics() {
        let result = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 4.0,
            pitchDeg: -2.0,
            foregroundApp: nil,
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            gyroMagRadS: 0.2,
            tiltDeltaDeg: 2.0,
            faceDetected: true,
            accelDeltaG: 0.02,
            focusMode: .deskLock
        )
        XCTAssertEqual(result.gazeState, .focused)
        XCTAssertEqual(result.oppressionLevel, 0)
        XCTAssertGreaterThanOrEqual(result.focusScore, 90)
    }

    func testDeskLockCatchesGentlePickup() {
        let result = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 0.0,
            pitchDeg: 0.0,
            foregroundApp: nil,
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            gyroMagRadS: 0.3,
            tiltDeltaDeg: 10.5,
            faceDetected: true,
            accelDeltaG: 0.05,
            focusMode: .deskLock
        )
        XCTAssertEqual(result.gazeState, .distracted)
        XCTAssertEqual(result.oppressionLevel, 3)
    }

    func testDeskLockCatchesStraightLiftImpulse() {
        let result = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 0.0,
            pitchDeg: 0.0,
            foregroundApp: nil,
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            gyroMagRadS: 0.1,
            tiltDeltaDeg: 2.0,
            faceDetected: true,
            accelDeltaG: 0.32,
            focusMode: .deskLock
        )
        XCTAssertEqual(result.gazeState, .distracted)
        XCTAssertEqual(result.oppressionLevel, 3)
    }

    func testStandGazeAndHandheldIgnorePhoneMovementAndUseEdgeYOLOEyes() {
        // Violent handheld movement while eyes stay centered -> FOCUSED!
        let handheld = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 3.0,
            pitchDeg: -8.0,
            foregroundApp: nil,
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            gyroMagRadS: 4.5,
            tiltDeltaDeg: 42.0,
            faceDetected: true,
            accelDeltaG: 0.9,
            focusMode: .handheld,
            eyeCount: 2
        )
        XCTAssertEqual(handheld.gazeState, .focused)

        // Reading a physical book looking slightly down (-26 deg) in STAND_GAZE -> FOCUSED!
        let readingBook = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 2.0,
            pitchDeg: -26.0,
            foregroundApp: nil,
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            gyroMagRadS: 2.0,
            tiltDeltaDeg: 25.0,
            faceDetected: true,
            accelDeltaG: 0.5,
            focusMode: .standGaze,
            eyeCount: 2
        )
        XCTAssertEqual(readingBook.gazeState, .focused)

        // Looking away sideways (yaw 35 deg) -> DISTRACTED!
        let turnedAway = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 35.0,
            pitchDeg: -5.0,
            foregroundApp: nil,
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            faceDetected: true,
            focusMode: .standGaze,
            eyeCount: 1
        )
        XCTAssertEqual(turnedAway.gazeState, .distracted)
    }

    func testEdgeYOLOPoseKeypointDecoder() {
        // Centered symmetric face + 2 eyes -> FOCUSED range
        let centered = EdgeYOLOPoseDecoder.estimateFromKeypoints(
            nose: (160, 154, 0.9),
            leftEye: (140, 134, 0.9),
            rightEye: (180, 134, 0.9),
            leftEar: (120, 140, 0.8),
            rightEar: (200, 140, 0.8)
        )
        XCTAssertTrue(centered.faceDetected)
        XCTAssertEqual(centered.eyeCount, 2)
        XCTAssertLessThan(abs(centered.yawDeg), 10.0)

        // Side profile (only one eye/ear visible) -> high yaw
        let side = EdgeYOLOPoseDecoder.estimateFromKeypoints(
            nose: (190, 150, 0.8),
            leftEye: (165, 135, 0.7),
            rightEye: (0, 0, 0.05),
            leftEar: (135, 140, 0.7),
            rightEar: (0, 0, 0.02)
        )
        XCTAssertTrue(side.faceDetected)
        XCTAssertEqual(side.eyeCount, 1)
        XCTAssertGreaterThan(abs(side.yawDeg), 30.0)

        // Missing face keypoints -> faceDetected = false
        let missing = EdgeYOLOPoseDecoder.estimateFromKeypoints(
            nose: (0, 0, 0.1),
            leftEye: (0, 0, 0.1),
            rightEye: (0, 0, 0.1),
            leftEar: (0, 0, 0.1),
            rightEar: (0, 0, 0.1)
        )
        XCTAssertFalse(missing.faceDetected)
    }

    func testBlacklistedAppTriggersShield() {
        let result = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 0.0,
            pitchDeg: 0.0,
            foregroundApp: "com.burbn.instagram",
            blockedApps: LocalGazeEngine.defaultBlockedApps
        )
        XCTAssertEqual(result.gazeState, .distracted)
        XCTAssertEqual(result.focusScore, 15)
        XCTAssertEqual(result.oppressionLevel, 3)

        let cmd = LocalGazeEngine.buildInterventionCommand(
            platform: .ios,
            gazeState: result.gazeState,
            unlockSeconds: 5.0,
            reason: result.reason
        )
        XCTAssertEqual(cmd.action, "IOS_SCREEN_TIME_SHIELD")
        XCTAssertEqual(cmd.dynamicIslandStatus, "SHIELD_LOCKED")
        XCTAssertEqual(cmd.requiredGazeReturnSec, 5.0)
    }

    @MainActor
    func testViewModelModeFullscreenAndPickupLifecycle() async {
        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .deskLock
        await vm.startFocusFlow(skipCalibrationDelay: true)

        XCTAssertEqual(vm.phase, .focusing)
        XCTAssertTrue(vm.isSessionActive)
        XCTAssertEqual(vm.gazeState, .focused)

        await vm.ingestSensorSnapshot(
            yawDeg: 0,
            pitchDeg: 0,
            gyroMagRadS: 0.4,
            tiltDeltaDeg: 15.0,
            faceDetected: true,
            accelDeltaG: 0.1
        )
        XCTAssertEqual(vm.gazeState, .distracted)
        XCTAssertTrue(vm.isShieldLocked)
        XCTAssertEqual(vm.distractionCount, 1)

        vm.completeUnlock()
        XCTAssertFalse(vm.isShieldLocked)
        XCTAssertEqual(vm.gazeState, .focused)

        vm.endSession()
        XCTAssertEqual(vm.phase, .setup)
        XCTAssertFalse(vm.isSessionActive)
    }

    func testHandheldReadingWhitelistAndAppSwitchViolation() {
        let allowed = LocalGazeEngine.defaultReadingApps
        let ok = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 2,
            pitchDeg: -2,
            foregroundApp: "com.apple.iBooks",
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            focusMode: .handheld,
            allowedReadingApps: allowed
        )
        XCTAssertEqual(ok.gazeState, .focused)

        let blocked = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 2,
            pitchDeg: -2,
            foregroundApp: "com.burbn.instagram",
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            focusMode: .handheld,
            allowedReadingApps: allowed
        )
        XCTAssertEqual(blocked.gazeState, .distracted)

        let switched = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: 0,
            pitchDeg: 0,
            foregroundApp: "APP_SWITCHED_AWAY",
            blockedApps: LocalGazeEngine.defaultBlockedApps,
            focusMode: .deskLock
        )
        XCTAssertEqual(switched.gazeState, .distracted)
    }

    @MainActor
    func testEscalatingPenaltyAndCoolingRecoveryCurve() async {
        XCTAssertEqual(AbyssPenaltyPolicy.angerLevel(forDistractedElapsed: 2.0), 1)
        XCTAssertEqual(AbyssPenaltyPolicy.angerLevel(forDistractedElapsed: 7.0), 2)
        XCTAssertEqual(AbyssPenaltyPolicy.angerLevel(forDistractedElapsed: 11.0), 3)
        XCTAssertEqual(AbyssPenaltyPolicy.angerLevel(forDistractedElapsed: 15.0), 4)

        XCTAssertEqual(AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 1), 3.0)
        XCTAssertEqual(AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 4), 15.0)
        XCTAssertFalse(AbyssPenaltyPolicy.requiresPetting(forAngerLevel: 1))
        XCTAssertFalse(AbyssPenaltyPolicy.requiresPetting(forAngerLevel: 2))
        XCTAssertTrue(AbyssPenaltyPolicy.requiresPetting(forAngerLevel: 3))
        XCTAssertTrue(AbyssPenaltyPolicy.requiresPetting(forAngerLevel: 4))
        XCTAssertEqual(AbyssPenaltyPolicy.coolingAngerLevel(peakAnger: 4, recoveryProgress: 0.0), 4)
        XCTAssertEqual(AbyssPenaltyPolicy.coolingAngerLevel(peakAnger: 4, recoveryProgress: 0.35), 3)
        XCTAssertEqual(AbyssPenaltyPolicy.coolingAngerLevel(peakAnger: 4, recoveryProgress: 0.6), 2)
        XCTAssertEqual(AbyssPenaltyPolicy.coolingAngerLevel(peakAnger: 4, recoveryProgress: 0.9), 1)

        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .standGaze
        await vm.startFocusFlow(skipCalibrationDelay: true)

        await vm.ingestSensorSnapshot(
            yawDeg: 0,
            pitchDeg: 0,
            gyroMagRadS: 0,
            tiltDeltaDeg: 0,
            faceDetected: true,
            foregroundApp: "APP_SWITCHED_AWAY"
        )
        XCTAssertEqual(vm.peakAngerLevel, 1)
        XCTAssertEqual(vm.activeRequiredUnlockSeconds, 3.0)
        XCTAssertFalse(vm.requiresPettingToUnlock)
        XCTAssertTrue(vm.canAdvanceRecoveryNow())

        if let since = vm.distractedSince {
            vm.syncPenaltyFromDistractedElapsed(at: since.addingTimeInterval(15.0))
        }
        XCTAssertEqual(vm.peakAngerLevel, 4)
        XCTAssertEqual(vm.activeRequiredUnlockSeconds, 15.0)
        XCTAssertTrue(vm.requiresPettingToUnlock)
        // At Lv.3+, passive staring / flat desk MUST NOT advance recovery without petting!
        XCTAssertFalse(vm.canAdvanceRecoveryNow())

        // Stationary press / motionless hold (< 6pt delta) must NOT count as petting!
        XCTAssertFalse(vm.processPetTouchSample(location: CGPoint(x: 150, y: 300)))
        XCTAssertFalse(vm.processPetTouchSample(location: CGPoint(x: 151, y: 301)))
        XCTAssertFalse(vm.isPettingEye)
        XCTAssertFalse(vm.canAdvanceRecoveryNow())

        // Actual sliding stroke (>= 6pt delta) MUST trigger petting!
        XCTAssertTrue(vm.processPetTouchSample(location: CGPoint(x: 170, y: 304)))
        XCTAssertTrue(vm.isPettingEye)
        XCTAssertTrue(vm.canAdvanceRecoveryNow())
        vm.endEyeballPet()
        XCTAssertFalse(vm.isPettingEye)
        // Grace window stays active briefly across finger lifts between strokes
        XCTAssertTrue(vm.canAdvanceRecoveryNow())
        vm.endSession()
    }

    func testDynamicSpeechBubbleByAngerTimeAndRepeat() {
        let mildDay = AbyssDynamicCopy.speechBubble(trigger: .appSwitch, angerLevel: 1, distractionCount: 1, hourOfDay: 14)
        let night = AbyssDynamicCopy.speechBubble(trigger: .appSwitch, angerLevel: 1, distractionCount: 1, hourOfDay: 2)
        let repeatCatch = AbyssDynamicCopy.speechBubble(trigger: .appSwitch, angerLevel: 3, distractionCount: 3, hourOfDay: 14)
        let maxFury = AbyssDynamicCopy.speechBubble(trigger: .deskPickup, angerLevel: 4, distractionCount: 3, hourOfDay: 15)

        XCTAssertNotEqual(mildDay, night)
        XCTAssertTrue(repeatCatch.contains("3"))
        XCTAssertTrue(maxFury.contains("消氣"))
    }

    @MainActor
    func testP0ContractCompletionVictoryPettingAndPersistence() async {
        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .standGaze
        vm.targetMinutes = 25
        vm.taskTitle = "論文第二章"
        await vm.startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: 2)

        XCTAssertEqual(vm.phase, .focusing)
        XCTAssertEqual(vm.contractRemainingSeconds, 2)

        vm.tickContractOneSecond()
        XCTAssertEqual(vm.contractRemainingSeconds, 1)
        XCTAssertEqual(vm.phase, .focusing)

        vm.tickContractOneSecond()
        XCTAssertEqual(vm.phase, .victory)
        XCTAssertTrue(vm.isJoyful)
        XCTAssertFalse(vm.isSessionActive)
        XCTAssertEqual(vm.userProfile.streakDays, 1)
        XCTAssertEqual(vm.userProfile.totalFocusMinutes, 25)
        XCTAssertEqual(vm.victoryRecord?.completionStatus, "COMPLETED")
        XCTAssertEqual(vm.victoryRecord?.taskTitle, "論文第二章")

        // Positive reward petting increments bonus XP
        let x0 = CGPoint(x: 120, y: 200)
        XCTAssertFalse(vm.processVictoryPetTouchSample(location: x0))
        XCTAssertTrue(vm.processVictoryPetTouchSample(location: CGPoint(x: 150, y: 204)))
        XCTAssertEqual(vm.victoryPetBonusCount, 1)
        XCTAssertEqual(vm.victoryBonusXp, 5)

        // Reload new ViewModel with same defaults -> profile persisted
        let reloaded = AbyssGazeViewModel(profileDefaults: defaults)
        XCTAssertEqual(reloaded.userProfile.streakDays, 1)
        XCTAssertEqual(reloaded.userProfile.totalFocusMinutes, 25)
        XCTAssertEqual(reloaded.userProfile.sessionHistory.first?.taskTitle, "論文第二章")
    }

    @MainActor
    func testP0AbortedSessionDoesNotGrantStreakAndForgivenessPassWorks() async {
        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .deskLock
        vm.targetMinutes = 45
        await vm.startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: 100)

        await vm.ingestSensorSnapshot(
            yawDeg: 0,
            pitchDeg: 0,
            gyroMagRadS: 0.4,
            tiltDeltaDeg: 14.0,
            faceDetected: true,
            accelDeltaG: 0.1
        )
        XCTAssertTrue(vm.isShieldLocked)
        XCTAssertEqual(vm.userProfile.weeklyForgivenessPasses, 2)

        // Activate forgiveness pass -> consumes 1 pass, clears lock, prevents background catch
        XCTAssertTrue(vm.activateForgivenessPass())
        XCTAssertEqual(vm.userProfile.weeklyForgivenessPasses, 1)
        XCTAssertFalse(vm.isShieldLocked)
        XCTAssertTrue(vm.isForgivenessActive)

        vm.handleScenePhaseChange(.background)
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertFalse(vm.isShieldLocked)

        vm.handleScenePhaseChange(.active)
        vm.endForgivenessPass()
        vm.endSession(aborted: true)
        XCTAssertEqual(vm.userProfile.streakDays, 0)
        XCTAssertEqual(vm.userProfile.sessionHistory.first?.completionStatus, "ABORTED")

        // New ISO week replenishes weekly forgiveness passes back to 2
        let nextWeek = Date().addingTimeInterval(8 * 24 * 3600)
        let replenished = AbyssGazeSharedState.loadProfile(from: defaults, now: nextWeek)
        XCTAssertEqual(replenished.weeklyForgivenessPasses, 2)
    }

    @MainActor
    func testBlinkBreakSafetyValvePausesGazeChecks() async {
        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .standGaze
        await vm.startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: 100)
        XCTAssertTrue(vm.canUseBlinkBreak)

        vm.startBlinkBreak()
        XCTAssertTrue(vm.isBlinkResting)
        XCTAssertEqual(vm.blinkRestRemainingSec, 60)

        // Looking away during blink break must NOT trigger distraction
        await vm.ingestSensorSnapshot(yawDeg: 45, pitchDeg: -40, gyroMagRadS: 0, tiltDeltaDeg: 0, faceDetected: false)
        XCTAssertFalse(vm.isShieldLocked)

        // Contract timer ticks down blink rest instead of draining focus contract
        vm.tickContractOneSecond()
        XCTAssertEqual(vm.blinkRestRemainingSec, 59)
        XCTAssertEqual(vm.contractRemainingSeconds, 100)

        vm.endBlinkBreak()
        XCTAssertFalse(vm.isBlinkResting)
        vm.endSession()
    }

    @MainActor
    func testIrisSanctuaryUnlocksPersonalitiesAndDrowsyRecall() async {
        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false

        // Initially only classicAmber is unlocked
        XCTAssertFalse(vm.selectIrisSkin(.cosmicNebula))
        XCTAssertEqual(vm.userProfile.equippedIrisId, AbyssIrisSkin.classicAmber.rawValue)

        // Switching personality alters dynamic speech copy
        vm.selectPersonalityTone(.drillSergeant)
        let drillSpeech = AbyssDynamicCopy.speechBubble(
            trigger: .appSwitch,
            angerLevel: 1,
            distractionCount: 1,
            hourOfDay: 14,
            personality: vm.userProfile.personalityTone
        )
        vm.selectPersonalityTone(.gentleMentor)
        let gentleSpeech = AbyssDynamicCopy.speechBubble(
            trigger: .appSwitch,
            angerLevel: 1,
            distractionCount: 1,
            hourOfDay: 14,
            personality: vm.userProfile.personalityTone
        )
        XCTAssertNotEqual(drillSpeech, gentleSpeech)

        // Reaching 60 total focus minutes unlocks cosmicNebula
        vm.targetMinutes = 60
        await vm.startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: 5)
        vm.completeContractSuccess()
        XCTAssertTrue(vm.userProfile.unlockedIrisIds.contains(AbyssIrisSkin.cosmicNebula.rawValue))
        XCTAssertTrue(vm.selectIrisSkin(.cosmicNebula))
        XCTAssertEqual(vm.userProfile.equippedIrisId, AbyssIrisSkin.cosmicNebula.rawValue)

        // Clean 180-minute milestone unlocks mechaGold
        vm.targetMinutes = 120
        await vm.startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: 5)
        vm.completeContractSuccess()
        XCTAssertTrue(vm.userProfile.unlockedIrisIds.contains(AbyssIrisSkin.mechaGold.rawValue))
        XCTAssertTrue(vm.selectIrisSkin(.mechaGold))

        // 3+ days inactivity triggers DROWSY state
        var stale = vm.userProfile
        stale.lastActiveSessionAt = Date().addingTimeInterval(-(4 * 24 * 3600))
        XCTAssertTrue(AbyssRetentionPolicy.isDrowsyRecall(stale))
    }

    @MainActor
    func testScreenTimeShieldBridgeFailSafeAndCoFocusRoom() async {
        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false

        await vm.shieldBridge.requestAuthorizationIfSupported()
        vm.shieldBridge.enforceShieldIfConfigured(blockedAppsCount: 2)
        // Simulator / unentitled build fails closed honestly instead of faking OS ManagedSettings enforcement
        XCTAssertFalse(vm.shieldBridge.shieldActiveInOS)
        XCTAssertFalse(vm.shieldBridge.isOSManagedSettingsEnforced)
        vm.shieldBridge.emergencyResetAllShields(reason: "單元測試驗證")
        XCTAssertFalse(vm.shieldBridge.shieldActiveInOS)

        // Co-Focus Room offline preview + simulated distraction + nudge + opt-in pupil camera
        await vm.createCoFocusRoom(roomTitle: "測試共生房", targetMin: 45)
        XCTAssertEqual(vm.coFocusRoom?.members.count, 2)
        XCTAssertFalse(vm.coFocusCameraEnabled)
        vm.setCoFocusCameraEnabled(true)
        XCTAssertTrue(vm.coFocusCameraEnabled)
        let meAfterCam = vm.coFocusRoom?.members.first(where: { $0.memberId == vm.myRoomMemberId })
        XCTAssertEqual(meAfterCam?.cameraEnabled, true)

        vm.toggleSimulatedPeerDistraction()
        let peer = vm.coFocusRoom?.members.first(where: { $0.memberId != vm.myRoomMemberId })
        XCTAssertEqual(peer?.mood, "ANGRY")
        XCTAssertEqual(peer?.cameraEnabled, true)
        if let peerId = peer?.memberId {
            await vm.nudgeTeammate(memberId: peerId)
            let updatedPeer = vm.coFocusRoom?.members.first(where: { $0.memberId == peerId })
            XCTAssertNotNil(updatedPeer?.pendingNudgeFrom)
        }
        vm.leaveCoFocusRoom()
        XCTAssertFalse(vm.coFocusCameraEnabled)
        XCTAssertNil(vm.coFocusRoom)
    }

    func testRadialDialAngleSnappingAndFormatting() {
        XCTAssertEqual(AbyssDialMath.angleDegrees(forMinutes: 30), 90.0, accuracy: 0.01)
        XCTAssertEqual(AbyssDialMath.angleDegrees(forMinutes: 60), 180.0, accuracy: 0.01)
        XCTAssertEqual(AbyssDialMath.angleDegrees(forMinutes: 90), 270.0, accuracy: 0.01)
        XCTAssertEqual(AbyssDialMath.angleDegrees(forMinutes: 120), 360.0, accuracy: 0.01)

        XCTAssertEqual(
            AbyssDialMath.snappedMinutes(forClockwiseDegrees: 135.0, previousMinutes: 30, clampCrossingBoundary: false),
            45
        )
        // Hysteresis prevents jumping from 120 down to 5 when dragging past 12 o'clock
        XCTAssertEqual(
            AbyssDialMath.snappedMinutes(forClockwiseDegrees: 12.0, previousMinutes: 115, clampCrossingBoundary: true),
            120
        )
        // Tapping directly at 15m (45 deg) without boundary clamp jumps straight to 15
        XCTAssertEqual(
            AbyssDialMath.snappedMinutes(forClockwiseDegrees: 45.0, previousMinutes: 120, clampCrossingBoundary: false),
            15
        )
        XCTAssertEqual(AbyssDialMath.formattedDurationTitle(45), "45 分鐘")
        XCTAssertEqual(AbyssDialMath.formattedDurationTitle(60), "1 小時")
        XCTAssertEqual(AbyssDialMath.formattedDurationTitle(90), "1 小時 30 分")
    }

    @MainActor
    func testLandscapeOrientationCameraMappingHelper() {
        XCTAssertEqual(
            AbyssGazeOrientationHelper.frontCameraExifOrientation(for: .portrait),
            .leftMirrored
        )
        XCTAssertEqual(
            AbyssGazeOrientationHelper.frontCameraExifOrientation(for: .landscapeLeft),
            .upMirrored
        )
        XCTAssertEqual(
            AbyssGazeOrientationHelper.frontCameraExifOrientation(for: .landscapeRight),
            .downMirrored
        )
        XCTAssertTrue(AbyssGazeOrientationHelper.isLandscape(.landscapeLeft))
        XCTAssertTrue(AbyssGazeOrientationHelper.isLandscape(.landscapeRight))
        XCTAssertFalse(AbyssGazeOrientationHelper.isLandscape(.portrait))
        let mask = UIApplication.shared.supportedInterfaceOrientations(for: nil)
        XCTAssertTrue(mask.contains(.landscapeLeft))
        XCTAssertTrue(mask.contains(.landscapeRight))
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            let deadline = Date().addingTimeInterval(1.5)
            while Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))
                if let w = scene.windows.first, w.bounds.width > w.bounds.height,
                   AbyssGazeOrientationHelper.isLandscape(scene.effectiveGeometry.interfaceOrientation) {
                    break
                }
            }
            if let window = scene.windows.first {
                XCTAssertGreaterThan(window.bounds.width, window.bounds.height)
            }
            XCTAssertTrue(AbyssGazeOrientationHelper.isLandscape(scene.effectiveGeometry.interfaceOrientation))
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }
    }

    @MainActor
    func testActiveFocusNaturalBlinkDistinctPokeAndCalmStrokeReactions() async {
        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .standGaze
        await vm.startFocusFlow(skipCalibrationDelay: true)

        // 1. Calm focus allows occasional endogenous blinking
        XCTAssertTrue(vm.shouldAllowNaturalBlink)
        XCTAssertTrue(vm.triggerNaturalBlinkOnce(allowFollowUp: false))
        XCTAssertTrue(vm.isNaturalBlinking)

        // 2. Quick poke produces startled state & cancels active blink, distinct from calm petting
        vm.triggerEyePoke(at: CGPoint(x: 90, y: 300), stageSize: CGSize(width: 844, height: 390))
        XCTAssertTrue(vm.isEyePoked)
        XCTAssertFalse(vm.isPettingEye)
        XCTAssertFalse(vm.isNaturalBlinking)
        XCTAssertFalse(vm.shouldAllowNaturalBlink)
        XCTAssertLessThan(vm.eyePokeDirection, 0)
        XCTAssertTrue(vm.calmInteractionMessage.contains("戳"))

        // 3. Sliding stroke switches cleanly into warm petting mood and clears startled state
        XCTAssertFalse(vm.processPetTouchSample(location: CGPoint(x: 200, y: 200)))
        XCTAssertTrue(vm.processPetTouchSample(location: CGPoint(x: 240, y: 204)))
        XCTAssertTrue(vm.isPettingEye)
        XCTAssertFalse(vm.isEyePoked)
        XCTAssertTrue(vm.calmInteractionMessage.contains("摸摸"))

        vm.endEyeballPet()
        XCTAssertFalse(vm.isPettingEye)

        // 4. Blink rest & distracted shield lock suppress automatic blinking; poking while angry warns to stroke
        vm.startBlinkBreak()
        XCTAssertFalse(vm.shouldAllowNaturalBlink)
        vm.endBlinkBreak()

        await vm.ingestSensorSnapshot(
            yawDeg: 0,
            pitchDeg: 0,
            gyroMagRadS: 0,
            tiltDeltaDeg: 0,
            faceDetected: true,
            foregroundApp: "APP_SWITCHED_AWAY"
        )
        XCTAssertTrue(vm.isShieldLocked)
        XCTAssertFalse(vm.shouldAllowNaturalBlink)
        vm.triggerEyePoke(at: CGPoint(x: 422, y: 195), stageSize: CGSize(width: 844, height: 390))
        XCTAssertTrue(vm.calmInteractionMessage.contains("用滑的"))

        vm.endSession()
    }

    @MainActor
    func testHCIPrinciplesOneThroughFive() async {
        // Principle 1: CoreHaptics .ahap tap-squish + soothing anger gradient + -24 dB paper WAV
        let squishDict = AbyssHapticsAndAudioEngine.tapSquishAHAPDictionary()
        let squishText = String(describing: squishDict)
        XCTAssertTrue(squishText.contains("0.45"))
        XCTAssertTrue(squishText.contains("0.2"))
        XCTAssertTrue(squishText.contains("0.6"))
        XCTAssertTrue(squishText.contains("0.65"))

        let lvl4Params = AbyssHapticsAndAudioEngine.angerStrokeTextureParameters(velocityPtPerSec: 360, angerLevel: 4)
        let lvl1Params = AbyssHapticsAndAudioEngine.angerStrokeTextureParameters(velocityPtPerSec: 360, angerLevel: 1)
        XCTAssertGreaterThan(lvl4Params.intensity, lvl1Params.intensity)
        XCTAssertGreaterThan(lvl4Params.sharpness, lvl1Params.sharpness)
        XCTAssertLessThan(lvl4Params.minIntervalSec, lvl1Params.minIntervalSec)

        // Principle 2: Gaze-Contingent Head Resonance + <1.5s Self-Restraint Easter Egg
        var detector = FocusHeadResonanceDetector()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var matched = false
        for (i, yaw) in [-8.0, 8.0, -7.0, 7.0, -6.0].enumerated() {
            if detector.ingest(
                yawDeg: yaw,
                isFocused: true,
                at: t0.addingTimeInterval(Double(i) * 0.35)
            ) {
                matched = true
            }
        }
        XCTAssertTrue(matched)

        let suiteName = "abyss.hci.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .deskLock
        vm.taskTitle = "高微習題第三章"
        await vm.startFocusFlow(skipCalibrationDelay: true)

        await vm.ingestSensorSnapshot(
            yawDeg: 0,
            pitchDeg: 0,
            gyroMagRadS: 2.5,
            tiltDeltaDeg: 32,
            faceDetected: true
        )
        XCTAssertTrue(vm.isShieldLocked)
        XCTAssertEqual(vm.distractionCount, 1)

        // Principle 3: Goal Reflection injects taskTitle
        XCTAssertTrue(vm.lastInterventionReason.contains("高微習題第三章"))
        let bubble = AbyssDynamicCopy.speechBubble(
            trigger: .appSwitch,
            angerLevel: 1,
            distractionCount: 1,
            hourOfDay: 15,
            personality: .tsundereSupervisor,
            taskTitle: "高微習題第三章"
        )
        XCTAssertTrue(bubble.contains("高微習題第三章"))

        // Put back flat within 1.5s triggers forgiveness + joyful amber sparkle automatically
        await vm.ingestSensorSnapshot(
            yawDeg: 0,
            pitchDeg: 0,
            gyroMagRadS: 0.05,
            tiltDeltaDeg: 2,
            faceDetected: true,
            accelDeltaG: 0.02
        )
        XCTAssertFalse(vm.isShieldLocked)
        XCTAssertEqual(vm.distractionCount, 0)
        XCTAssertTrue(vm.isJoyful)
        XCTAssertTrue(vm.isRestraintEasterEggActive)
        XCTAssertTrue(vm.calmInteractionMessage.contains("克制住"))
        vm.endSession()

        // Principle 4: 8-person Co-Focus Spotlight auto-promotion & +❤️ Cheers
        await vm.createCoFocusRoom()
        vm.expandToEightPeerSquad()
        XCTAssertEqual(vm.coFocusRoom?.members.count, 8)
        XCTAssertEqual(vm.coFocusSpotlightPeers.count, 1)
        XCTAssertEqual(vm.coFocusSatellitePeers.count, 6)

        if let satelliteTarget = vm.coFocusSatellitePeers.first {
            let beforeCheers = satelliteTarget.cheersCount
            await vm.cheerTeammate(memberId: satelliteTarget.memberId)
            let updatedSat = vm.coFocusRoom?.members.first(where: { $0.memberId == satelliteTarget.memberId })
            XCTAssertEqual(updatedSat?.cheersCount, beforeCheers + 1)

            vm.selectCoFocusSpotlight(memberId: satelliteTarget.memberId)
            XCTAssertEqual(vm.coFocusSpotlightPeers.count, 1)
            XCTAssertTrue(vm.coFocusSpotlightPeers.contains(where: { $0.memberId == satelliteTarget.memberId }))
        }
        vm.toggleSimulatedPeerDistraction()
        XCTAssertEqual(vm.coFocusSpotlightPeers.count, 2)
        XCTAssertTrue(vm.coFocusSpotlightPeers.contains(where: { $0.mood == "ANGRY" }))

        // Principle 5: Consecutive late-night memory narrative
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = 23
        comps.minute = 40
        let nightBase = Calendar.current.date(from: comps)!
        var records: [FocusSessionRecord] = []
        for idx in 0..<3 {
            let recDate = Calendar.current.date(byAdding: .day, value: -idx, to: nightBase)!
            records.append(
                FocusSessionRecord(
                    id: UUID().uuidString,
                    taskTitle: "高微習題第三章",
                    modeRaw: FocusMode.deskLock.rawValue,
                    modeTitle: "桌面防拿模式",
                    targetMinutes: 45,
                    actualMinutes: 45,
                    completionStatus: "COMPLETED",
                    averageFocusScore: 97,
                    distractionCount: 0,
                    xpEarned: 140,
                    createdAt: recDate
                )
            )
        }
        vm.userProfile.sessionHistory = records
        let lateBanner = vm.lobbyReflectiveMemoryBanner(now: nightBase)
        XCTAssertTrue(lateBanner.contains("連續 3 個晚上"))

        // Strict 4-digit Room Code Policy
        XCTAssertEqual(AbyssRoomCodePolicy.sanitize("ab!8#49299"), "8492")
        XCTAssertTrue(AbyssRoomCodePolicy.isValid("8492"))
        XCTAssertFalse(AbyssRoomCodePolicy.isValid("849"))
        XCTAssertFalse(AbyssRoomCodePolicy.isValid("84925"))
        XCTAssertFalse(AbyssRoomCodePolicy.isValid("84@2"))

        vm.leaveCoFocusRoom()
        await vm.joinCoFocusRoom(code: "ab!12")
        XCTAssertNil(vm.coFocusRoom)
        XCTAssertTrue(vm.coFocusStatusBanner.contains("4 位純數字"))
    }

    @MainActor
    func testUnifiedCoFocusSyncMathModeCompatibilityAndSyncedLaunch() async {
        let now = Date(timeIntervalSince1970: 1_764_850_000)
        let startedIso = ISO8601DateFormatter().string(from: now.addingTimeInterval(-95))
        XCTAssertEqual(AbyssCoFocusSyncMath.syncedRemainingSeconds(targetMinutes: 45, startedAtIso: startedIso, now: now), 45 * 60 - 95)
        XCTAssertEqual(AbyssCoFocusSyncMath.syncedRemainingSeconds(targetMinutes: 25, startedAtIso: nil, now: now), 25 * 60)
        XCTAssertEqual(AbyssCoFocusSyncMath.syncedRemainingSeconds(targetMinutes: 1, startedAtIso: startedIso, now: now), 0)

        let suiteName = "abyss.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.targetMinutes = 35
        vm.taskTitle = "共學微積分"

        // Turning ON camera while in DESK_LOCK must automatically upgrade to STAND_GAZE
        XCTAssertEqual(vm.selectedMode, .deskLock)
        vm.setCoFocusCameraEnabled(true)
        XCTAssertTrue(vm.coFocusCameraEnabled)
        XCTAssertEqual(vm.selectedMode, .standGaze)

        // Switching back to DESK_LOCK must disable camera for battery & privacy
        vm.selectedMode = .deskLock
        XCTAssertFalse(vm.coFocusCameraEnabled)

        // Launching Co-Focus contract from unified setup starts focusing session with Grid default
        vm.selectedMode = .standGaze
        vm.contractTrack = .coFocus
        await vm.launchCoFocusContractSynced(skipCalibrationDelay: true)

        XCTAssertEqual(vm.phase, .focusing)
        XCTAssertTrue(vm.isCoFocusActiveSession)
        XCTAssertEqual(vm.coFocusActiveDisplay, .grid)
        XCTAssertEqual(vm.coFocusRoom?.targetMinutes, 35)
        XCTAssertEqual(vm.coFocusRoom?.sessionStatus, "ACTIVE")
        XCTAssertNotNil(vm.coFocusRoom?.startedAt)
        XCTAssertEqual(vm.coFocusRoom?.members.first(where: { $0.memberId == vm.myRoomMemberId })?.focusMode, .standGaze)

        vm.endSession()
    }

    @MainActor
    func testStandByInteractiveEyeReactionsRestFocusVictoryAndAppSync() async {
        let suiteName = "abyss.standby.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let t0 = Date(timeIntervalSince1970: 1_765_000_000)

        // 1. Tap Eye cycles 5 tactile reactions (PETTING -> STARTLED -> CURIOUS -> READING -> JOYFUL) and settles back to IDLE
        let tap1 = AbyssStandByEngine.tapEye(in: defaults, now: t0)
        XCTAssertEqual(tap1.mood, "PETTING")
        XCTAssertNotNil(tap1.reactionExpiresAt)

        let tap2 = AbyssStandByEngine.tapEye(in: defaults, now: t0.addingTimeInterval(0.6))
        XCTAssertEqual(tap2.mood, "STARTLED")
        XCTAssertTrue(tap2.speechBubble.contains("戳") || tap2.speechBubble.contains("❗"))

        let settled = AbyssStandByEngine.resolvedEntry(
            state: tap2,
            profile: AbyssGazeSharedState.loadProfile(from: defaults, now: t0),
            at: t0.addingTimeInterval(5.0)
        )
        XCTAssertEqual(settled.mood, "IDLE")
        XCTAssertFalse(settled.isReacting)
        XCTAssertFalse(settled.isBlinking)

        let tap3 = AbyssStandByEngine.tapEye(in: defaults, now: t0.addingTimeInterval(5.2))
        XCTAssertEqual(tap3.mood, "CURIOUS")
        let tap4 = AbyssStandByEngine.tapEye(in: defaults, now: t0.addingTimeInterval(5.5))
        XCTAssertEqual(tap4.mood, "READING")
        let resolvedReadingTap = AbyssStandByEngine.resolvedEntry(
            state: tap4,
            profile: AbyssGazeSharedState.loadProfile(from: defaults, now: t0),
            at: t0.addingTimeInterval(6.0)
        )
        XCTAssertTrue(resolvedReadingTap.isReadingBook)
        XCTAssertFalse(resolvedReadingTap.isBlinking)

        // Autonomous living cycle after reaction expiration: blink -> curious -> reading book -> minimalClock hides book
        let anchor = tap4.reactionExpiresAt!
        let profileNow = AbyssGazeSharedState.loadProfile(from: defaults, now: anchor)
        let blinkFrame = AbyssStandByEngine.resolvedEntry(state: tap4, profile: profileNow, at: anchor.addingTimeInterval(13.0))
        XCTAssertTrue(blinkFrame.isBlinking)
        XCTAssertEqual(blinkFrame.mood, "IDLE")

        let readFrame = AbyssStandByEngine.resolvedEntry(state: tap4, profile: profileNow, at: anchor.addingTimeInterval(22.0))
        XCTAssertEqual(readFrame.mood, "READING")
        XCTAssertTrue(readFrame.isReadingBook)
        XCTAssertFalse(readFrame.isBlinking)

        let minimalClockRead = AbyssStandByEngine.resolvedEntry(
            state: tap4,
            profile: profileNow,
            displayStyle: .minimalClock,
            at: anchor.addingTimeInterval(22.0)
        )
        XCTAssertFalse(minimalClockRead.isReadingBook)

        // Ensure timeline generates minute ticks and living transition keyframes efficiently
        let livingDates = AbyssStandByEngine.timelineDates(for: tap4, from: anchor.addingTimeInterval(1.0))
        XCTAssertGreaterThanOrEqual(livingDates.count, 18)

        // 2. Cycle Duration presets: 25 -> 45 -> 90 -> 15 -> 25
        let d1 = AbyssStandByEngine.cycleDuration(in: defaults, now: t0.addingTimeInterval(6))
        XCTAssertEqual(d1.targetMinutes, 45)
        let d2 = AbyssStandByEngine.cycleDuration(in: defaults, now: t0.addingTimeInterval(7))
        XCTAssertEqual(d2.targetMinutes, 90)
        let d3 = AbyssStandByEngine.cycleDuration(in: defaults, now: t0.addingTimeInterval(8))
        XCTAssertEqual(d3.targetMinutes, 15)

        // 3. Start StandBy Focus -> Toggle 60s Rest -> Resume -> Timeline finishes into VICTORY -> Tap Eye awards +5 XP
        let started = AbyssStandByEngine.startFocus(minutesOverride: 15, in: defaults, now: t0.addingTimeInterval(10))
        XCTAssertEqual(started.phase, .focusing)
        XCTAssertEqual(started.source, "standby")
        XCTAssertNotNil(started.focusEndDate)

        let resting = AbyssStandByEngine.toggleRest(in: defaults, now: t0.addingTimeInterval(20))
        XCTAssertEqual(resting.phase, .resting)
        XCTAssertEqual(resting.mood, "RESTING")
        XCTAssertNotNil(resting.restEndDate)

        // Timeline includes restEndDate + resumed focusEndDate
        let dates = AbyssStandByEngine.timelineDates(for: resting, from: t0.addingTimeInterval(20))
        XCTAssertTrue(dates.contains { abs($0.timeIntervalSince(resting.restEndDate!)) < 0.1 })

        // Verify natural completion after focusEndDate resolves to VICTORY and tapping eye grants +5 XP + streak
        let resumed = AbyssStandByEngine.toggleRest(in: defaults, now: t0.addingTimeInterval(35))
        XCTAssertEqual(resumed.phase, .focusing)
        let afterFinish = resumed.focusEndDate!.addingTimeInterval(2)
        let resolvedVictory = AbyssStandByEngine.resolvedEntry(
            state: resumed,
            profile: AbyssGazeSharedState.loadProfile(from: defaults, now: afterFinish),
            at: afterFinish
        )
        XCTAssertEqual(resolvedVictory.phase, .victory)
        XCTAssertEqual(resolvedVictory.mood, "JOYFUL")

        let victoryPet = AbyssStandByEngine.tapEye(in: defaults, now: afterFinish.addingTimeInterval(1))
        XCTAssertEqual(victoryPet.victoryBonusCount, 1)
        let updatedProfile = AbyssGazeSharedState.loadProfile(from: defaults, now: afterFinish)
        XCTAssertEqual(updatedProfile.totalFocusMinutes, 15)
        XCTAssertEqual(updatedProfile.streakDays, 1)
        XCTAssertGreaterThan(updatedProfile.bondXp, 5)

        // 4. Anger Soothing in StandBy (Lv.3 -> Lv.2 -> Lv.1 -> forgiven) + Drowsy wake-up
        let claimed = AbyssStandByEngine.claimVictoryAndReset(in: defaults, now: afterFinish.addingTimeInterval(2))
        XCTAssertEqual(claimed.phase, .idle)

        AbyssStandByEngine.syncFromMainApp(
            phase: .angry,
            mood: "ANGRY",
            modeTitle: "桌面防拿模式",
            focusScore: 30,
            speechBubble: "誰准你拿手機！",
            angerLevel: 3,
            targetMinutes: 25,
            taskTitle: "微積分",
            focusStartDate: afterFinish,
            focusEndDate: afterFinish.addingTimeInterval(1500),
            profile: updatedProfile,
            in: defaults,
            now: afterFinish.addingTimeInterval(5)
        )

        let soothe1 = AbyssStandByEngine.sootheAnger(in: defaults, now: afterFinish.addingTimeInterval(6))
        XCTAssertEqual(soothe1.phase, .angry)
        XCTAssertEqual(soothe1.angerLevel, 2)
        XCTAssertEqual(soothe1.mood, "PETTING")
        XCTAssertNotNil(soothe1.soothedByStandByAt)

        let soothe2 = AbyssStandByEngine.sootheAnger(in: defaults, now: afterFinish.addingTimeInterval(7))
        XCTAssertEqual(soothe2.angerLevel, 1)
        let soothe3 = AbyssStandByEngine.sootheAnger(in: defaults, now: afterFinish.addingTimeInterval(8))
        XCTAssertEqual(soothe3.phase, .focusing)
        XCTAssertEqual(soothe3.mood, "JOYFUL")

        // 5. Drowsy Recall wake-up via StandBy tap
        var drowsyProfile = updatedProfile
        drowsyProfile.lastActiveSessionAt = afterFinish.addingTimeInterval(-(4 * 24 * 3600))
        AbyssGazeSharedState.saveProfile(drowsyProfile, to: defaults)
        _ = AbyssStandByEngine.endFocus(in: defaults, now: afterFinish.addingTimeInterval(10))
        let drowsyWake = AbyssStandByEngine.tapEye(in: defaults, now: afterFinish.addingTimeInterval(12))
        XCTAssertEqual(drowsyWake.mood, "JOYFUL")
        let wokeProfile = AbyssGazeSharedState.loadProfile(from: defaults, now: afterFinish.addingTimeInterval(12))
        XCTAssertFalse(AbyssRetentionPolicy.isDrowsyRecall(wokeProfile, now: afterFinish.addingTimeInterval(13)))

        // 6. Main App Deep-Link adoption requires valid private App Group launchNonce token
        let activeStandBy = AbyssStandByEngine.startFocus(minutesOverride: 25, in: defaults, now: Date())
        XCTAssertEqual(activeStandBy.phase, .focusing)
        XCTAssertNotNil(activeStandBy.launchNonce)
        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        let authorizedURL = AbyssStandByEngine.widgetDeepLinkURL(host: "focus", launchNonce: activeStandBy.launchNonce)
        vm.handleDeepLink(authorizedURL)
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(vm.phase, .focusing)
        XCTAssertEqual(vm.targetMinutes, 25)
        vm.endSession()
    }

    @MainActor
    func testContextualStandByDockTouchGuardAndSilentCoFocus() async {
        let suiteName = "abyss.directiond.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let t0 = Date(timeIntervalSince1970: 1_765_500_000)
        let started = AbyssStandByEngine.startFocus(minutesOverride: 25, in: defaults, now: t0)
        XCTAssertEqual(started.phase, .focusing)
        XCTAssertFalse(started.isTouchGuardLocked)

        // 1. Enable Moisture/Mistouch Guard in StandBy Engine
        let locked = AbyssStandByEngine.toggleTouchGuard(in: defaults, now: t0.addingTimeInterval(2))
        XCTAssertTrue(locked.isTouchGuardLocked)

        // Single accidental eye tap during locked focus must stay calm reading, never startle
        let guardedTap = AbyssStandByEngine.tapEye(in: defaults, now: t0.addingTimeInterval(4))
        XCTAssertEqual(guardedTap.mood, "READING")
        XCTAssertTrue(guardedTap.speechBubble.contains("防誤觸"))

        // Single accidental rest tap during lock keeps focusing active
        let blockedRest = AbyssStandByEngine.toggleRest(in: defaults, now: t0.addingTimeInterval(5))
        XCTAssertEqual(blockedRest.phase, .focusing)

        // First End tap arms 4.5s confirmation instead of immediately aborting
        let armed = AbyssStandByEngine.requestGuardedEndFocus(in: defaults, now: t0.addingTimeInterval(6))
        XCTAssertEqual(armed.phase, .focusing)
        XCTAssertNotNil(armed.pendingEndConfirmExpiresAt)
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: t0)
        let armedSnap = AbyssStandByEngine.resolvedEntry(state: armed, profile: profile, at: t0.addingTimeInterval(7))
        XCTAssertTrue(armedSnap.isEndConfirmationArmed)
        let disarmedSnap = AbyssStandByEngine.resolvedEntry(state: armed, profile: profile, at: t0.addingTimeInterval(12))
        XCTAssertFalse(disarmedSnap.isEndConfirmationArmed)

        // Two deliberate End taps within 4.5s confirm exit cleanly
        let armedAgain = AbyssStandByEngine.requestGuardedEndFocus(in: defaults, now: t0.addingTimeInterval(13))
        XCTAssertEqual(armedAgain.phase, .focusing)
        let confirmedEnd = AbyssStandByEngine.requestGuardedEndFocus(in: defaults, now: t0.addingTimeInterval(14))
        XCTAssertEqual(confirmedEnd.phase, .idle)

        // 2. ViewModel Touch Guard + Silent Co-Focus integration
        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false
        vm.selectedMode = .standGaze
        vm.toggleSilentCoFocus()
        XCTAssertTrue(vm.silentCoFocusEnabled)
        XCTAssertEqual(vm.effectiveSilentPeerCount, 3)

        await vm.launchCoFocusContractSynced(skipCalibrationDelay: true)
        XCTAssertEqual(vm.phase, .focusing)
        XCTAssertEqual(vm.coFocusActiveDisplay, .eye)
        XCTAssertFalse(vm.coFocusCameraEnabled)

        vm.toggleStandByTouchGuard()
        XCTAssertTrue(vm.isStandByTouchGuardLocked)
        // Quick tap without 0.7s hold cannot unlock guard, and eye poke is blocked
        vm.toggleStandByTouchGuard(unlockHoldCompleted: false)
        XCTAssertTrue(vm.isStandByTouchGuardLocked)
        vm.triggerEyePoke(at: CGPoint(x: 120, y: 120), stageSize: CGSize(width: 300, height: 300))
        XCTAssertFalse(vm.isEyePoked)
        XCTAssertTrue(vm.calmInteractionMessage.contains("防誤觸"))

        vm.toggleStandByTouchGuard(unlockHoldCompleted: true)
        XCTAssertFalse(vm.isStandByTouchGuardLocked)
        vm.endSession()
    }

    @MainActor
    func testDeskDioramaArtifactUnlocksContextMemoryAnd60YearCapsuleExport() throws {
        let suiteName = "group.com.abyssgaze.tests.dira.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 1. Legacy v1 JSON without Direction A / 60-year fields must decode safely with starter lamp
        let legacyJSON = """
        {
          "streakDays": 2,
          "totalFocusMinutes": 35,
          "bondXp": 90,
          "weeklyForgivenessPasses": 2,
          "equippedIrisId": "classic_amber",
          "unlockedIrisIds": ["classic_amber"],
          "personalityId": "gentle_mentor",
          "sessionHistory": []
        }
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(AbyssUserProfile.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.lifeEraTitle, "初啟章 · 求學探索期")
        XCTAssertTrue(decodedLegacy.unlockedArtifacts.contains(where: { $0.id == AbyssDeskArtifactKind.amberLamp.rawValue }))
        XCTAssertEqual(decodedLegacy.equippedDeskArtifactIds, [AbyssDeskArtifactKind.amberLamp.rawValue])

        // 2. Completing an analytical task unlocks contextual collectible with attribution & max 2 desk props
        var profile = AbyssUserProfile()
        let t0 = Date(timeIntervalSince1970: 1_796_500_000)
        let outcome = AbyssRetentionPolicy.applySessionOutcome(
            to: profile,
            taskTitle: "高微習題第三章",
            modeRaw: "STAND_GAZE",
            modeTitle: "支架監視",
            targetMinutes: 25,
            actualElapsedSeconds: 1500,
            completed: true,
            averageFocusScore: 96.0,
            distractionCount: 0,
            now: t0
        )
        profile = outcome.profile
        XCTAssertTrue(profile.unlockedArtifacts.contains(where: { $0.id == AbyssDeskArtifactKind.openFolio.rawValue }))
        let compass = profile.unlockedArtifacts.first(where: { $0.id == AbyssDeskArtifactKind.brassCompass.rawValue })
        XCTAssertNotNil(compass)
        XCTAssertEqual(compass?.unlockedByTaskTitle, "高微習題第三章")
        XCTAssertEqual(profile.equippedDeskArtifactIds.count, 2)

        // 3. Persist, toggle desk placement inside ViewModel, update Life Era, and export Local-First Capsule JSON
        AbyssGazeSharedState.saveProfile(profile, to: defaults)
        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false

        _ = vm.toggleDeskArtifactPlacement(.openFolio)
        XCTAssertTrue(vm.userProfile.equippedDeskArtifactIds.contains(AbyssDeskArtifactKind.openFolio.rawValue))
        XCTAssertLessThanOrEqual(vm.userProfile.equippedDeskArtifactIds.count, 2)

        let hint = vm.deskArtifactDiscoveryHint(for: .chronicleKeystone)
        XCTAssertTrue(hint.contains("600 分鐘"))
        XCTAssertTrue(hint.contains("25/600m"))

        // Verify live unlock progress meters for iris skins and artifacts
        XCTAssertTrue(AbyssIrisSkin.mechaGold.unlockProgressLabel(totalFocusMinutes: 95, streakDays: 2).contains("95/180m"))
        XCTAssertEqual(AbyssIrisSkin.cosmicNebula.unlockProgressRatio(totalFocusMinutes: 30, streakDays: 0), 0.5, accuracy: 0.001)
        XCTAssertEqual(AbyssDeskArtifactKind.brassCompass.progressBadgeText(totalFocusMinutes: 95), "95/120m")

        vm.updateLifeEraTitle("博士研究與跨洋寫作期")
        XCTAssertEqual(vm.userProfile.lifeEraTitle, "博士研究與跨洋寫作期")

        let capsuleData = try XCTUnwrap(AbyssMemoryCapsuleExport.encodeJSON(from: vm.userProfile, now: t0.addingTimeInterval(60)))
        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        let decodedCapsule = try isoDecoder.decode(AbyssMemoryCapsuleExport.self, from: capsuleData)
        XCTAssertEqual(decodedCapsule.schemaVersion, AbyssMemoryCapsuleExport.currentSchemaVersion)
        XCTAssertEqual(decodedCapsule.lifeEraTitle, "博士研究與跨洋寫作期")
        XCTAssertEqual(decodedCapsule.sessionHistory.first?.taskTitle, "高微習題第三章")
        XCTAssertTrue(decodedCapsule.unlockedArtifacts.contains(where: { $0.unlockedByTaskTitle == "高微習題第三章" }))

        let fileURL = try XCTUnwrap(vm.exportMemoryCapsuleFileURL(now: t0.addingTimeInterval(60)))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    @MainActor
    func testSecurityHardeningSuite() async throws {
        // 1. Endpoint URL & WebSocket TLS validation + Session/Room code guards
        XCTAssertNil(AbyssBackendEndpointPolicy.validatedHTTPBaseURL(from: "http://192.168.1.123:8000"))
        XCTAssertNil(AbyssBackendEndpointPolicy.validatedHTTPBaseURL(from: "https://user:pass@api.abyssgaze.example"))
        XCTAssertNil(AbyssBackendEndpointPolicy.validatedHTTPBaseURL(from: "https://api.abyssgaze.example/v1?x=1"))
        XCTAssertEqual(
            AbyssBackendEndpointPolicy.validatedHTTPBaseURL(from: "https://api.abyssgaze.example/")?.absoluteString,
            "https://api.abyssgaze.example"
        )
        XCTAssertEqual(
            AbyssBackendEndpointPolicy.validatedWebSocketURL(from: "https://api.abyssgaze.example", roomCode: "8492")?.absoluteString,
            "wss://api.abyssgaze.example/api/v1/ws/rooms/8492"
        )
        XCTAssertNil(AbyssBackendEndpointPolicy.validatedWebSocketURL(from: "https://api.abyssgaze.example", roomCode: "../etc"))
        XCTAssertNil(AbyssBackendEndpointPolicy.validatedWebSocketURL(from: "http://192.168.1.50:8000", roomCode: "8492"))
        XCTAssertTrue(AbyssBackendEndpointPolicy.isValidSessionIdentifier("AG-1234ABCD5678"))
        XCTAssertFalse(AbyssBackendEndpointPolicy.isValidSessionIdentifier("../admin"))

        // 2. Bounded remote JPEG decoder blocks non-JPEG / oversized inputs and accepts tiny JPEG
        XCTAssertNil(AbyssRemoteFrameDecoder.decodeCached(base64: "ZmFrZV9wdXBpbF9qcGVn"))
        XCTAssertNil(AbyssRemoteFrameDecoder.decodeCached(base64: String(repeating: "A", count: 200_005)))
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
        let tinyImg = renderer.image { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        let tinyJpegB64 = try XCTUnwrap(tinyImg.jpegData(compressionQuality: 0.5)?.base64EncodedString())
        let decodedThumb = AbyssRemoteFrameDecoder.decodeCached(base64: tinyJpegB64)
        XCTAssertNotNil(decodedThumb)

        // 3. Stale Co-Focus startedAt expired check
        let tNow = Date(timeIntervalSince1970: 1_796_500_000)
        let twoHoursAgo = ISO8601DateFormatter().string(from: tNow.addingTimeInterval(-7200))
        XCTAssertTrue(AbyssCoFocusSyncMath.isExpiredSyncedStart(targetMinutes: 45, startedAtIso: twoHoursAgo, now: tNow))
        let freshStart = ISO8601DateFormatter().string(from: tNow.addingTimeInterval(-30))
        XCTAssertFalse(AbyssCoFocusSyncMath.isExpiredSyncedStart(targetMinutes: 45, startedAtIso: freshStart, now: tNow))

        // 4. Deep Link without valid App Group launchNonce NEVER mutates track or starts focus, and nonce is single-use
        let suiteName = "abyss.security.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let standbyState = AbyssStandByEngine.startFocus(minutesOverride: 30, in: defaults, now: Date())
        let vm = AbyssGazeViewModel(profileDefaults: defaults)
        vm.hapticsEnabled = false

        // Fail-closed default for .handheld reading switch
        XCTAssertFalse(vm.allowSwitchForReading)

        // Unauthenticated deep links from 3rd-party callers must be blocked
        vm.handleDeepLink(URL(string: "abyssgaze://room")!)
        XCTAssertEqual(vm.contractTrack, .solo)
        vm.handleDeepLink(URL(string: "abyssgaze://focus")!)
        XCTAssertEqual(vm.phase, .setup)
        vm.handleDeepLink(URL(string: "abyssgaze://focus?token=forged_invalid_token_1234")!)
        XCTAssertEqual(vm.phase, .setup)

        // Authorized StandBy nonce works once and then invalidates replay
        let validURL = AbyssStandByEngine.widgetDeepLinkURL(host: "focus", launchNonce: standbyState.launchNonce)
        vm.handleDeepLink(validURL)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(vm.phase, .focusing)
        vm.endSession()

        // Replay of consumed token must be rejected
        vm.handleDeepLink(validURL)
        try? await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(vm.phase, .setup)

        // 5. Post-session Co-Focus camera & upload kill switch
        await vm.createCoFocusRoom(roomTitle: "隱私安全測試房", targetMin: 25)
        vm.setCoFocusCameraEnabled(true)
        XCTAssertTrue(vm.coFocusCameraEnabled)
        XCTAssertTrue(vm.arKitTracker.coFocusPortalCaptureEnabled)
        vm.contractTrack = .coFocus
        await vm.startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: 10)
        vm.endSession()
        XCTAssertFalse(vm.coFocusCameraEnabled)
        XCTAssertFalse(vm.arKitTracker.coFocusPortalCaptureEnabled)
        XCTAssertNil(vm.arKitTracker.latestCoFocusJpegBase64)
        vm.leaveCoFocusRoom()

        // 6. Fail-closed .handheld app-switch without opt-in
        vm.contractTrack = .solo
        vm.selectedMode = .handheld
        await vm.startFocusFlow(skipCalibrationDelay: true)
        vm.handleScenePhaseChange(.background)
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(vm.isShieldLocked)
        vm.endSession()

        // 7. Unconfirmed remote Co-Focus ACTIVE snapshot must NOT hijack non-host screen or overwrite targetMinutes
        let hostId = "M-HOST01"
        let myId = "M-PEER02"
        vm.myRoomMemberId = myId
        vm.targetMinutes = 30
        vm.coFocusRoom = CoFocusRoomResponse(
            roomCode: "7788",
            roomTitle: "遠端同步房",
            targetMinutes: 90,
            allianceStreakDays: 2,
            hostMemberId: hostId,
            joinedMemberId: myId,
            members: [
                PeerMemberState(memberId: hostId, displayName: "房主", equippedIrisId: "classic_amber", mood: "IDLE", focusScore: 100, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, pendingNudgeFrom: nil, updatedAt: ""),
                PeerMemberState(memberId: myId, displayName: "我", equippedIrisId: "classic_amber", mood: "IDLE", focusScore: 100, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, pendingNudgeFrom: nil, updatedAt: ""),
            ],
            createdAt: "",
            sessionStatus: "WAITING",
            startedAt: nil
        )
        let fracFmt = ISO8601DateFormatter()
        fracFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let activeSnapshot = CoFocusRoomResponse(
            roomCode: "7788",
            roomTitle: "遠端同步房",
            targetMinutes: 90,
            allianceStreakDays: 2,
            hostMemberId: hostId,
            joinedMemberId: myId,
            members: vm.coFocusRoom!.members,
            createdAt: "",
            sessionStatus: "ACTIVE",
            startedAt: fracFmt.string(from: Date().addingTimeInterval(-10))
        )
        vm.handleIncomingRoomSnapshot(activeSnapshot)
        XCTAssertEqual(vm.phase, .setup)
        XCTAssertEqual(vm.targetMinutes, 30)
        XCTAssertEqual(vm.pendingCoFocusSyncInvite?.targetMinutes, 90)
        await vm.acceptPendingCoFocusSyncInvite()
        try? await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertEqual(vm.phase, .focusing)
        XCTAssertEqual(vm.targetMinutes, 90)
        vm.endSession()
        vm.leaveCoFocusRoom()
    }
}
