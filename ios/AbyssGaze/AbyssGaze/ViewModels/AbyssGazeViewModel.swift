import Combine
import Foundation
import SwiftUI
import UIKit

enum FocusAppPhase: Equatable {
    case setup
    case calibrating
    case focusing
}

@MainActor
final class AbyssGazeViewModel: ObservableObject {
    // MARK: - App Phase & Mode
    @Published var phase: FocusAppPhase = .setup
    @Published var selectedMode: FocusMode = .deskLock
    @Published var isSessionActive: Bool = false
    @Published var sessionId: String?
    @Published var userId: String = "ios_panopticon_user"
    @Published var targetMinutes: Int = 45
    @Published var unlockGazeSeconds: Double = 5.0
    @Published var blockedApps: [String] = LocalGazeEngine.defaultBlockedApps
    @Published var allowedReadingApps: [String] = ["com.apple.iBooks", "com.amazon.Lassen"]
    @Published var allowSwitchForReading: Bool = true

    @Published var backendURL: String = "http://127.0.0.1:8000" {
        didSet { apiClient.baseURLString = backendURL }
    }
    @Published var useRemoteBackend: Bool = false
    @Published var backendReachable: Bool = false

    // MARK: - Live Multi-Sensor Telemetry & Panopticon State
    @Published var yawDeg: Double = 0.0
    @Published var pitchDeg: Double = 0.0
    @Published var gyroMagRadS: Double = 0.0
    @Published var tiltDeltaDeg: Double = 0.0
    @Published var accelDeltaG: Double = 0.0
    @Published var faceDetected: Bool = true
    @Published var eyeCount: Int = 2
    @Published var isJoyful: Bool = false
    @Published var isOledSleep: Bool = false
    @Published var isDeskSettling: Bool = false

    @Published var gazeState: GazeState = .focused
    @Published var focusScore: Int = 100
    @Published var oppressionLevel: Int = 0
    @Published var dynamicIslandStatus: DynamicIslandStatus = .focusing
    @Published var lastInterventionReason: String = ""
    @Published var isShieldLocked: Bool = false

    // MARK: - Recovery, Escalating Penalty & Exit Hold State
    @Published var sustainedUnlockSeconds: Double = 0.0
    @Published var activeRequiredUnlockSeconds: Double = 3.0
    @Published var peakAngerLevel: Int = 1
    @Published var coolingAngerLevel: Int = 1
    @Published var isPettingEye: Bool = false
    @Published var isStationaryPressDuringPet: Bool = false
    @Published var isHoldingToExit: Bool = false
    @Published var holdToExitProgress: Double = 0.0
    private(set) var distractedSince: Date? = nil

    // MARK: - Stats & Logs
    @Published var totalFrames: Int = 0
    @Published var distractionCount: Int = 0
    @Published var averageFocusScore: Double = 100.0
    @Published var eventLogs: [TelemetryEventLog] = []
    @Published var hapticsEnabled: Bool = true

    let arKitTracker = ARKitGazeTracker()
    let motionTracker = MotionGazeTracker()
    let liveActivityManager = LiveActivityManager()

    @Published var showDynamicIslandPopup: Bool = false
    @Published var dynamicIslandSpeech: String = "快回來專注！"

    private let apiClient: AbyssGazeAPIClient
    private var scoreSum: Int = 0
    private var recoveryTimer: Timer?
    private var exitHoldTimer: Timer?
    private var exitHoldStart: Date?
    private var idleScanTimer: Timer?
    private var oledSleepWorkItem: DispatchWorkItem?
    private var savedBrightness: CGFloat?
    private var isAppBackgrounded: Bool = false
    private var petDebounceWorkItem: DispatchWorkItem?
    private var lastPetStrokeAt: Date? = nil
    private var lastPetTouchPoint: CGPoint? = nil
    private var lastPetHapticAt: Date = .distantPast
    private var cancellables = Set<AnyCancellable>()

