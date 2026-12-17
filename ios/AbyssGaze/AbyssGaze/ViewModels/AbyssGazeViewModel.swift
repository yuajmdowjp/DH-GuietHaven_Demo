import Combine
import Foundation
import SwiftUI
import UIKit
import WidgetKit

enum FocusAppPhase: Equatable {
    case setup
    case calibrating
    case focusing
    case victory
}

enum ContractTrack: String, CaseIterable {
    case solo
    case coFocus
}

enum CoFocusActiveDisplayMode: String, CaseIterable {
    case grid
    case eye
}

@MainActor
final class AbyssGazeViewModel: ObservableObject {
    // MARK: - App Phase, Contract & Mode
    @Published var phase: FocusAppPhase = .setup
    @Published var selectedMode: FocusMode = .deskLock {
        didSet { applyFocusModeCompatibility() }
    }
    @Published var contractTrack: ContractTrack = .solo
    @Published var isSessionActive: Bool = false
    @Published var sessionId: String?
    @Published var userId: String = "ios_panopticon_user"
    @Published var targetMinutes: Int = 45
    @Published var taskTitle: String = ""
    @Published var unlockGazeSeconds: Double = 5.0
    @Published var blockedApps: [String] = LocalGazeEngine.defaultBlockedApps
    @Published var allowedReadingApps: [String] = ["com.apple.iBooks", "com.amazon.Lassen"]
    @Published var allowSwitchForReading: Bool = false

    // MARK: - P0 Retention, Contract Countdown & Safety Valves
    @Published var userProfile: AbyssUserProfile
    @Published var contractTotalSeconds: Int = 45 * 60
    @Published var contractRemainingSeconds: Int = 45 * 60
    @Published var isBlinkResting: Bool = false
    @Published var blinkRestRemainingSec: Int = 0
    @Published var isForgivenessActive: Bool = false
    @Published var forgivenessRemainingSec: Int = 0
    @Published var victoryRecord: FocusSessionRecord? = nil
    @Published var victoryPetBonusCount: Int = 0
    @Published var victoryBonusXp: Int = 0
    @Published var victoryIsPetting: Bool = false
    @Published var setupStatusBanner: String = ""
    @Published var requestedSetupTab: Int? = nil
    @Published var requestedDirectDurationStep: Bool = false

    // MARK: - P1 & P2 Sanctuary, Co-Focus & Shield Fail-Safe
    @Published var isDrowsyNow: Bool = false
    @Published var coFocusRoom: CoFocusRoomResponse? = nil
    @Published var myRoomMemberId: String? = nil
    @Published var coFocusDisplayName: String = "我"
    @Published var coFocusInputCode: String = ""
    @Published var coFocusStatusBanner: String = ""
    @Published var coFocusSimulatedPeerDistracted: Bool = false
    @Published var coFocusCameraEnabled: Bool = false
    @Published var coFocusSelectedSpotlightId: String? = nil
    @Published var coFocusActiveDisplay: CoFocusActiveDisplayMode = .grid
    @Published var isStandByTouchGuardLocked: Bool = false
    @Published var silentCoFocusEnabled: Bool = false
    @Published var isSilentCoFocusPeekExpanded: Bool = false
    @Published var pendingCoFocusSyncInvite: CoFocusSyncInvitation? = nil
    @Published var pendingDeepLinkPrompt: String? = nil

    var effectiveSilentPeerCount: Int {
        if let room = coFocusRoom {
            return max(1, room.members.filter(\.isOnline).count)
        }
        return silentCoFocusEnabled ? 3 : 0
    }

    var silentCoFocusMemberSummary: String {
        if let room = coFocusRoom {
            let peers = room.members.filter { $0.memberId != myRoomMemberId }
            let names = peers.prefix(2).map { $0.displayName.components(separatedBy: " · ").first ?? $0.displayName }
            if names.isEmpty {
                return "正在低壓靜音共學座艙專注中"
            }
            return "\(names.joined(separator: "、")) 等 \(room.members.count) 人正安靜翻書陪伴"
        }
        return "阿琳、凱文、Momo 等 3 人正靜音微光伴讀中"
    }

    var isRoomHost: Bool {
        guard let room = coFocusRoom, let myId = myRoomMemberId else { return true }
        return room.hostMemberId == myId
    }

    var isCoFocusActiveSession: Bool {
        phase == .focusing && contractTrack == .coFocus && coFocusRoom != nil
    }

    let shieldBridge = ScreenTimeShieldBridge()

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
    @Published var isNaturalBlinking: Bool = false
    @Published var isEyePoked: Bool = false
    @Published var eyePokeDirection: Double = 0.0
    @Published var eyePokeCount: Int = 0
    @Published var calmInteractionMessage: String = ""
    @Published var headResonanceTiltDeg: Double = 0.0
    @Published var isRestraintEasterEggActive: Bool = false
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
    private let profileDefaults: UserDefaults
    private var scoreSum: Int = 0
    private var elapsedContractSeconds: Int = 0
    private var activeTrigger: AbyssDistractionTrigger = .gazeAway
    private var contractTimer: Timer?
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
    private var victoryPetTouchPoint: CGPoint? = nil
    private var victoryPetDebounceWorkItem: DispatchWorkItem?
    private var lastPetHapticAt: Date = .distantPast
    private var lastStrokeSampleAt: Date = .distantPast
    private var lastCalmPetMessageAt: Date = .distantPast
    private var naturalBlinkWorkItem: DispatchWorkItem?
    private var naturalBlinkCloseWorkItem: DispatchWorkItem?
    private var pokeClearWorkItem: DispatchWorkItem?
    private var interactionMessageWorkItem: DispatchWorkItem?
    private var headResonanceWorkItem: DispatchWorkItem?
    private var restraintResetWorkItem: DispatchWorkItem?
    private var headResonanceDetector = FocusHeadResonanceDetector()
    private var coFocusSyncTimer: Timer?
    private var coFocusSocketTask: URLSessionWebSocketTask?
    private var activeSyncedRoomStartAtIso: String? = nil
    private var cancellables = Set<AnyCancellable>()

    var contractProgress: Double {
        guard contractTotalSeconds > 0 else { return 0.0 }
        return min(1.0, max(0.0, Double(contractTotalSeconds - contractRemainingSeconds) / Double(contractTotalSeconds)))
    }

    var canUseBlinkBreak: Bool {
        phase == .focusing && selectedMode.usesCamera && !isShieldLocked && !isBlinkResting && !isForgivenessActive
    }

    var canUseForgivenessPass: Bool {
        phase == .focusing && !isForgivenessActive && userProfile.weeklyForgivenessPasses > 0
    }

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

    init(
        apiClient: AbyssGazeAPIClient = AbyssGazeAPIClient(),
        profileDefaults: UserDefaults = AbyssGazeSharedState.store
    ) {
        self.apiClient = apiClient
        self.profileDefaults = profileDefaults
        let reconciled = AbyssStandByEngine.reconcileForAppForeground(in: profileDefaults)
        self.userProfile = reconciled.profile
        self.isDrowsyNow = AbyssRetentionPolicy.isDrowsyRecall(reconciled.profile)
        if reconciled.standByState.source == "standby" && reconciled.standByState.phase == .idle {
            self.targetMinutes = reconciled.standByState.targetMinutes
        }
        shieldBridge.refreshStatus()
        if reconciled.standByState.source != "standby" || reconciled.standByState.phase == .idle {
            syncIdleStandBySnapshot()
        }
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
            if self.isShieldLocked {
                _ = self.evaluateDeskSelfRestraintIfPutBack()
                return
            }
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

    var backendEndpointWarning: String {
        let trimmed = backendURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "請輸入有效的 HTTPS 後端網址" }
        if AbyssBackendEndpointPolicy.validatedHTTPBaseURL(from: trimmed) == nil {
            return "基於傳輸安全，僅接受 https://（開發模式僅限 127.0.0.1 / localhost）"
        }
        return ""
    }

    func checkBackendHealth() async {
        backendReachable = await apiClient.checkHealth()
    }

