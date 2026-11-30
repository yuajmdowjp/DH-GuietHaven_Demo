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
        let vm = AbyssGazeViewModel()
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

        let vm = AbyssGazeViewModel()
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
}