    var isPhysicalRecoverySteady: Bool {
        if selectedMode == .deskLock {
            guard motionTracker.isTracking else { return true }
            return (tiltDeltaDeg <= 9.0 && gyroMagRadS <= 0.7)
                || (motionTracker.isFlatResting && gyroMagRadS <= 0.4 && accelDeltaG <= 0.12)
        }
        // Modes 2 & 3 recover purely via Edge YOLO seeing eyes/face back on target
        if !arKitTracker.isTrackingActive { return true }
        let yawBound = selectedMode == .standGaze ? 22.0 : 18.0
        let pitchFloor = selectedMode == .standGaze ? -34.0 : -22.0
        return faceDetected && eyeCount >= 1 && abs(yawDeg) <= yawBound && pitchDeg >= pitchFloor
    }

    init(apiClient: AbyssGazeAPIClient = AbyssGazeAPIClient()) {
        self.apiClient = apiClient
        observeSensors()
    }

    private func observeSensors() {
        Publishers.CombineLatest4(
            arKitTracker.$liveYawDeg,
            arKitTracker.$livePitchDeg,
            arKitTracker.$faceDetected,
            arKitTracker.$eyeCount
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] yaw, pitch, detected, eyes in
            guard let self,
                  self.selectedMode.usesCamera,
                  self.phase == .focusing,
                  self.arKitTracker.isTrackingActive else { return }
            self.yawDeg = yaw
            self.pitchDeg = pitch
            self.faceDetected = detected
            self.eyeCount = eyes
            Task { await self.submitTelemetry(foregroundApp: nil) }
        }
        .store(in: &cancellables)