    func startFocusFlow(skipCalibrationDelay: Bool = false, targetSecondsOverride: Int? = nil) async {
        userProfile = AbyssGazeSharedState.loadProfile(from: profileDefaults)
        isDrowsyNow = false
        setupStatusBanner = ""
        shieldBridge.checkFailSafeTimeout()
        isAppBackgrounded = false
        liveActivityManager.requestNotificationPermissionIfNeeded()

        var effectiveSecondsOverride = targetSecondsOverride
        if contractTrack == .coFocus {
            if coFocusRoom == nil {
                let cleanTask = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                await createCoFocusRoom(
                    roomTitle: cleanTask.isEmpty ? "深夜衝刺自習室" : cleanTask,
                    targetMin: targetMinutes
                )
            }
            if var room = coFocusRoom {
                if !isRoomHost {
                    targetMinutes = AbyssCoFocusSyncMath.clampedTargetMinutes(room.targetMinutes)
                    if taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !room.taskTitle.isEmpty {
                        taskTitle = room.taskTitle
                    }
                } else if room.sessionStatus != "ACTIVE" {
                    if useRemoteBackend,
                       let memberId = myRoomMemberId,
                       let synced = try? await apiClient.startRoomSync(
                           code: room.roomCode,
                           payload: RoomSyncStartRequest(hostMemberId: memberId)
                       ) {
                        coFocusRoom = synced
                        room = synced
                    } else {
                        room.sessionStatus = "ACTIVE"
                        room.startedAt = ISO8601DateFormatter().string(from: Date())
                        coFocusRoom = room
                    }
                }
                coFocusActiveDisplay = silentCoFocusEnabled ? .eye : .grid
                if let startedAt = room.startedAt,
                   !AbyssCoFocusSyncMath.isExpiredSyncedStart(targetMinutes: room.targetMinutes, startedAtIso: startedAt) {
                    activeSyncedRoomStartAtIso = startedAt
                    if effectiveSecondsOverride == nil {
                        effectiveSecondsOverride = max(
                            5,
                            AbyssCoFocusSyncMath.syncedRemainingSeconds(
                                targetMinutes: room.targetMinutes,
                                startedAtIso: startedAt
                            )
                        )
                    }
                }
            }
        }

        totalFrames = 0
        distractionCount = 0
        scoreSum = 0
        averageFocusScore = 100.0
        elapsedContractSeconds = 0
        let resolvedTotal = effectiveSecondsOverride ?? max(60, targetMinutes * 60)
        contractTotalSeconds = resolvedTotal
        contractRemainingSeconds = resolvedTotal
        victoryRecord = nil
        victoryPetBonusCount = 0
        victoryBonusXp = 0
        victoryIsPetting = false
        victoryPetTouchPoint = nil
        victoryPetDebounceWorkItem?.cancel()
        isOledSleep = false
        isBlinkResting = false
        blinkRestRemainingSec = 0
        isForgivenessActive = false
        forgivenessRemainingSec = 0
        isStandByTouchGuardLocked = false
        isSilentCoFocusPeekExpanded = false
        resetShieldAndPettingState()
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
        let modeBadge = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? selectedMode.title
            : taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        liveActivityManager.startFocusActivity(modeTitle: modeBadge, irisStyleId: userProfile.equippedIrisId)
        syncStandByState(
            standByPhase: .focusing,
            mood: "IDLE",
            modeTitle: modeBadge,
            focusScore: 100,
            speechBubble: "專注守護進行中",
            focusStartDate: Date(),
            focusEndDate: Date().addingTimeInterval(TimeInterval(contractRemainingSeconds))
        )
        syncCoFocusHeartbeat()
        appendLog(state: .focused, score: 100, level: 0, message: "專注契約啟動 (\(sessionId ?? "-")) · 目標 \(targetMinutes) 分鐘")
        startIdleScanTimer()
        startContractTimer()
        scheduleNextNaturalBlink(after: 3.4)
        if skipDeskSettle {
            isDeskSettling = false
        } else {
            scheduleOledBlackoutIfDeskLock()
        }
    }