        Publishers.CombineLatest3(
            motionTracker.$gyroMagRadS,
            motionTracker.$tiltDeltaDeg,
            motionTracker.$accelDeltaG
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] gyro, tilt, accel in
            guard let self,
                  self.selectedMode == .deskLock,
                  self.phase == .focusing,
                  self.motionTracker.isTracking else { return }
            self.gyroMagRadS = gyro
            self.tiltDeltaDeg = tilt
            self.accelDeltaG = accel
            self.yawDeg = self.motionTracker.tiltYawDeg * 1.1
            self.pitchDeg = self.motionTracker.tiltPitchDeg * 1.1
            Task { await self.submitTelemetry(foregroundApp: nil) }
        }
        .store(in: &cancellables)
    }

    func toggleReadingApp(_ bundleId: String) {
        if let idx = allowedReadingApps.firstIndex(of: bundleId) {
            allowedReadingApps.remove(at: idx)
        } else {
            allowedReadingApps.append(bundleId)
        }
    }

    func checkBackendHealth() async {
        backendReachable = await apiClient.checkHealth()
    }

    func startFocusFlow(skipCalibrationDelay: Bool = false) async {
        isAppBackgrounded = false
        liveActivityManager.requestNotificationPermissionIfNeeded()
        totalFrames = 0
        distractionCount = 0
        scoreSum = 0
        averageFocusScore = 100.0
        isShieldLocked = false
        isOledSleep = false
        sustainedUnlockSeconds = 0.0
        distractedSince = nil
        peakAngerLevel = 1
        coolingAngerLevel = 1
        activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 1)
        isPettingEye = false
        isStationaryPressDuringPet = false
        lastPetStrokeAt = nil
        lastPetTouchPoint = nil
        petDebounceWorkItem?.cancel()
        yawDeg = 0.0
        pitchDeg = 0.0
        gyroMagRadS = 0.0
        tiltDeltaDeg = 0.0
        accelDeltaG = 0.0
        faceDetected = true
        motionTracker.calibrateBaseline()
        gazeState = .focused
        isJoyful = false
        focusScore = 100
        oppressionLevel = 0
        dynamicIslandStatus = .focusing
        lastInterventionReason = selectedMode == .deskLock
            ? "基準已鎖定，請保持專注！螢幕即將熄滅進入省電監控"
            : ""
        eventLogs.removeAll()

        sessionId = "local-\(UUID().uuidString.prefix(8))"
        if useRemoteBackend {
            let req = SessionStartRequest(
                userId: userId,
                platform: .ios,
                focusMode: selectedMode,
                targetMinutes: targetMinutes,
                blockedApps: blockedApps,
                unlockGazeSeconds: unlockGazeSeconds
            )
            Task {
                if let res = try? await apiClient.startSession(req) {
                    self.sessionId = res.sessionId
                    self.backendReachable = true
                } else {
                    self.backendReachable = false
                }
            }
        }

        if selectedMode == .deskLock {
            motionTracker.startTracking()
        } else {
            motionTracker.stopTracking()
        }
        if selectedMode.usesCamera {
            arKitTracker.startTracking()
        }

        if skipCalibrationDelay {
            activateFocusingPhase(skipDeskSettle: true)
            return
        }

        phase = .calibrating
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard phase == .calibrating else { return }
        activateFocusingPhase(skipDeskSettle: false)
    }

    private func activateFocusingPhase(skipDeskSettle: Bool = false) {
        motionTracker.calibrateBaseline()
        isSessionActive = true
        phase = .focusing
        showDynamicIslandPopup = false
        UIApplication.shared.isIdleTimerDisabled = true
        liveActivityManager.startFocusActivity(modeTitle: selectedMode.title)
        appendLog(state: .focused, score: 100, level: 0, message: "專注場次啟動 (\(sessionId ?? "-"))")
        startIdleScanTimer()
        if skipDeskSettle {
            isDeskSettling = false
        } else {
            scheduleOledBlackoutIfDeskLock()
        }
    }

    private func scheduleOledBlackoutIfDeskLock() {
        oledSleepWorkItem?.cancel()
        guard selectedMode == .deskLock, phase == .focusing, !isShieldLocked else {
            isDeskSettling = false
            return
        }
        isDeskSettling = true
        let startedAt = Date()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.phase == .focusing, self.selectedMode == .deskLock, !self.isShieldLocked else { return }
                let elapsed = Date().timeIntervalSince(startedAt)
                let still = self.gyroMagRadS <= 0.35 && self.accelDeltaG <= 0.12
                if still || elapsed >= 4.2 {
                    self.motionTracker.calibrateBaseline()
                    self.isDeskSettling = false
                    self.enterOledBlackout()
                } else {
                    self.pollDeskSettle(startedAt: startedAt)
                }
            }
        }
        oledSleepWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    private func pollDeskSettle(startedAt: Date) {
        guard phase == .focusing, selectedMode == .deskLock, !isShieldLocked else { return }
        let elapsed = Date().timeIntervalSince(startedAt)
        let still = gyroMagRadS <= 0.35 && accelDeltaG <= 0.12
        if still || elapsed >= 4.2 {
            motionTracker.calibrateBaseline()
            isDeskSettling = false
            enterOledBlackout()
            return
        }
        let next = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.pollDeskSettle(startedAt: startedAt) }
        }
        oledSleepWorkItem = next
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: next)
    }

    private func enterOledBlackout() {
        isOledSleep = true
        if savedBrightness == nil {
            savedBrightness = UIScreen.main.brightness
        }
        UIScreen.main.brightness = 0.01
    }

    private func wakeFromOledBlackout() {
        isOledSleep = false
        if let saved = savedBrightness {
            UIScreen.main.brightness = saved
            savedBrightness = nil
        }
    }

    func handleScenePhaseChange(_ newPhase: ScenePhase) {
        isAppBackgrounded = (newPhase == .background || newPhase == .inactive)
        if !isAppBackgrounded {
            liveActivityManager.cancelBackgroundAlertLoop()
            syncPenaltyFromDistractedElapsed()
            if selectedMode != .deskLock && motionTracker.isTracking {
                motionTracker.stopTracking()
            }
        }
        guard phase == .focusing, !isShieldLocked else { return }
        if isAppBackgrounded {
            if selectedMode == .handheld && allowSwitchForReading {
                return
            }
            // Temporarily engage gyroscope when leaving the app so Dynamic Island eyeball can sample phone tilt without affecting camera-only telemetry.
            if !motionTracker.isTracking {
                motionTracker.startTracking()
            }
            Task {
                await ingestSensorSnapshot(
                    yawDeg: yawDeg,
                    pitchDeg: pitchDeg,
                    gyroMagRadS: gyroMagRadS,
                    tiltDeltaDeg: tiltDeltaDeg,
                    faceDetected: faceDetected,
                    accelDeltaG: accelDeltaG,
                    foregroundApp: "APP_SWITCHED_AWAY"
                )
            }
        }
    }

    func syncPenaltyFromDistractedElapsed(at referenceDate: Date = Date()) {
        guard isShieldLocked, let since = distractedSince else { return }
        let elapsed = max(0, referenceDate.timeIntervalSince(since))
        let levelFromTime = AbyssPenaltyPolicy.angerLevel(forDistractedElapsed: elapsed)
        if levelFromTime > peakAngerLevel {
            peakAngerLevel = levelFromTime
            activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: peakAngerLevel)
            updateCoolingVisualLevel()
        }
    }

    private func updateCoolingVisualLevel() {
        let progress = activeRequiredUnlockSeconds > 0
            ? min(1.0, sustainedUnlockSeconds / activeRequiredUnlockSeconds)
            : 1.0
        coolingAngerLevel = AbyssPenaltyPolicy.coolingAngerLevel(peakAnger: peakAngerLevel, recoveryProgress: progress)
    }

    var requiresPettingToUnlock: Bool {
        AbyssPenaltyPolicy.requiresPetting(forAngerLevel: peakAngerLevel)
    }

    func canAdvanceRecoveryNow(now: Date = Date()) -> Bool {
        guard !isAppBackgrounded else { return false }
        let petActive = isPettingWithinGrace(now: now)
        if requiresPettingToUnlock {
            return petActive
        }
        return isPhysicalRecoverySteady || petActive
    }

    func isPettingWithinGrace(now: Date = Date()) -> Bool {
        if isPettingEye { return true }
        guard let lastStroke = lastPetStrokeAt else { return false }
        return now.timeIntervalSince(lastStroke) <= 0.95
    }

    /// Processes touch sample incrementally: static hold without real movement (>= 6pt delta) never triggers petting.
    @discardableResult
    func processPetTouchSample(location: CGPoint, minimumStep: CGFloat = 6.0, at now: Date = Date()) -> Bool {
        guard phase == .focusing, isShieldLocked else { return false }
        guard let prev = lastPetTouchPoint else {
            lastPetTouchPoint = location
            return false
        }
        let stepDist = hypot(location.x - prev.x, location.y - prev.y)
        guard stepDist >= minimumStep else {
            return false
        }
        lastPetTouchPoint = location
        isStationaryPressDuringPet = false
        registerEyeballPetStroke(at: now)
        return true
    }

    func markStationaryPressWarning() {
        guard phase == .focusing, isShieldLocked else { return }
        if !isPettingEye {
            isStationaryPressDuringPet = true
        }
    }

    func registerEyeballPetStroke(at now: Date = Date()) {
        guard phase == .focusing, isShieldLocked else { return }
        lastPetStrokeAt = now
        isPettingEye = true
        isStationaryPressDuringPet = false
        petDebounceWorkItem?.cancel()
        if hapticsEnabled && now.timeIntervalSince(lastPetHapticAt) >= 0.45 {
            lastPetHapticAt = now
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.isPettingEye = false
                // If finger paused too long on screen while holding down, stop grace so motionless pressing cannot cheese recovery.
                if self.lastPetTouchPoint != nil {
                    self.lastPetStrokeAt = nil
                    self.isStationaryPressDuringPet = true
                }
            }
        }
        petDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48, execute: work)
    }

    func endEyeballPet() {
        petDebounceWorkItem?.cancel()
        petDebounceWorkItem = nil
        isPettingEye = false
        isStationaryPressDuringPet = false
        lastPetTouchPoint = nil
    }

    func endSession() {
        isSessionActive = false
        isAppBackgrounded = false
        isShieldLocked = false
        isJoyful = false
        isDeskSettling = false
        showDynamicIslandPopup = false
        isPettingEye = false
        isStationaryPressDuringPet = false
        lastPetStrokeAt = nil
        lastPetTouchPoint = nil
        petDebounceWorkItem?.cancel()
        distractedSince = nil
        peakAngerLevel = 1
        coolingAngerLevel = 1
        activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 1)
        oledSleepWorkItem?.cancel()
        wakeFromOledBlackout()
        UIApplication.shared.isIdleTimerDisabled = false
        liveActivityManager.endFocusActivity(avgScore: averageFocusScore)
        phase = .setup
        cancelExitHold()
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        idleScanTimer?.invalidate()
        idleScanTimer = nil
        arKitTracker.stopTracking()
        motionTracker.stopTracking()
        appendLog(state: gazeState, score: focusScore, level: oppressionLevel, message: "專注場次結束，平均專注度 \(String(format: "%.1f", averageFocusScore))")
    }

    private func startIdleScanTimer() {
        idleScanTimer?.invalidate()
        idleScanTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.phase == .focusing, !self.isShieldLocked, !self.isOledSleep else { return }
                guard !self.arKitTracker.isTrackingActive && !self.motionTracker.isTracking else { return }
                let t = Date().timeIntervalSinceReferenceDate
                self.yawDeg = sin(t * 0.6) * 8.0
                self.pitchDeg = cos(t * 0.42) * 5.0
            }
        }
    }

    // MARK: - 2.5s Long Press Anywhere to End Focus Mode

    func beginExitHold() {
        guard phase == .focusing, !isHoldingToExit else { return }
        isHoldingToExit = true
        holdToExitProgress = 0.0
        exitHoldStart = Date()
        exitHoldTimer?.invalidate()

        exitHoldTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isHoldingToExit, let start = self.exitHoldStart else { return }
                let elapsed = Date().timeIntervalSince(start)
                let pct = min(1.0, elapsed / 2.5)
                self.holdToExitProgress = pct
                if pct >= 1.0 {
                    if self.hapticsEnabled {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    self.endSession()
                }
            }
        }
    }

    func cancelExitHold() {
        isHoldingToExit = false
        holdToExitProgress = 0.0
        exitHoldStart = nil
        exitHoldTimer?.invalidate()
        exitHoldTimer = nil
    }

    func ingestSensorSnapshot(
        yawDeg: Double,
        pitchDeg: Double,
        gyroMagRadS: Double,
        tiltDeltaDeg: Double,
        faceDetected: Bool,
        accelDeltaG: Double = 0.0,
        foregroundApp: String? = nil
    ) async {
        self.yawDeg = yawDeg
        self.pitchDeg = pitchDeg
        self.gyroMagRadS = gyroMagRadS
        self.tiltDeltaDeg = tiltDeltaDeg
        self.accelDeltaG = accelDeltaG
        self.faceDetected = faceDetected
        await submitTelemetry(foregroundApp: foregroundApp)
    }

    func submitTelemetry(foregroundApp: String? = nil) async {
        guard isSessionActive, phase == .focusing, !isShieldLocked, !isDeskSettling else { return }
        let previousState = gazeState

        if useRemoteBackend, let sid = sessionId, !sid.hasPrefix("local-") {
            let req = GazeTelemetryRequest(
                sessionId: sid,
                platform: .ios,
                yawDeg: yawDeg,
                pitchDeg: pitchDeg,
                foregroundApp: foregroundApp,
                gyroMagRadS: gyroMagRadS,
                tiltDeltaDeg: tiltDeltaDeg,
                accelDeltaG: accelDeltaG
            )
            if let res = try? await apiClient.sendTelemetry(req) {
                applyTelemetryResult(
                    state: res.gazeState,
                    score: res.focusScore,
                    level: res.oppressionLevel,
                    intervention: res.intervention,
                    previousState: previousState
                )
                return
            }
        }

        let analysis = LocalGazeEngine.analyzeGazeMetrics(
            yawDeg: yawDeg,
            pitchDeg: pitchDeg,
            foregroundApp: foregroundApp,
            blockedApps: blockedApps,
            gyroMagRadS: gyroMagRadS,
            tiltDeltaDeg: tiltDeltaDeg,
            faceDetected: faceDetected,
            accelDeltaG: accelDeltaG,
            focusMode: selectedMode,
            allowedReadingApps: allowedReadingApps,
            eyeCount: eyeCount
        )
        let cmd = LocalGazeEngine.buildInterventionCommand(
            platform: .ios,
            gazeState: analysis.gazeState,
            unlockSeconds: unlockGazeSeconds,
            reason: analysis.reason
        )
        applyTelemetryResult(
            state: analysis.gazeState,
            score: analysis.focusScore,
            level: analysis.oppressionLevel,
            intervention: cmd,
            previousState: previousState
        )
    }

    private func applyTelemetryResult(
        state: GazeState,
        score: Int,
        level: Int,
        intervention: InterventionCommand,
        previousState: GazeState
    ) {
        totalFrames += 1
        scoreSum += score
        averageFocusScore = (Double(scoreSum) / Double(totalFrames) * 10).rounded() / 10

        gazeState = state
        focusScore = score
        oppressionLevel = level

        if state == .distracted {
            distractionCount += 1
            oledSleepWorkItem?.cancel()
            wakeFromOledBlackout()
            isShieldLocked = true
            isJoyful = false
            isPettingEye = false
            if distractedSince == nil {
                distractedSince = Date()
                peakAngerLevel = 1
                coolingAngerLevel = 1
                activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 1)
            }
            lastInterventionReason = intervention.reason
            let shortBubble = shortIslandMessage(for: intervention.reason)
            dynamicIslandSpeech = shortBubble
            showDynamicIslandPopup = true
            let currentSince = distractedSince
            liveActivityManager.updateFocusActivity(
                mood: "ANGRY",
                modeTitle: selectedMode.title,
                focusScore: score,
                speechBubble: shortBubble,
                isAngryAlert: true,
                popDynamicIslandAlert: true,
                yawDeg: motionTracker.isTracking ? (motionTracker.tiltYawDeg * 1.1) : yawDeg,
                pitchDeg: motionTracker.isTracking ? (motionTracker.tiltPitchDeg * 1.1) : pitchDeg,
                angerLevel: peakAngerLevel,
                distractedSince: currentSince,
                onEscalatedStage: { [weak self] stage in
                    guard let self else { return }
                    if stage > self.peakAngerLevel {
                        self.peakAngerLevel = stage
                        self.activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: stage)
                        self.updateCoolingVisualLevel()
                    }
                },
                shouldKeepBackgroundReAlerting: { [weak self] in
                    guard let self else { return false }
                    return self.isAppBackgrounded && self.isShieldLocked && self.phase == .focusing
                },
                angleProvider: { [weak self] in
                    guard let self else { return (0, 0) }
                    if self.motionTracker.isTracking {
                        return (self.motionTracker.tiltYawDeg * 1.1, self.motionTracker.tiltPitchDeg * 1.1)
                    }
                    return (self.yawDeg, self.pitchDeg)
                }
            )
            startAutoRecoveryLoop()
        } else if state == .drifting {
            wakeFromOledBlackout()
            lastInterventionReason = intervention.reason
            liveActivityManager.updateFocusActivity(
                mood: "CURIOUS",
                modeTitle: selectedMode.title,
                focusScore: score,
                speechBubble: intervention.reason,
                isAngryAlert: false,
                popDynamicIslandAlert: false,
                yawDeg: yawDeg,
                pitchDeg: pitchDeg
            )
        } else if !isOledSleep && selectedMode != .deskLock {
            lastInterventionReason = ""
        }

        if let islandRaw = intervention.dynamicIslandStatus,
           let island = DynamicIslandStatus(rawValue: islandRaw) {
            dynamicIslandStatus = island
        }

        if state != previousState || state == .distracted {
            appendLog(state: state, score: score, level: level, message: intervention.reason)
            triggerHapticsIfNeeded(for: state)
        }
    }

    private func shortIslandMessage(for reason: String) -> String {
        if reason.contains("切換") { return "快回來專注！" }
        if reason.contains("拿起") || reason.contains("移動") { return "別拿手機！" }
        if reason.contains("閱讀軟體") { return "禁止開別的！" }
        return "快回來專注！"
    }

    private func startAutoRecoveryLoop() {
        recoveryTimer?.invalidate()
        sustainedUnlockSeconds = 0.0
        recoveryTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isShieldLocked, self.phase == .focusing else { return }
                let canCalmDown = self.canAdvanceRecoveryNow()
                guard canCalmDown else {
                    self.sustainedUnlockSeconds = 0.0
                    self.syncPenaltyFromDistractedElapsed()
                    self.updateCoolingVisualLevel()
                    return
                }
                self.sustainedUnlockSeconds = min(self.activeRequiredUnlockSeconds, self.sustainedUnlockSeconds + 0.1)
                self.updateCoolingVisualLevel()
                if self.sustainedUnlockSeconds >= self.activeRequiredUnlockSeconds {
                    self.completeUnlock()
                }
            }
        }
    }

    func completeUnlock() {
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        isShieldLocked = false
        showDynamicIslandPopup = false
        isPettingEye = false
        isStationaryPressDuringPet = false
        lastPetStrokeAt = nil
        lastPetTouchPoint = nil
        petDebounceWorkItem?.cancel()
        distractedSince = nil
        peakAngerLevel = 1
        coolingAngerLevel = 1
        activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 1)
        sustainedUnlockSeconds = 0.0
        liveActivityManager.updateFocusActivity(
            mood: "JOYFUL",
            modeTitle: selectedMode.title,
            focusScore: 100,
            speechBubble: "歸位完成，繼續專注！",
            isAngryAlert: false,
            popDynamicIslandAlert: false,
            yawDeg: 0,
            pitchDeg: 0
        )
        if selectedMode != .deskLock && motionTracker.isTracking {
            motionTracker.stopTracking()
        }
        yawDeg = 0.0
        pitchDeg = 0.0
        gyroMagRadS = 0.0
        tiltDeltaDeg = 0.0
        accelDeltaG = 0.0
        faceDetected = true
        motionTracker.calibrateBaseline()
        gazeState = .focused
        isJoyful = true
        focusScore = 100
        oppressionLevel = 0
        dynamicIslandStatus = .focusing
        lastInterventionReason = selectedMode == .deskLock ? "表現很好，螢幕即將再次熄滅進入省電監控" : ""
        appendLog(state: .focused, score: 100, level: 0, message: "護盾解除成功（多感測回歸驗證通過）")

        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }

        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            self.isJoyful = false
            self.scheduleOledBlackoutIfDeskLock()
        }
    }

    private func triggerHapticsIfNeeded(for state: GazeState) {
        guard hapticsEnabled else { return }
        switch state {
        case .focused:
            break
        case .drifting:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .distracted:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func appendLog(state: GazeState, score: Int, level: Int, message: String) {
        let entry = TelemetryEventLog(
            timestamp: Date(),
            gazeState: state,
            focusScore: score,
            oppressionLevel: level,
            message: message
        )
        eventLogs.insert(entry, at: 0)
        if eventLogs.count > 40 {
            eventLogs.removeLast(eventLogs.count - 40)
        }
    }
}