    private func resetShieldAndPettingState() {
        isShieldLocked = false
        showDynamicIslandPopup = false
        sustainedUnlockSeconds = 0.0
        distractedSince = nil
        peakAngerLevel = 1
        coolingAngerLevel = 1
        activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 1)
        isPettingEye = false
        isStationaryPressDuringPet = false
        isNaturalBlinking = false
        isEyePoked = false
        eyePokeDirection = 0.0
        eyePokeCount = 0
        calmInteractionMessage = ""
        headResonanceTiltDeg = 0.0
        isRestraintEasterEggActive = false
        headResonanceDetector.reset()
        lastPetStrokeAt = nil
        lastStrokeSampleAt = .distantPast
        lastPetTouchPoint = nil
        petDebounceWorkItem?.cancel()
        pokeClearWorkItem?.cancel()
        interactionMessageWorkItem?.cancel()
        headResonanceWorkItem?.cancel()
        restraintResetWorkItem?.cancel()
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
            reconcileStandByInteractions()
            if selectedMode != .deskLock && motionTracker.isTracking {
                motionTracker.stopTracking()
            }
        }
        guard phase == .focusing, !isShieldLocked, !isForgivenessActive, !isBlinkResting else { return }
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

    func updateInterfaceOrientation(_ orientation: UIInterfaceOrientation) {
        arKitTracker.updateInterfaceOrientation(orientation)
    }

    var shouldAllowNaturalBlink: Bool {
        phase == .focusing
            && !isShieldLocked
            && !isBlinkResting
            && !isJoyful
            && !isOledSleep
            && !isPettingEye
            && !isEyePoked
            && !isForgivenessActive
            && gazeState != .distracted
    }

    /// Schedules natural endogenous blinks (~4.3s–6.8s) per Ruhland et al. (2015) eye kinematics,
    /// avoiding unblinking stares while never firing during angry lock, rest, poke, or petting.
    func scheduleNextNaturalBlink(after delayOverride: TimeInterval? = nil) {
        naturalBlinkWorkItem?.cancel()
        guard phase == .focusing else { return }
        let delay = delayOverride ?? TimeInterval.random(in: 4.3...6.8)
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.phase == .focusing else { return }
                if self.shouldAllowNaturalBlink {
                    self.triggerNaturalBlinkOnce()
                } else {
                    self.scheduleNextNaturalBlink(after: 2.2)
                }
            }
        }
        naturalBlinkWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @discardableResult
    func triggerNaturalBlinkOnce(allowFollowUp: Bool = true) -> Bool {
        guard shouldAllowNaturalBlink else { return false }
        naturalBlinkCloseWorkItem?.cancel()
        isNaturalBlinking = true
        let closeWork = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.isNaturalBlinking = false
                guard self.phase == .focusing else { return }
                if allowFollowUp && Double.random(in: 0...1) < 0.18 {
                    self.scheduleNextNaturalBlink(after: 0.24)
                } else {
                    self.scheduleNextNaturalBlink()
                }
            }
        }
        naturalBlinkCloseWorkItem = closeWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: closeWork)
        return true
    }

    /// Processes touch sample incrementally: static hold without real movement (>= 6pt delta) never triggers petting.
    /// Works both to soothe an angry locked eye and as affectionate calm petting during focus.
    @discardableResult
    func processPetTouchSample(location: CGPoint, minimumStep: CGFloat = 6.0, at now: Date = Date()) -> Bool {
        guard phase == .focusing, !isOledSleep, !isBlinkResting else { return false }
        guard let prev = lastPetTouchPoint else {
            lastPetTouchPoint = location
            lastStrokeSampleAt = now
            return false
        }
        let stepDist = hypot(location.x - prev.x, location.y - prev.y)
        guard stepDist >= minimumStep else {
            return false
        }
        let dt = max(0.016, now.timeIntervalSince(lastStrokeSampleAt))
        let velocityPtPerSec = Double(stepDist) / dt
        lastPetTouchPoint = location
        lastStrokeSampleAt = now
        isStationaryPressDuringPet = false
        registerEyeballPetStroke(velocityPtPerSec: velocityPtPerSec, at: now)
        return true
    }

    func markStationaryPressWarning() {
        guard phase == .focusing, isShieldLocked else { return }
        if !isPettingEye {
            isStationaryPressDuringPet = true
        }
    }

    func registerEyeballPetStroke(velocityPtPerSec: Double = 220.0, at now: Date = Date()) {
        guard phase == .focusing, !isOledSleep, !isBlinkResting else { return }
        pokeClearWorkItem?.cancel()
        isEyePoked = false
        naturalBlinkCloseWorkItem?.cancel()
        isNaturalBlinking = false
        lastPetStrokeAt = now
        isPettingEye = true
        isStationaryPressDuringPet = false
        petDebounceWorkItem?.cancel()
        if isShieldLocked {
            AbyssHapticsAndAudioEngine.shared.playAngerCalmingTextureStroke(
                velocityPtPerSec: velocityPtPerSec,
                angerLevel: coolingAngerLevel,
                enabled: hapticsEnabled,
                at: now
            )
        } else if hapticsEnabled && now.timeIntervalSince(lastPetHapticAt) >= 0.45 {
            lastPetHapticAt = now
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        if !isShieldLocked && now.timeIntervalSince(lastCalmPetMessageAt) >= 2.2 {
            lastCalmPetMessageAt = now
            setCalmInteractionMessage("呼嚕… 被溫柔摸摸頭好安心，繼續專注 💛", duration: 2.6)
        }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.isPettingEye = false
                // If finger paused too long on screen while holding down in angry lock, stop grace so motionless pressing cannot cheese recovery.
                if self.isShieldLocked, self.lastPetTouchPoint != nil {
                    self.lastPetStrokeAt = nil
                    self.isStationaryPressDuringPet = true
                }
            }
        }
        petDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48, execute: work)
    }

    /// Playful startled reaction when the user quickly taps/pokes the orb instead of gently stroking it.
    func triggerEyePoke(at location: CGPoint, stageSize: CGSize = CGSize(width: 390, height: 844)) {
        guard phase == .focusing, !isOledSleep, !isBlinkResting else { return }
        if isStandByTouchGuardLocked && !isShieldLocked {
            cancelExitHold()
            if hapticsEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            setCalmInteractionMessage("💧 防誤觸鎖保護中 · 輕觸已防護（長按守護鎖解除）", duration: 2.0)
            return
        }
        cancelExitHold()
        naturalBlinkCloseWorkItem?.cancel()
        isNaturalBlinking = false
        isPettingEye = false
        eyePokeCount += 1

        let halfW = max(120.0, stageSize.width * 0.35)
        var rawDir = Double((location.x - stageSize.width * 0.5) / halfW)
        if abs(rawDir) < 0.14 {
            rawDir = eyePokeCount.isMultiple(of: 2) ? 0.65 : -0.65
        }
        eyePokeDirection = min(1.0, max(-1.0, rawDir))

        if isShieldLocked {
            if hapticsEnabled {
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            }
            setCalmInteractionMessage("別戳！正在生氣，用滑的「摸摸頭」才會消氣 💢", duration: 1.8)
            return
        }

        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        }
        isEyePoked = true
        pokeClearWorkItem?.cancel()
        let clearPoke = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.isEyePoked = false
            }
        }
        pokeClearWorkItem = clearPoke
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.75, execute: clearPoke)

        let pokeCopy: String
        switch eyePokeCount % 3 {
        case 1: pokeCopy = "哎唷！不要突然戳眼睛啦 ❗"
        case 2: pokeCopy = "被偷戳了一下… 我還在盯著你專注 👀"
        default: pokeCopy = "喂喂！摸摸頭可以，一直戳會害羞的 ⚡"
        }
        setCalmInteractionMessage(pokeCopy, duration: 3.0)
    }

    func setCalmInteractionMessage(_ message: String, duration: TimeInterval) {
        interactionMessageWorkItem?.cancel()
        calmInteractionMessage = message
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.calmInteractionMessage = ""
            }
        }
        interactionMessageWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func endEyeballPet() {
        petDebounceWorkItem?.cancel()
        petDebounceWorkItem = nil
        isPettingEye = false
        isStationaryPressDuringPet = false
        lastPetTouchPoint = nil
    }

    private func stopAllTimersAndSensors() {
        contractTimer?.invalidate()
        contractTimer = nil
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        idleScanTimer?.invalidate()
        idleScanTimer = nil
        oledSleepWorkItem?.cancel()
        naturalBlinkWorkItem?.cancel()
        naturalBlinkCloseWorkItem?.cancel()
        pokeClearWorkItem?.cancel()
        interactionMessageWorkItem?.cancel()
        headResonanceWorkItem?.cancel()
        restraintResetWorkItem?.cancel()
        isNaturalBlinking = false
        isEyePoked = false
        headResonanceTiltDeg = 0.0
        isRestraintEasterEggActive = false
        calmInteractionMessage = ""
        wakeFromOledBlackout()
        cancelExitHold()
        UIApplication.shared.isIdleTimerDisabled = false
        coFocusCameraEnabled = false
        arKitTracker.setCoFocusPortalCapture(enabled: false)
        arKitTracker.stopTracking()
        motionTracker.stopTracking()
    }

    private func endRemoteFocusSessionIfNeeded() {
        guard useRemoteBackend,
              let sid = sessionId,
              !sid.hasPrefix("local-"),
              AbyssBackendEndpointPolicy.isValidSessionIdentifier(sid),
              let token = apiClient.sessionToken else {
            apiClient.sessionToken = nil
            return
        }
        let baseUrl = backendURL
        apiClient.sessionToken = nil
        Task {
            let client = AbyssGazeAPIClient(baseURLString: baseUrl)
            client.sessionToken = token
            _ = try? await client.endSession(sessionId: sid)
        }
    }

    private func startContractTimer() {
        contractTimer?.invalidate()
        contractTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickContractOneSecond()
            }
        }
    }

    func tickContractOneSecond(now: Date = Date()) {
        guard phase == .focusing, isSessionActive else { return }
        if isBlinkResting {
            blinkRestRemainingSec = max(0, blinkRestRemainingSec - 1)
            if blinkRestRemainingSec == 0 {
                endBlinkBreak()
            }
            return
        }
        if isForgivenessActive {
            forgivenessRemainingSec = max(0, forgivenessRemainingSec - 1)
            if forgivenessRemainingSec == 0 {
                endForgivenessPass()
            }
            return
        }
        guard !isShieldLocked else { return }
        elapsedContractSeconds += 1
        contractRemainingSeconds = max(0, contractRemainingSeconds - 1)
        if contractRemainingSeconds == 0 {
            completeContractSuccess(now: now)
        }
    }

    func startBlinkBreak() {
        guard canUseBlinkBreak else { return }
        cancelExitHold()
        isBlinkResting = true
        blinkRestRemainingSec = AbyssRetentionPolicy.blinkBreakDurationSeconds
        lastInterventionReason = "合眼歇息保護雙眼中（視線暫停監控 60 秒）"
        liveActivityManager.updateFocusActivity(
            mood: "RESTING",
            modeTitle: selectedMode.title,
            focusScore: focusScore,
            speechBubble: "合眼歇息中 · 護眼 60s",
            isAngryAlert: false,
            popDynamicIslandAlert: false,
            irisStyleId: userProfile.equippedIrisId
        )
        syncStandByState(
            standByPhase: .resting,
            mood: "RESTING",
            modeTitle: "合眼護眼歇息",
            focusScore: focusScore,
            speechBubble: "合眼歇息中 · 護眼 60s",
            restEndDate: Date().addingTimeInterval(TimeInterval(blinkRestRemainingSec))
        )
        appendLog(state: .focused, score: focusScore, level: 0, message: "啟動合眼歇息 60 秒")
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }

    func endBlinkBreak() {
        guard isBlinkResting else { return }
        isBlinkResting = false
        blinkRestRemainingSec = 0
        lastInterventionReason = ""
        liveActivityManager.updateFocusActivity(
            mood: "IDLE",
            modeTitle: selectedMode.title,
            focusScore: focusScore,
            speechBubble: "歇息完畢，繼續守護契約！",
            isAngryAlert: false,
            popDynamicIslandAlert: false,
            irisStyleId: userProfile.equippedIrisId
        )
        syncStandByState(
            standByPhase: .focusing,
            mood: "IDLE",
            modeTitle: selectedMode.title,
            focusScore: focusScore,
            speechBubble: "歇息完畢，繼續守護契約！",
            focusStartDate: Date(),
            focusEndDate: Date().addingTimeInterval(TimeInterval(contractRemainingSeconds))
        )
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    @discardableResult
    func activateForgivenessPass(now: Date = Date()) -> Bool {
        guard canUseForgivenessPass else { return false }
        let outcome = AbyssRetentionPolicy.consumeForgivenessPass(from: userProfile, now: now)
        guard outcome.granted else { return false }
        userProfile = outcome.profile
        AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)

        cancelExitHold()
        recoveryTimer?.invalidate()
        recoveryTimer = nil
        resetShieldAndPettingState()
        shieldBridge.emergencyResetAllShields(reason: "豁免暫離安全釋放")
        oledSleepWorkItem?.cancel()
        wakeFromOledBlackout()
        isBlinkResting = false
        blinkRestRemainingSec = 0

        isForgivenessActive = true
        forgivenessRemainingSec = AbyssRetentionPolicy.forgivenessWindowSeconds
        gazeState = .focused
        oppressionLevel = 0
        lastInterventionReason = "已啟動豁免緊急暫離 90 秒（連勝安全鎖定中）"

        liveActivityManager.cancelBackgroundAlertLoop()
        liveActivityManager.scheduleForgivenessReturnReminder(
            afterSeconds: TimeInterval(AbyssRetentionPolicy.forgivenessWindowSeconds)
        )
        liveActivityManager.updateFocusActivity(
            mood: "IDLE",
            modeTitle: selectedMode.title,
            focusScore: focusScore,
            speechBubble: "豁免暫離中（保住連勝 90s）",
            isAngryAlert: false,
            popDynamicIslandAlert: false,
            irisStyleId: userProfile.equippedIrisId
        )
        appendLog(state: .focused, score: focusScore, level: 0, message: "消耗 1 張豁免券，安全暫離 90 秒")
        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        return true
    }

    func endForgivenessPass() {
        guard isForgivenessActive else { return }
        isForgivenessActive = false
        forgivenessRemainingSec = 0
        lastInterventionReason = ""
        if selectedMode == .deskLock && !isAppBackgrounded {
            motionTracker.calibrateBaseline()
            scheduleOledBlackoutIfDeskLock()
        }
        if isAppBackgrounded {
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
        } else {
            liveActivityManager.updateFocusActivity(
                mood: "IDLE",
                modeTitle: selectedMode.title,
                focusScore: focusScore,
                speechBubble: "緊急暫離結束，回到契約守護！",
                isAngryAlert: false,
                popDynamicIslandAlert: false,
                irisStyleId: userProfile.equippedIrisId
            )
        }
    }

    func completeContractSuccess(now: Date = Date()) {
        guard phase == .focusing else { return }
        isSessionActive = false
        isBlinkResting = false
        blinkRestRemainingSec = 0
        isForgivenessActive = false
        forgivenessRemainingSec = 0
        isDeskSettling = false
        resetShieldAndPettingState()
        stopAllTimersAndSensors()
        endRemoteFocusSessionIfNeeded()

        let outcome = AbyssRetentionPolicy.applySessionOutcome(
            to: userProfile,
            taskTitle: taskTitle,
            modeRaw: selectedMode.rawValue,
            modeTitle: selectedMode.title,
            targetMinutes: max(1, targetMinutes),
            actualElapsedSeconds: max(contractTotalSeconds, elapsedContractSeconds),
            completed: true,
            averageFocusScore: averageFocusScore,
            distractionCount: distractionCount,
            now: now
        )
        userProfile = outcome.profile
        isDrowsyNow = false
        victoryRecord = outcome.record
        victoryPetBonusCount = 0
        victoryBonusXp = 0
        victoryIsPetting = false
        victoryPetTouchPoint = nil
        AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)
        shieldBridge.emergencyResetAllShields(reason: "契約圓滿完成自動釋放")

        gazeState = .focused
        isJoyful = true
        phase = .victory
        liveActivityManager.endFocusActivity(
            avgScore: averageFocusScore,
            aborted: false,
            irisStyleId: userProfile.equippedIrisId
        )
        syncStandByState(
            standByPhase: .victory,
            mood: "JOYFUL",
            modeTitle: "契約達成！",
            focusScore: Int(averageFocusScore.rounded()),
            speechBubble: "契約達成！點我摸頭 +XP 🎉"
        )
        syncCoFocusHeartbeat()
        appendLog(state: .focused, score: focusScore, level: 0, message: "契約達成！獲得 +\(outcome.record.xpEarned) XP，連勝 \(userProfile.streakDays) 天")
        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    @discardableResult
    func processVictoryPetTouchSample(location: CGPoint, minimumStep: CGFloat = 6.0, now: Date = Date()) -> Bool {
        guard phase == .victory else { return false }
        guard let prev = victoryPetTouchPoint else {
            victoryPetTouchPoint = location
            return false
        }
        let stepDist = hypot(location.x - prev.x, location.y - prev.y)
        guard stepDist >= minimumStep else { return false }
        victoryPetTouchPoint = location
        victoryIsPetting = true
        victoryPetDebounceWorkItem?.cancel()

        if hapticsEnabled && now.timeIntervalSince(lastPetHapticAt) >= 0.4 {
            lastPetHapticAt = now
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }

        if now.timeIntervalSince(lastPetStrokeAt ?? .distantPast) >= 0.55 {
            lastPetStrokeAt = now
            let res = AbyssRetentionPolicy.applyVictoryRewardStroke(
                to: userProfile,
                currentBonusCount: victoryPetBonusCount,
                now: now
            )
            if res.xpAdded > 0 {
                userProfile = res.profile
                victoryPetBonusCount += 1
                victoryBonusXp += res.xpAdded
                AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)
            }
        }

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.victoryIsPetting = false
            }
        }
        victoryPetDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        return true
    }

    func endVictoryPet() {
        victoryPetDebounceWorkItem?.cancel()
        victoryPetDebounceWorkItem = nil
        victoryIsPetting = false
        victoryPetTouchPoint = nil
    }

    func finishVictoryToSetup() {
        endVictoryPet()
        isJoyful = false
        victoryRecord = nil
        setupStatusBanner = "契約已順利結算並存入眼靈記憶"
        syncIdleStandBySnapshot()
        phase = .setup
    }

    func endSession(aborted: Bool = true, now: Date = Date()) {
        isSessionActive = false
        isAppBackgrounded = false
        isJoyful = false
        isDeskSettling = false
        isBlinkResting = false
        blinkRestRemainingSec = 0
        isForgivenessActive = false
        forgivenessRemainingSec = 0
        isStandByTouchGuardLocked = false
        isSilentCoFocusPeekExpanded = false
        resetShieldAndPettingState()
        shieldBridge.emergencyResetAllShields(reason: aborted ? "手動中斷安全釋放" : "契約結束自動釋放")
        stopAllTimersAndSensors()
        endRemoteFocusSessionIfNeeded()
        syncCoFocusHeartbeat()

        if totalFrames > 0 || elapsedContractSeconds > 0 {
            let outcome = AbyssRetentionPolicy.applySessionOutcome(
                to: userProfile,
                taskTitle: taskTitle,
                modeRaw: selectedMode.rawValue,
                modeTitle: selectedMode.title,
                targetMinutes: max(1, targetMinutes),
                actualElapsedSeconds: elapsedContractSeconds,
                completed: !aborted,
                averageFocusScore: averageFocusScore,
                distractionCount: distractionCount,
                now: now
            )
            userProfile = outcome.profile
            AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)
        }

        isDrowsyNow = AbyssRetentionPolicy.isDrowsyRecall(userProfile, now: now)
        setupStatusBanner = aborted ? "本次契約已中斷（未累計連勝）" : ""
        liveActivityManager.endFocusActivity(
            avgScore: averageFocusScore,
            aborted: aborted,
            irisStyleId: userProfile.equippedIrisId
        )
        syncIdleStandBySnapshot()
        phase = .setup
        appendLog(state: gazeState, score: focusScore, level: oppressionLevel, message: "專注契約結束，平均專注度 \(String(format: "%.1f", averageFocusScore))")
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
        foregroundApp: String? = nil,
        at now: Date = Date()
    ) async {
        self.yawDeg = yawDeg
        self.pitchDeg = pitchDeg
        self.gyroMagRadS = gyroMagRadS
        self.tiltDeltaDeg = tiltDeltaDeg
        self.accelDeltaG = accelDeltaG
        self.faceDetected = faceDetected
        if isShieldLocked && selectedMode == .deskLock && foregroundApp == nil {
            _ = evaluateDeskSelfRestraintIfPutBack(at: now)
            return
        }
        await submitTelemetry(foregroundApp: foregroundApp, sampleDate: now)
    }

    func submitTelemetry(foregroundApp: String? = nil, sampleDate: Date = Date()) async {
        guard isSessionActive, phase == .focusing, !isShieldLocked, !isDeskSettling, !isBlinkResting, !isForgivenessActive else { return }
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
                    previousState: previousState,
                    sampleDate: sampleDate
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
            previousState: previousState,
            sampleDate: sampleDate
        )
    }

    private func applyTelemetryResult(
        state: GazeState,
        score: Int,
        level: Int,
        intervention: InterventionCommand,
        previousState: GazeState,
        sampleDate: Date = Date()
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
            headResonanceTiltDeg = 0.0
            if distractedSince == nil {
                distractedSince = sampleDate
                peakAngerLevel = 1
                coolingAngerLevel = 1
                activeRequiredUnlockSeconds = AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: 1)
            }
            let reflectedReason = AbyssDynamicCopy.goalReflectionReason(
                baseReason: intervention.reason,
                taskTitle: taskTitle
            )
            lastInterventionReason = reflectedReason
            let trigger = triggerKind(for: intervention.reason)
            activeTrigger = trigger
            let personalityTone = userProfile.personalityTone
            let capturedTask = taskTitle
            let irisStyle = userProfile.equippedIrisId
            let currentHour = Calendar.current.component(.hour, from: sampleDate)
            let shortBubble = AbyssDynamicCopy.speechBubble(
                trigger: trigger,
                angerLevel: peakAngerLevel,
                distractionCount: distractionCount,
                hourOfDay: currentHour,
                personality: personalityTone,
                taskTitle: capturedTask
            )
            dynamicIslandSpeech = shortBubble
            showDynamicIslandPopup = true
            shieldBridge.enforceShieldIfConfigured(blockedAppsCount: blockedApps.count)
            syncCoFocusHeartbeat()
            let currentSince = distractedSince
            let capturedCount = distractionCount
            let curYaw = motionTracker.isTracking ? (motionTracker.tiltYawDeg * 1.1) : yawDeg
            let curPitch = motionTracker.isTracking ? (motionTracker.tiltPitchDeg * 1.1) : pitchDeg
            syncStandByState(
                standByPhase: .angry,
                mood: "ANGRY",
                modeTitle: selectedMode.title,
                focusScore: score,
                speechBubble: shortBubble,
                yawDeg: curYaw,
                pitchDeg: curPitch,
                angerLevel: peakAngerLevel,
                focusEndDate: Date().addingTimeInterval(TimeInterval(contractRemainingSeconds))
            )
            liveActivityManager.updateFocusActivity(
                mood: "ANGRY",
                modeTitle: selectedMode.title,
                focusScore: score,
                speechBubble: shortBubble,
                isAngryAlert: true,
                popDynamicIslandAlert: true,
                yawDeg: curYaw,
                pitchDeg: curPitch,
                angerLevel: peakAngerLevel,
                distractedSince: currentSince,
                irisStyleId: irisStyle,
                speechForStage: { stage in
                    let hr = Calendar.current.component(.hour, from: Date())
                    return AbyssDynamicCopy.speechBubble(
                        trigger: trigger,
                        angerLevel: stage,
                        distractionCount: capturedCount,
                        hourOfDay: hr,
                        personality: personalityTone,
                        taskTitle: capturedTask
                    )
                },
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
                pitchDeg: pitchDeg,
                irisStyleId: userProfile.equippedIrisId
            )
        } else if !isOledSleep && selectedMode != .deskLock {
            lastInterventionReason = ""
            if state == .focused && !isShieldLocked && !isBlinkResting && !isForgivenessActive {
                if headResonanceDetector.ingest(yawDeg: yawDeg, isFocused: true, at: sampleDate) {
                    triggerHeadResonanceNod()
                }
            }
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

    private func triggerHeadResonanceNod() {
        guard phase == .focusing, !isShieldLocked, !isBlinkResting, !isEyePoked, !isPettingEye else { return }
        headResonanceWorkItem?.cancel()
        headResonanceTiltDeg = -5.0
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
        }
        setCalmInteractionMessage(
            AbyssDynamicCopy.noteResonanceWhisper(personality: userProfile.personalityTone),
            duration: 2.3
        )
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.headResonanceTiltDeg = 0.0
            }
        }
        headResonanceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.55, execute: work)
    }

    /// Principle 2b: Proactive restraint Easter egg when user lifts phone gently in DESK_LOCK
    /// and puts it flat back down within 1.5s without opening apps.
    @discardableResult
    func evaluateDeskSelfRestraintIfPutBack(at now: Date = Date()) -> Bool {
        guard phase == .focusing,
              selectedMode == .deskLock,
              isShieldLocked,
              activeTrigger == .deskPickup,
              peakAngerLevel == 1,
              let since = distractedSince else {
            return false
        }
        let elapsed = now.timeIntervalSince(since)
        guard elapsed <= 1.5 else { return false }

        let returnedFlat = motionTracker.isTracking
            ? (motionTracker.isFlatResting && gyroMagRadS <= 0.45 && accelDeltaG <= 0.14)
            : (tiltDeltaDeg <= 6.0 && gyroMagRadS <= 0.45 && accelDeltaG <= 0.14)
        guard returnedFlat else { return false }

        recoveryTimer?.invalidate()
        recoveryTimer = nil
        resetShieldAndPettingState()
        shieldBridge.emergencyResetAllShields(reason: "1.5 秒內主動放回桌面（自律豁免）")
        distractionCount = max(0, distractionCount - 1)
        gazeState = .focused
        focusScore = 100
        oppressionLevel = 0
        dynamicIslandStatus = .focusing
        isJoyful = true
        isRestraintEasterEggActive = true
        let praise = AbyssDynamicCopy.selfRestraintPraise(personality: userProfile.personalityTone)
        lastInterventionReason = ""
        setCalmInteractionMessage(praise, duration: 2.4)
        AbyssHapticsAndAudioEngine.shared.playRestraintSparkleCue(enabled: hapticsEnabled)
        liveActivityManager.updateFocusActivity(
            mood: "JOYFUL",
            modeTitle: selectedMode.title,
            focusScore: 100,
            speechBubble: praise,
            isAngryAlert: false,
            popDynamicIslandAlert: false,
            irisStyleId: userProfile.equippedIrisId
        )
        syncStandByState(
            standByPhase: .focusing,
            mood: "JOYFUL",
            modeTitle: selectedMode.title,
            focusScore: 100,
            speechBubble: praise,
            focusStartDate: Date(),
            focusEndDate: Date().addingTimeInterval(TimeInterval(contractRemainingSeconds))
        )
        appendLog(state: .focused, score: 100, level: 0, message: "1.5s 內克制放回桌面：\(praise)")

        restraintResetWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.phase == .focusing, !self.isShieldLocked else { return }
                self.isJoyful = false
                self.isRestraintEasterEggActive = false
                self.syncStandByState(
                    standByPhase: .focusing,
                    mood: "IDLE",
                    modeTitle: self.selectedMode.title,
                    focusScore: self.focusScore,
                    speechBubble: "穩穩陪你專注中 👀",
                    focusStartDate: Date(),
                    focusEndDate: Date().addingTimeInterval(TimeInterval(max(1, self.contractRemainingSeconds)))
                )
                self.scheduleOledBlackoutIfDeskLock()
            }
        }
        restraintResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.85, execute: work)
        return true
    }

    private func triggerKind(for reason: String) -> AbyssDistractionTrigger {
        if reason.contains("切換") { return .appSwitch }
        if reason.contains("拿起") || reason.contains("移動") { return .deskPickup }
        if reason.contains("閱讀軟體") { return .whitelistViolation }
        return .gazeAway
    }

    private func startAutoRecoveryLoop() {
        recoveryTimer?.invalidate()
        sustainedUnlockSeconds = 0.0
        recoveryTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isShieldLocked, self.phase == .focusing else { return }
                if self.evaluateDeskSelfRestraintIfPutBack() { return }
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
        resetShieldAndPettingState()
        shieldBridge.emergencyResetAllShields(reason: "專注回歸安全解除")
        liveActivityManager.updateFocusActivity(
            mood: "JOYFUL",
            modeTitle: selectedMode.title,
            focusScore: 100,
            speechBubble: "歸位完成，繼續專注！",
            isAngryAlert: false,
            popDynamicIslandAlert: false,
            yawDeg: 0,
            pitchDeg: 0,
            irisStyleId: userProfile.equippedIrisId
        )
        syncStandByState(
            standByPhase: .focusing,
            mood: "JOYFUL",
            modeTitle: selectedMode.title,
            focusScore: 100,
            speechBubble: "歸位完成，繼續專注！",
            focusStartDate: Date(),
            focusEndDate: Date().addingTimeInterval(TimeInterval(contractRemainingSeconds))
        )
        syncCoFocusHeartbeat()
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
            guard self.phase == .focusing && self.isSessionActive && !self.isShieldLocked else { return }
            self.isJoyful = false
            self.syncStandByState(
                standByPhase: .focusing,
                mood: "IDLE",
                modeTitle: self.selectedMode.title,
                focusScore: self.focusScore,
                speechBubble: "穩穩陪你專注中 👀",
                focusStartDate: Date(),
                focusEndDate: Date().addingTimeInterval(TimeInterval(max(1, self.contractRemainingSeconds)))
            )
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

    // MARK: - P1 Iris Sanctuary, Personality & StandBy Sync

    func syncIdleStandBySnapshot() {
        let drowsy = AbyssRetentionPolicy.isDrowsyRecall(userProfile)
        isDrowsyNow = drowsy
        AbyssStandByEngine.syncFromMainApp(
            phase: .idle,
            mood: drowsy ? "DROWSY" : "IDLE",
            modeTitle: drowsy ? "等你回來" : "待機陪伴",
            focusScore: 100,
            speechBubble: drowsy ? "好久沒開契約了… eye misses you" : "輕觸眼靈互動 · 隨時開跑",
            targetMinutes: targetMinutes,
            taskTitle: taskTitle,
            profile: userProfile,
            in: profileDefaults
        )
        WidgetCenter.shared.reloadAllTimelines()
    }

    func syncStandByState(
        standByPhase: AbyssStandByPhase,
        mood: String,
        modeTitle: String,
        focusScore: Int,
        speechBubble: String,
        yawDeg: Double = 0.0,
        pitchDeg: Double = 0.0,
        angerLevel: Int = 1,
        focusStartDate: Date? = nil,
        focusEndDate: Date? = nil,
        restEndDate: Date? = nil
    ) {
        AbyssStandByEngine.syncFromMainApp(
            phase: standByPhase,
            mood: mood,
            modeTitle: modeTitle,
            focusScore: focusScore,
            speechBubble: speechBubble,
            yawDeg: yawDeg,
            pitchDeg: pitchDeg,
            angerLevel: angerLevel,
            targetMinutes: targetMinutes,
            taskTitle: taskTitle,
            focusStartDate: focusStartDate,
            focusEndDate: focusEndDate,
            restEndDate: restEndDate,
            isTouchGuardLocked: isStandByTouchGuardLocked,
            silentPeerCount: effectiveSilentPeerCount,
            profile: userProfile,
            in: profileDefaults
        )
        WidgetCenter.shared.reloadAllTimelines()
    }

    func toggleStandByTouchGuard(unlockHoldCompleted: Bool = false) {
        if !isStandByTouchGuardLocked {
            isStandByTouchGuardLocked = true
            if hapticsEnabled {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            setCalmInteractionMessage("💧 防誤觸／防潮鎖已開啟 · 單擊與水氣不易誤觸", duration: 2.4)
            syncCurrentPhaseStandByState()
            return
        }
        guard unlockHoldCompleted else {
            if hapticsEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            setCalmInteractionMessage("💧 防誤觸保護中 · 長按守護鎖 0.7 秒解除", duration: 2.0)
            return
        }
        isStandByTouchGuardLocked = false
        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        setCalmInteractionMessage("🛡️ 防誤觸鎖已解除 · 恢復直接互動", duration: 2.2)
        syncCurrentPhaseStandByState()
    }

    func toggleSilentCoFocus() {
        silentCoFocusEnabled.toggle()
        if !silentCoFocusEnabled {
            isSilentCoFocusPeekExpanded = false
        }
        if isCoFocusActiveSession {
            coFocusActiveDisplay = silentCoFocusEnabled ? .eye : .grid
        }
        if silentCoFocusEnabled && coFocusCameraEnabled {
            coFocusCameraEnabled = false
            arKitTracker.setCoFocusPortalCapture(enabled: false)
        }
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        if phase == .focusing {
            setCalmInteractionMessage(
                silentCoFocusEnabled ? "🌙 已開啟低壓靜音共學 · 微光安靜陪伴中" : "已關閉微光靜音共學提示",
                duration: 2.2
            )
            syncCurrentPhaseStandByState()
        }
    }

    private func syncCurrentPhaseStandByState() {
        let modeBadge = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? selectedMode.title
            : taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        switch phase {
        case .focusing:
            syncStandByState(
                standByPhase: isShieldLocked ? .angry : (isBlinkResting ? .resting : .focusing),
                mood: isShieldLocked ? "ANGRY" : (isBlinkResting ? "RESTING" : "IDLE"),
                modeTitle: modeBadge,
                focusScore: focusScore,
                speechBubble: calmInteractionMessage.isEmpty ? "StandBy 微光守護進行中" : calmInteractionMessage,
                angerLevel: coolingAngerLevel,
                focusStartDate: Date().addingTimeInterval(-TimeInterval(elapsedContractSeconds)),
                focusEndDate: Date().addingTimeInterval(TimeInterval(contractRemainingSeconds)),
                restEndDate: isBlinkResting ? Date().addingTimeInterval(TimeInterval(blinkRestRemainingSec)) : nil
            )
        default:
            syncIdleStandBySnapshot()
        }
    }

    func reconcileStandByInteractions(now: Date = Date()) {
        let reconciled = AbyssStandByEngine.reconcileForAppForeground(in: profileDefaults, now: now)
        userProfile = reconciled.profile
        isDrowsyNow = AbyssRetentionPolicy.isDrowsyRecall(reconciled.profile, now: now)

        if phase == .setup,
           reconciled.standByState.source == "standby",
           reconciled.standByState.phase == .idle {
            targetMinutes = reconciled.standByState.targetMinutes
        }

        if phase == .focusing,
           isShieldLocked,
           let soothedAt = reconciled.standByState.soothedByStandByAt,
           let since = distractedSince,
           soothedAt >= since {
            if reconciled.standByState.phase != .angry {
                completeUnlock()
            } else if reconciled.standByState.angerLevel < coolingAngerLevel {
                coolingAngerLevel = reconciled.standByState.angerLevel
                setCalmInteractionMessage("已在 StandBy 撫摸降溫至 Lv.\(coolingAngerLevel)，繼續安撫消氣 💛", duration: 2.4)
            }
        }
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "abyssgaze" else { return }
        reconcileStandByInteractions()
        let host = (url.host ?? "").lowercased()
        if host == "sanctuary" || host == "home" {
            if phase == .setup {
                requestedSetupTab = 0
            }
            return
        }

        // State-mutating / focus-launching deep links MUST present the private App Group launchNonce
        let providedToken = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "token" })?
            .value ?? ""
        var sb = AbyssStandByEngine.loadState(from: profileDefaults)
        guard let expectedNonce = sb.launchNonce,
              expectedNonce.count >= 16,
              AbyssStandByEngine.constantTimeEquals(providedToken, expectedNonce) else {
            if phase == .setup {
                pendingDeepLinkPrompt = "已攔截未經驗證的外部深層連結（\(host.isEmpty ? "unknown" : host)），請直接在 App 內操作"
                setupStatusBanner = "已攔截未經授權的外部開啟請求，狀態維持不變"
            }
            return
        }

        // Consume and rotate single-use StandBy handoff nonce immediately
        sb.launchNonce = AbyssStandByEngine.generateLaunchNonce()
        AbyssStandByEngine.saveState(sb, to: profileDefaults)

        if host == "room" {
            if phase == .setup {
                contractTrack = .coFocus
                requestedDirectDurationStep = true
                requestedSetupTab = 1
            }
            return
        }
        if host == "focus" || host == "open" {
            if phase == .setup, sb.source == "standby" {
                if sb.phase == .focusing, let end = sb.focusEndDate {
                    let rem = Int(end.timeIntervalSinceNow.rounded())
                    if rem > 3 {
                        targetMinutes = sb.targetMinutes
                        if !sb.taskTitle.isEmpty {
                            taskTitle = sb.taskTitle
                        }
                        Task {
                            await startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: rem)
                        }
                        return
                    }
                } else if sb.phase == .resting, let restEnd = sb.restEndDate, restEnd > Date() {
                    let rem = max(10, sb.pausedRemainingSeconds ?? (sb.targetMinutes * 60))
                    targetMinutes = sb.targetMinutes
                    Task {
                        await startFocusFlow(skipCalibrationDelay: true, targetSecondsOverride: rem)
                        startBlinkBreak()
                    }
                    return
                }
            }
            if phase == .setup {
                requestedSetupTab = 1
            }
        }
    }

    @discardableResult
    func selectIrisSkin(_ iris: AbyssIrisSkin) -> Bool {
        userProfile = AbyssRetentionPolicy.refreshUnlockedIrises(userProfile)
        guard userProfile.unlockedIrisIds.contains(iris.rawValue) else {
            setupStatusBanner = "尚未解鎖「\(iris.title)」：需 \(iris.unlockRequirementText)"
            return false
        }
        userProfile.equippedIrisId = iris.rawValue
        AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)
        syncIdleStandBySnapshot()
        setupStatusBanner = "已換裝「\(iris.title)」虹膜核心"
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        return true
    }

    func selectPersonalityTone(_ tone: AbyssPersonalityTone) {
        userProfile.personalityId = tone.rawValue
        AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)
        syncIdleStandBySnapshot()
        setupStatusBanner = "靈魂人格已切換為「\(tone.title)」"
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    @discardableResult
    func toggleDeskArtifactPlacement(_ kind: AbyssDeskArtifactKind) -> String {
        userProfile = AbyssRetentionPolicy.refreshUnlockedArtifacts(userProfile).profile
        guard let record = userProfile.unlockedArtifacts.first(where: { $0.id == kind.rawValue }) else {
            return deskArtifactDiscoveryHint(for: kind)
        }
        userProfile = AbyssRetentionPolicy.toggleDeskArtifactEquipment(kind, in: userProfile)
        AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)
        let isEquipped = userProfile.equippedDeskArtifactIds.contains(kind.rawValue)
        let msg = isEquipped
            ? "已將「\(kind.title)」擺上書桌（\(record.unlockedByTaskTitle)）"
            : "已將「\(kind.title)」收進物件櫃保存"
        setupStatusBanner = msg
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        return msg
    }

    func deskArtifactMemorySpeech(for artifact: AbyssUnlockedArtifact) -> String {
        let tone = userProfile.personalityTone
        if let kind = artifact.kind {
            return kind.memoryLine(
                unlockedBy: artifact.unlockedByTaskTitle,
                era: artifact.lifeEraAtUnlock,
                tone: tone
            )
        }
        return "這件「\(artifact.id)」記錄了【\(artifact.lifeEraAtUnlock)】的安靜夜晚。"
    }

    func deskArtifactDiscoveryHint(for kind: AbyssDeskArtifactKind) -> String {
        let progressNote = kind.requiredMinutes > 0
            ? "（目前進度 \(kind.progressBadgeText(totalFocusMinutes: userProfile.totalFocusMinutes))）"
            : ""
        let msg = "❓ \(kind.mysteryTeaser) 解鎖線索：\(kind.unlockClue)\(progressNote)"
        setupStatusBanner = msg
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        return msg
    }

    func updateLifeEraTitle(_ rawTitle: String) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        userProfile.lifeEraTitle = String(trimmed.prefix(36))
        AbyssGazeSharedState.saveProfile(userProfile, to: profileDefaults)
        setupStatusBanner = "已更新當前十年紀元為「\(userProfile.lifeEraTitle)」"
    }

    func exportMemoryCapsuleFileURL(now: Date = Date()) -> URL? {
        guard let data = AbyssMemoryCapsuleExport.encodeJSON(from: userProfile, now: now) else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        let stamp = formatter.string(from: now)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AbyssGaze_Capsule_\(stamp).json")
        do {
            try data.write(to: url, options: .atomic)
            setupStatusBanner = "已產生可攜式記憶膠囊 JSON（含 \(userProfile.unlockedArtifacts.count) 件收藏與 \(userProfile.sessionHistory.count) 筆足跡）"
            return url
        } catch {
            setupStatusBanner = "無法寫入記憶膠囊檔案：\(error.localizedDescription)"
            return nil
        }
    }

    func lobbyReflectiveMemoryBanner(now: Date = Date()) -> String {
        AbyssDynamicCopy.reflectiveMemoryBanner(
            profile: userProfile,
            latestRecord: userProfile.sessionHistory.first,
            now: now
        )
    }

    func victoryReflectiveMemoryBanner(now: Date = Date()) -> String {
        AbyssDynamicCopy.reflectiveMemoryBanner(
            profile: userProfile,
            latestRecord: victoryRecord,
            now: now
        )
    }

    // MARK: - P2 Peer Co-Focus Room (Up to 8 Members Attention Spotlight + Cheers)

    var coFocusOtherPeers: [PeerMemberState] {
        guard let room = coFocusRoom else { return [] }
        return room.members.filter { $0.memberId != myRoomMemberId }
    }

    /// Prioritizes up to 2 primary focus targets in the center stage:
    /// distracted (`ANGRY`) peers surface automatically, or user-selected satellite peers.
    var coFocusSpotlightPeers: [PeerMemberState] {
        let peers = coFocusOtherPeers
        guard !peers.isEmpty else { return [] }
        let angryPeers = peers.filter { $0.mood == "ANGRY" }
        var picked: [PeerMemberState] = []
        for p in angryPeers where picked.count < 2 {
            picked.append(p)
        }
        if let selId = coFocusSelectedSpotlightId,
           let chosen = peers.first(where: { $0.memberId == selId }),
           !picked.contains(where: { $0.memberId == selId }) {
            if picked.count >= 2 {
                picked[1] = chosen
            } else {
                picked.append(chosen)
            }
        }
        if picked.isEmpty, let first = peers.first {
            picked.append(first)
        }
        return picked
    }

    var coFocusSatellitePeers: [PeerMemberState] {
        let spotIds = Set(coFocusSpotlightPeers.map(\.memberId))
        return coFocusOtherPeers.filter { !spotIds.contains($0.memberId) }
    }

    func selectCoFocusSpotlight(memberId: String) {
        coFocusSelectedSpotlightId = memberId
        if hapticsEnabled {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    func expandToEightPeerSquad() {
        guard var room = coFocusRoom else { return }
        let existingIds = Set(room.members.map(\.memberId))
        let nowIso = ISO8601DateFormatter().string(from: Date())
        let demoSquad: [PeerMemberState] = [
            PeerMemberState(memberId: "peer_lin", displayName: "阿琳 · 醫科", equippedIrisId: "mecha_gold", mood: "IDLE", focusScore: 99, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, cameraEnabled: false, pendingNudgeFrom: nil, cheersCount: 3, updatedAt: nowIso, focusModeRaw: FocusMode.deskLock.rawValue),
            PeerMemberState(memberId: "peer_kevin", displayName: "凱文 · 資工", equippedIrisId: "classic_amber", mood: "IDLE", focusScore: 94, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, cameraEnabled: true, pendingNudgeFrom: nil, cheersCount: 2, updatedAt: nowIso, focusModeRaw: FocusMode.standGaze.rawValue),
            PeerMemberState(memberId: "peer_momo", displayName: "Momo · 設計", equippedIrisId: "cosmic_nebula", mood: "IDLE", focusScore: 97, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, cameraEnabled: false, pendingNudgeFrom: nil, cheersCount: 4, updatedAt: nowIso, focusModeRaw: FocusMode.handheld.rawValue),
            PeerMemberState(memberId: "peer_han", displayName: "子涵 · 法研", equippedIrisId: "classic_amber", mood: "IDLE", focusScore: 92, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, cameraEnabled: false, pendingNudgeFrom: nil, cheersCount: 1, updatedAt: nowIso, focusModeRaw: FocusMode.deskLock.rawValue),
            PeerMemberState(memberId: "peer_rex", displayName: "Rex · 物理", equippedIrisId: "mecha_gold", mood: "IDLE", focusScore: 95, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, cameraEnabled: true, pendingNudgeFrom: nil, cheersCount: 2, updatedAt: nowIso, focusModeRaw: FocusMode.standGaze.rawValue),
            PeerMemberState(memberId: "peer_yuna", displayName: "Yuna · 日文", equippedIrisId: "cosmic_nebula", mood: "IDLE", focusScore: 98, angerLevel: 1, isPetting: false, distractedSec: 0, isOnline: true, cameraEnabled: false, pendingNudgeFrom: nil, cheersCount: 5, updatedAt: nowIso, focusModeRaw: FocusMode.handheld.rawValue),
        ]
        for peer in demoSquad where room.members.count < 8 && !existingIds.contains(peer.memberId) {
            room.members.append(peer)
        }
        coFocusRoom = room
        coFocusStatusBanner = "已展開 8 人大型自習室：全員 8 席同畫面共學監督"
    }

    func launchCoFocusContractSynced(skipCalibrationDelay: Bool = false) async {
        contractTrack = .coFocus
        if coFocusRoom == nil {
            let cleanTask = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            await createCoFocusRoom(
                roomTitle: cleanTask.isEmpty ? "深夜衝刺自習室" : cleanTask,
                targetMin: targetMinutes
            )
        }
        coFocusActiveDisplay = silentCoFocusEnabled ? .eye : .grid
        await startFocusFlow(skipCalibrationDelay: skipCalibrationDelay)
    }

    private func applyFocusModeCompatibility() {
        if selectedMode == .deskLock && coFocusCameraEnabled {
            coFocusCameraEnabled = false
            arKitTracker.setCoFocusPortalCapture(enabled: false)
            if phase == .setup {
                arKitTracker.stopTracking()
            }
            coFocusStatusBanner = "🔒 桌面防拿模式省電關閉鏡頭（眼靈維持看書陪伴狀態）"
            syncCoFocusHeartbeat()
        } else if coFocusRoom != nil {
            syncCoFocusHeartbeat()
        }
    }

    func cheerTeammate(memberId: String, emoji: String = "❤️") async {
        guard var room = coFocusRoom, let senderId = myRoomMemberId else { return }
        if useRemoteBackend {
            let payload = RoomCheerRequest(fromMemberId: senderId, targetMemberId: memberId, reactionEmoji: emoji)
            if let res = try? await apiClient.cheerRoomMember(code: room.roomCode, payload: payload) {
                coFocusStatusBanner = res.message
            }
        }
        if let idx = room.members.firstIndex(where: { $0.memberId == memberId }) {
            room.members[idx].cheersCount += 1
            room.members[idx].pendingCheerFrom = "我"
            let peerName = room.members[idx].displayName
            if !useRemoteBackend {
                coFocusStatusBanner = "已向 \(peerName) 送出無聲鼓勵：喝口水繼續衝刺！+\(emoji)"
            }
        }
        coFocusRoom = room
        if hapticsEnabled {
            AbyssHapticsAndAudioEngine.shared.playTapSquishBoing(enabled: true)
        }
    }

    func createCoFocusRoom(roomTitle: String = "深夜衝刺自習室", targetMin: Int? = nil) async {
        coFocusStatusBanner = ""
        activeSyncedRoomStartAtIso = nil
        let resolvedMinutes = min(max(targetMin ?? targetMinutes, 5), 240)
        targetMinutes = resolvedMinutes
        let cleanedTask = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = coFocusDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = cleanedName.isEmpty ? "我" : cleanedName
        let req = RoomCreateRequest(
            hostName: resolvedName,
            roomTitle: roomTitle,
            targetMinutes: resolvedMinutes,
            equippedIrisId: userProfile.equippedIrisId,
            taskTitle: cleanedTask,
            hostFocusModeRaw: selectedMode.rawValue
        )
        if useRemoteBackend,
           let remote = try? await apiClient.createRoom(req),
           AbyssRoomCodePolicy.isValid(remote.roomCode) {
            coFocusRoom = remote
            myRoomMemberId = remote.hostMemberId
            backendReachable = true
            coFocusStatusBanner = "已建立雲端自習室房號 #\(remote.roomCode)"
            startCoFocusLiveSyncLoop(roomCode: remote.roomCode)
            return
        }
        let nowIso = ISO8601DateFormatter().string(from: Date())
        let peerId = "peer_xiaoyu"
        let hostId = "host_me"
        let peerMood = coFocusSimulatedPeerDistracted ? "ANGRY" : "IDLE"
        let localLabel = resolvedName == "我" ? "我 (自己)" : "\(resolvedName) (自己)"
        let members = [
            PeerMemberState(
                memberId: hostId,
                displayName: localLabel,
                equippedIrisId: userProfile.equippedIrisId,
                mood: phase == .focusing ? (isShieldLocked ? "ANGRY" : "IDLE") : "IDLE",
                focusScore: focusScore,
                angerLevel: max(1, peakAngerLevel),
                isPetting: isPettingEye,
                distractedSec: isShieldLocked ? 6 : 0,
                isOnline: true,
                cameraEnabled: selectedMode.usesCamera ? coFocusCameraEnabled : false,
                cameraFrameBase64: nil,
                pendingNudgeFrom: nil,
                updatedAt: nowIso,
                focusModeRaw: selectedMode.rawValue
            ),
            PeerMemberState(
                memberId: peerId,
                displayName: "小宇 · 盟友",
                equippedIrisId: AbyssIrisSkin.cosmicNebula.rawValue,
                mood: peerMood,
                focusScore: coFocusSimulatedPeerDistracted ? 58 : 96,
                angerLevel: coFocusSimulatedPeerDistracted ? 3 : 1,
                isPetting: false,
                distractedSec: coFocusSimulatedPeerDistracted ? 14 : 0,
                isOnline: true,
                cameraEnabled: true,
                cameraFrameBase64: nil,
                pendingNudgeFrom: nil,
                updatedAt: nowIso,
                focusModeRaw: FocusMode.standGaze.rawValue
            )
        ]
        coFocusRoom = CoFocusRoomResponse(
            roomCode: "8492",
            roomTitle: roomTitle,
            targetMinutes: resolvedMinutes,
            allianceStreakDays: max(1, userProfile.streakDays + 4),
            hostMemberId: hostId,
            joinedMemberId: hostId,
            members: members,
            createdAt: nowIso,
            taskTitle: cleanedTask,
            sessionStatus: phase == .focusing ? "ACTIVE" : "WAITING",
            startedAt: phase == .focusing ? nowIso : nil
        )
        myRoomMemberId = hostId
        coFocusStatusBanner = "已建立共生自習室 #8492（本地窺視瞳孔預覽）"
    }

    func joinCoFocusRoom(code: String) async {
        let cleaned = AbyssRoomCodePolicy.sanitize(code)
        coFocusInputCode = cleaned
        guard AbyssRoomCodePolicy.isValid(cleaned) else {
            coFocusStatusBanner = "房號必須為 4 位純數字（如 8492）"
            return
        }
        activeSyncedRoomStartAtIso = nil
        let cleanedName = coFocusDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = cleanedName.isEmpty || cleanedName == "我" ? "我 (加入)" : cleanedName
        if useRemoteBackend {
            do {
                let remote = try await apiClient.joinRoom(
                    code: cleaned,
                    payload: RoomJoinRequest(
                        displayName: resolvedName,
                        equippedIrisId: userProfile.equippedIrisId,
                        focusModeRaw: selectedMode.rawValue
                    )
                )
                guard AbyssRoomCodePolicy.isValid(remote.roomCode) else {
                    coFocusStatusBanner = "伺服器回傳無效房號格式，已中止同步"
                    return
                }
                coFocusRoom = remote
                myRoomMemberId = remote.joinedMemberId ?? remote.members.last?.memberId
                let safeMinutes = AbyssCoFocusSyncMath.clampedTargetMinutes(remote.targetMinutes)
                backendReachable = true
                startCoFocusLiveSyncLoop(roomCode: remote.roomCode)
                if remote.sessionStatus == "ACTIVE",
                   let startedAt = remote.startedAt,
                   !AbyssCoFocusSyncMath.isExpiredSyncedStart(targetMinutes: safeMinutes, startedAtIso: startedAt) {
                    let hostName = remote.members.first(where: { $0.memberId == remote.hostMemberId })?.displayName ?? "房主"
                    pendingCoFocusSyncInvite = CoFocusSyncInvitation(
                        roomCode: remote.roomCode,
                        roomTitle: remote.roomTitle,
                        hostDisplayName: hostName,
                        targetMinutes: safeMinutes,
                        taskTitle: remote.taskTitle,
                        startedAtIso: startedAt
                    )
                    coFocusStatusBanner = "⚡ 房主 \(hostName) 正進行 \(safeMinutes)m 同步專注，請確認是否立即加入"
                } else {
                    coFocusStatusBanner = "已加入房號 #\(remote.roomCode)（房主契約 \(safeMinutes) 分鐘）"
                }
                return
            } catch {
                coFocusStatusBanner = "加入失敗，請確認 4 位房號是否正確或房間已滿 8 人"
                return
            }
        }
        await createCoFocusRoom(roomTitle: "自習連線房 #\(cleaned)", targetMin: targetMinutes)
        if var room = coFocusRoom {
            room = CoFocusRoomResponse(
                roomCode: cleaned,
                roomTitle: room.roomTitle,
                targetMinutes: room.targetMinutes,
                allianceStreakDays: room.allianceStreakDays,
                hostMemberId: "peer_xiaoyu",
                joinedMemberId: room.hostMemberId,
                members: room.members,
                createdAt: room.createdAt,
                taskTitle: room.taskTitle,
                sessionStatus: room.sessionStatus,
                startedAt: room.startedAt
            )
            coFocusRoom = room
            targetMinutes = room.targetMinutes
            coFocusStatusBanner = "已連線自習室 #\(cleaned)（離線同步預覽）"
        }
    }

    func toggleSimulatedPeerDistraction() {
        coFocusSimulatedPeerDistracted.toggle()
        guard var room = coFocusRoom else { return }
        if room.members.count > 2 {
            // In an 8-peer study room, distract a satellite ally so spotlight auto-promotes them to the center stage
            let targetIdx = room.members.lastIndex(where: { $0.memberId != myRoomMemberId })
                ?? room.members.firstIndex(where: { $0.memberId != myRoomMemberId })
            if let idx = targetIdx {
                room.members[idx].mood = coFocusSimulatedPeerDistracted ? "ANGRY" : "IDLE"
                room.members[idx].angerLevel = coFocusSimulatedPeerDistracted ? 3 : 1
                room.members[idx].focusScore = coFocusSimulatedPeerDistracted ? 54 : 97
                room.members[idx].distractedSec = coFocusSimulatedPeerDistracted ? 14 : 0
            }
        } else {
            for idx in room.members.indices where room.members[idx].memberId != myRoomMemberId {
                room.members[idx].mood = coFocusSimulatedPeerDistracted ? "ANGRY" : "IDLE"
                room.members[idx].angerLevel = coFocusSimulatedPeerDistracted ? 3 : 1
                room.members[idx].focusScore = coFocusSimulatedPeerDistracted ? 54 : 97
                room.members[idx].distractedSec = coFocusSimulatedPeerDistracted ? 14 : 0
            }
        }
        coFocusRoom = room
    }

    func nudgeTeammate(memberId: String) async {
        guard var room = coFocusRoom, let senderId = myRoomMemberId else { return }
        if useRemoteBackend {
            let payload = RoomNudgeRequest(fromMemberId: senderId, targetMemberId: memberId)
            if let res = try? await apiClient.nudgeRoomMember(code: room.roomCode, payload: payload) {
                coFocusStatusBanner = res.message
            }
        }
        if let idx = room.members.firstIndex(where: { $0.memberId == memberId }) {
            let peerName = room.members[idx].displayName
            room.members[idx].pendingNudgeFrom = "我"
            if useRemoteBackend == false {
                coFocusStatusBanner = "已向 \(peerName) 發出隔空震動提醒！⚡"
            }
        }
        coFocusRoom = room
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }

    func setCoFocusCameraEnabled(_ enabled: Bool) {
        if enabled && selectedMode == .deskLock {
            selectedMode = .standGaze
            coFocusStatusBanner = "📷 已開啟鏡頭互看，自動切換為「立架視線陪伴」"
        }
        coFocusCameraEnabled = enabled
        arKitTracker.setCoFocusPortalCapture(enabled: enabled)
        if enabled && !arKitTracker.isTrackingActive && arKitTracker.isCameraAvailable {
            arKitTracker.startTracking()
        } else if !enabled && phase == .setup {
            arKitTracker.stopTracking()
        }
        syncCoFocusHeartbeat()
    }

    func leaveCoFocusRoom() {
        let codeToLeave = coFocusRoom?.roomCode
        let hadRemoteBackend = useRemoteBackend && apiClient.roomMemberToken != nil
        stopCoFocusLiveSyncLoop()
        activeSyncedRoomStartAtIso = nil
        pendingCoFocusSyncInvite = nil
        coFocusCameraEnabled = false
        arKitTracker.setCoFocusPortalCapture(enabled: false)
        if phase == .setup {
            arKitTracker.stopTracking()
        }
        coFocusRoom = nil
        myRoomMemberId = nil
        coFocusSelectedSpotlightId = nil
        coFocusStatusBanner = ""
        let tokenForLeave = apiClient.roomMemberToken
        apiClient.roomMemberToken = nil
        if hadRemoteBackend, let code = codeToLeave, AbyssRoomCodePolicy.isValid(code), let tokenForLeave {
            let urlBase = backendURL
            Task {
                let leaveClient = AbyssGazeAPIClient(baseURLString: urlBase)
                leaveClient.roomMemberToken = tokenForLeave
                try? await leaveClient.leaveRoom(code: code)
            }
        }
    }

    func acceptPendingCoFocusSyncInvite() async {
        guard let invite = pendingCoFocusSyncInvite else { return }
        pendingCoFocusSyncInvite = nil
        guard !AbyssCoFocusSyncMath.isExpiredSyncedStart(targetMinutes: invite.targetMinutes, startedAtIso: invite.startedAtIso) else {
            coFocusStatusBanner = "該共學同步倒數已結束，請等待房主開新契約"
            return
        }
        targetMinutes = AbyssCoFocusSyncMath.clampedTargetMinutes(invite.targetMinutes)
        if !invite.taskTitle.isEmpty && taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            taskTitle = invite.taskTitle
        }
        activeSyncedRoomStartAtIso = invite.startedAtIso
        contractTrack = .coFocus
        await startFocusFlow(skipCalibrationDelay: false)
    }

    func declinePendingCoFocusSyncInvite() {
        pendingCoFocusSyncInvite = nil
        leaveCoFocusRoom()
        coFocusStatusBanner = "已拒絕遠端共學同步邀請"
    }

    private func startCoFocusLiveSyncLoop(roomCode: String) {
        stopCoFocusLiveSyncLoop()
        guard AbyssRoomCodePolicy.isValid(roomCode),
              let wsURL = AbyssBackendEndpointPolicy.validatedWebSocketURL(from: backendURL, roomCode: roomCode) else {
            coFocusStatusBanner = "無效或不安全的 WebSocket 連線位址"
            return
        }
        var request = URLRequest(url: wsURL)
        request.timeoutInterval = 5.0
        if let token = apiClient.roomMemberToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let task = URLSession.shared.webSocketTask(with: request)
        coFocusSocketTask = task
        task.resume()
        listenCoFocusSocket(task)
        coFocusSyncTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.syncCoFocusHeartbeat()
            }
        }
    }

    private func stopCoFocusLiveSyncLoop() {
        coFocusSyncTimer?.invalidate()
        coFocusSyncTimer = nil
        coFocusSocketTask?.cancel(with: .goingAway, reason: nil)
        coFocusSocketTask = nil
    }

    private func listenCoFocusSocket(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            if case .success(let message) = result,
               case .string(let text) = message,
               let data = text.data(using: .utf8),
               let snapshot = try? JSONDecoder().decode(CoFocusRoomResponse.self, from: data) {
                Task { @MainActor in
                    guard self.coFocusRoom?.roomCode == snapshot.roomCode else { return }
                    self.handleIncomingRoomSnapshot(snapshot)
                    self.listenCoFocusSocket(task)
                }
            }
        }
    }

    func handleIncomingRoomSnapshot(_ snapshot: CoFocusRoomResponse) {
        coFocusRoom = snapshot
        if let mine = snapshot.members.first(where: { $0.memberId == myRoomMemberId }) {
            if let nudger = mine.pendingNudgeFrom, !nudger.isEmpty {
                coFocusStatusBanner = "⚡ 盟友 \(nudger) 催你專注回來囉！"
                if hapticsEnabled {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
            } else if let cheerer = mine.pendingCheerFrom, !cheerer.isEmpty {
                coFocusStatusBanner = "❤️ 盟友 \(cheerer) 默默給你比個讚＋喝水打氣！"
                if hapticsEnabled {
                    AbyssHapticsAndAudioEngine.shared.playTapSquishBoing(enabled: true)
                }
            }
        }
        if snapshot.sessionStatus == "ACTIVE",
           let startedAt = snapshot.startedAt,
           !startedAt.isEmpty,
           startedAt != activeSyncedRoomStartAtIso,
           phase == .setup,
           !isRoomHost {
            let safeMinutes = AbyssCoFocusSyncMath.clampedTargetMinutes(snapshot.targetMinutes)
            guard !AbyssCoFocusSyncMath.isExpiredSyncedStart(targetMinutes: safeMinutes, startedAtIso: startedAt) else {
                return
            }
            let hostName = snapshot.members.first(where: { $0.memberId == snapshot.hostMemberId })?.displayName ?? "房主"
            pendingCoFocusSyncInvite = CoFocusSyncInvitation(
                roomCode: snapshot.roomCode,
                roomTitle: snapshot.roomTitle,
                hostDisplayName: hostName,
                targetMinutes: safeMinutes,
                taskTitle: snapshot.taskTitle,
                startedAtIso: startedAt
            )
            coFocusStatusBanner = "⚡ 房主 \(hostName) 已發起 \(safeMinutes) 分鐘共學，請確認加入"
        }
    }

    func syncCoFocusHeartbeat() {
        guard var room = coFocusRoom, let memberId = myRoomMemberId else { return }
        let mood: String = phase == .focusing
            ? (isShieldLocked ? "ANGRY" : (isBlinkResting ? "RESTING" : "IDLE"))
            : "IDLE"
        let dSec = distractedSince.map { max(0, Int(Date().timeIntervalSince($0))) } ?? 0
        let effectiveCamera = selectedMode.usesCamera ? coFocusCameraEnabled : false
        let frameB64 = effectiveCamera ? arKitTracker.latestCoFocusJpegBase64 : nil
        if let idx = room.members.firstIndex(where: { $0.memberId == memberId }) {
            room.members[idx].mood = mood
            room.members[idx].focusScore = focusScore
            room.members[idx].angerLevel = max(1, peakAngerLevel)
            room.members[idx].isPetting = isPettingEye
            room.members[idx].distractedSec = dSec
            room.members[idx].equippedIrisId = userProfile.equippedIrisId
            room.members[idx].focusModeRaw = selectedMode.rawValue
            room.members[idx].cameraEnabled = effectiveCamera
            if !effectiveCamera {
                room.members[idx].cameraFrameBase64 = nil
            } else if let frameB64 {
                room.members[idx].cameraFrameBase64 = frameB64
            }
            coFocusRoom = room
        }
        if useRemoteBackend {
            let code = room.roomCode
            let payload = RoomHeartbeatRequest(
                memberId: memberId,
                mood: mood,
                focusScore: focusScore,
                angerLevel: max(1, peakAngerLevel),
                isPetting: isPettingEye,
                distractedSec: dSec,
                equippedIrisId: userProfile.equippedIrisId,
                cameraEnabled: effectiveCamera,
                cameraFrameBase64: frameB64,
                focusModeRaw: selectedMode.rawValue
            )
            Task {
                if let updated = try? await apiClient.sendRoomHeartbeat(code: code, payload: payload) {
                    self.handleIncomingRoomSnapshot(updated)
                }
            }
        }
    }
}
