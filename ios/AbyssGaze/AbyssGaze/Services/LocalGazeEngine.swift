import Foundation

/// On-device Panopticon gaze + gyroscope analyzer & intervention engine.
/// Mirrors `app/services/gaze_analyzer.py` and `app/services/intervention_engine.py`:
/// - DESK_LOCK: Gyroscope / tilt / pickup only (no camera)
/// - STAND_GAZE / HANDHELD: Edge YOLO eye/gaze recognition ONLY (ignores phone movement)
struct LocalGazeEngine {
    static let defaultBlockedApps: [String] = [
        "com.burbn.instagram",
        "com.zhiliaoapp.musically",
        "com.google.ios.youtube",
        "com.atebits.Tweetie2"
    ]

    static let defaultReadingApps: [String] = [
        "com.apple.iBooks",
        "com.amazon.Lassen",
        "io.readwise.reader",
        "notion.id"
    ]

    struct AnalysisResult: Equatable {
        let gazeState: GazeState
        let focusScore: Int
        let oppressionLevel: Int
        let reason: String
    }

    static func analyzeGazeMetrics(
        yawDeg: Double,
        pitchDeg: Double,
        foregroundApp: String?,
        blockedApps: [String],
        gyroMagRadS: Double = 0.0,
        tiltDeltaDeg: Double = 0.0,
        faceDetected: Bool = true,
        accelDeltaG: Double = 0.0,
        focusMode: FocusMode = .standGaze,
        allowedReadingApps: [String] = [],
        eyeCount: Int = 2
    ) -> AnalysisResult {
        if foregroundApp == "APP_SWITCHED_AWAY" {
            return AnalysisResult(
                gazeState: .distracted,
                focusScore: 10,
                oppressionLevel: 3,
                reason: "偵測到切換至其他前景或背景程式，請專心！"
            )
        }

        if focusMode == .handheld, let app = foregroundApp, !app.isEmpty, !allowedReadingApps.isEmpty {
            if !allowedReadingApps.contains(app) {
                return AnalysisResult(
                    gazeState: .distracted,
                    focusScore: 15,
                    oppressionLevel: 3,
                    reason: "手持閱讀模式僅允許白名單閱讀軟體，偵測到開啟：\(app)"
                )
            }
        }

        if let app = foregroundApp, !app.isEmpty, blockedApps.contains(app) {
            return AnalysisResult(
                gazeState: .distracted,
                focusScore: 15,
                oppressionLevel: 3,
                reason: "偵測到開啟黑名單分心 App：\(app)"
            )
        }

        // Mode 1: DESK_LOCK -> Motion & Tilt only
        if focusMode == .deskLock {
            if tiltDeltaDeg >= 10.0 || gyroMagRadS >= 0.95 || accelDeltaG >= 0.22 {
                let penalty = tiltDeltaDeg * 2.1 + gyroMagRadS * 12.0 + accelDeltaG * 40.0
                let score = max(12, Int((100.0 - penalty).rounded()))
                return AnalysisResult(
                    gazeState: .distracted,
                    focusScore: score,
                    oppressionLevel: 3,
                    reason: String(format: "偵測到拿起或移動手機（傾角 %.1f° · Gyro %.2f rad/s）", tiltDeltaDeg, gyroMagRadS)
                )
            }
            let score = max(60, min(100, Int((100.0 - tiltDeltaDeg * 0.8 - gyroMagRadS * 4.0).rounded())))
            return AnalysisResult(
                gazeState: .focused,
                focusScore: score,
                oppressionLevel: 0,
                reason: "桌面靜置監控中"
            )
        }

        // Modes 2 & 3 (STAND_GAZE / HANDHELD): YOLO Eye/Gaze ONLY — phone movement ignored
        if !faceDetected {
            return AnalysisResult(
                gazeState: .distracted,
                focusScore: 18,
                oppressionLevel: 3,
                reason: "邊緣 YOLO 未偵測到使用者臉部（離席或未面向書本／螢幕）"
            )
        }

        let absYaw = abs(yawDeg)
        if focusMode == .standGaze {
            if absYaw > 32.0 || pitchDeg < -44.0 || (eyeCount == 0 && absYaw > 20.0) {
                let score = max(12, Int((100.0 - absYaw * 1.4 - abs(pitchDeg) * 0.9).rounded()))
                return AnalysisResult(
                    gazeState: .distracted,
                    focusScore: score,
                    oppressionLevel: 3,
                    reason: String(format: "YOLO 偵測視線離開書本與螢幕（Yaw=%.1f°, Pitch=%.1f°）", yawDeg, pitchDeg)
                )
            }
            if absYaw > 22.0 || pitchDeg < -34.0 || pitchDeg > 20.0 {
                let score = max(45, Int((100.0 - absYaw * 1.1 - abs(pitchDeg) * 0.8).rounded()))
                return AnalysisResult(
                    gazeState: .drifting,
                    focusScore: score,
                    oppressionLevel: 1,
                    reason: String(format: "YOLO 偵測眼神開始飄移（Yaw=%.1f°, Pitch=%.1f°）", yawDeg, pitchDeg)
                )
            }
            let score = max(55, min(100, Int((100.0 - absYaw * 0.45 - abs(pitchDeg) * 0.25).rounded())))
            return AnalysisResult(
                gazeState: .focused,
                focusScore: score,
                oppressionLevel: 0,
                reason: "YOLO 鎖定雙眼（\(eyeCount) 眼）專注看著書本／螢幕"
            )
        }

        // HANDHELD mode: eye gaze focused on reading screen
        if absYaw > 30.0 || pitchDeg < -32.0 || (eyeCount == 0 && absYaw > 18.0) {
            let score = max(12, Int((100.0 - absYaw * 1.4 - abs(pitchDeg) * 1.1).rounded()))
            return AnalysisResult(
                gazeState: .distracted,
                focusScore: score,
                oppressionLevel: 3,
                reason: String(format: "YOLO 偵測眼睛已偏離閱讀螢幕（Yaw=%.1f°, Pitch=%.1f°）", yawDeg, pitchDeg)
            )
        }
        if absYaw > 18.0 || pitchDeg < -22.0 || pitchDeg > 18.0 {
            let score = max(45, Int((100.0 - absYaw * 1.1 - abs(pitchDeg) * 0.9).rounded()))
            return AnalysisResult(
                gazeState: .drifting,
                focusScore: score,
                oppressionLevel: 1,
                reason: String(format: "YOLO 偵測眼球視線轉動偏移（Yaw=%.1f°, Pitch=%.1f°）", yawDeg, pitchDeg)
            )
        }

        let score = max(55, min(100, Int((100.0 - absYaw * 0.45 - abs(pitchDeg) * 0.35).rounded())))
        return AnalysisResult(
            gazeState: .focused,
            focusScore: score,
            oppressionLevel: 0,
            reason: "YOLO 鎖定雙眼（\(eyeCount) 眼）專注閱讀中"
        )
    }

    static func buildInterventionCommand(
        platform: PlatformType = .ios,
        gazeState: GazeState,
        unlockSeconds: Double,
        reason: String
    ) -> InterventionCommand {
        switch gazeState {
        case .focused:
            return InterventionCommand(
                action: "NONE",
                accentHex: "#38BDF8",
                requiredGazeReturnSec: 0.0,
                dynamicIslandStatus: platform == .ios ? DynamicIslandStatus.focusing.rawValue : nil,
                reason: reason
            )
        case .drifting:
            return InterventionCommand(
                action: "VISUAL_WARNING",
                accentHex: "#FF6B35",
                requiredGazeReturnSec: 0.0,
                dynamicIslandStatus: platform == .ios ? DynamicIslandStatus.gazeDriftWarn.rawValue : nil,
                reason: reason
            )
        case .distracted:
            switch platform {
            case .android:
                return InterventionCommand(
                    action: "ANDROID_SYSTEM_ALERT_WINDOW",
                    accentHex: "#EF4444",
                    requiredGazeReturnSec: unlockSeconds,
                    dynamicIslandStatus: nil,
                    reason: "\(reason)；已下發 SYSTEM_ALERT_WINDOW 全螢幕覆蓋層指令。"
                )
            case .ios:
                return InterventionCommand(
                    action: "IOS_SCREEN_TIME_SHIELD",
                    accentHex: "#EF4444",
                    requiredGazeReturnSec: unlockSeconds,
                    dynamicIslandStatus: DynamicIslandStatus.shieldLocked.rawValue,
                    reason: "\(reason)；已觸發 Screen Time ManagedSettings 護盾並啟動 YOLO 視線回歸檢核。"
                )
            case .desktop:
                return InterventionCommand(
                    action: "DESKTOP_FULLSCREEN_EYE_ALERT",
                    accentHex: "#EF4444",
                    requiredGazeReturnSec: unlockSeconds,
                    dynamicIslandStatus: nil,
                    reason: "\(reason)；已觸發桌面端深淵之眼血紅壓迫警示。"
                )
            }
        }
    }

    static func evaluateUnlockChallenge(
        sustainedGazeSeconds: Double,
        requiredSeconds: Double,
        arkitVerified: Bool
    ) -> UnlockChallengeResponse {
        guard arkitVerified else {
            return UnlockChallengeResponse(
                unlocked: false,
                remainingSeconds: requiredSeconds,
                message: "請回到專注視線／位置，方能解除警告。"
            )
        }
        if sustainedGazeSeconds >= requiredSeconds {
            return UnlockChallengeResponse(
                unlocked: true,
                remainingSeconds: 0.0,
                message: String(format: "已穩定專注滿 %.1f 秒，恢復專注。", requiredSeconds)
            )
        }
        let remaining = ((requiredSeconds - sustainedGazeSeconds) * 100).rounded() / 100
        return UnlockChallengeResponse(
            unlocked: false,
            remainingSeconds: remaining,
            message: String(format: "持續穩定注視中，尚需 %.1f 秒。", remaining)
        )
    }
}

#if canImport(FamilyControls) && canImport(ManagedSettings)
import FamilyControls
import ManagedSettings
#endif

/// Fail-safe Screen Time bridge enforcing honest capability reporting and ManagedSettings tokens when approved.
@MainActor
final class ScreenTimeShieldBridge: ObservableObject {
    @Published var systemShieldEnabled: Bool = false
    @Published var isOSManagedSettingsEnforced: Bool = false
    @Published var authorizationLabel: String = "端側靈動島防護待命"
    @Published var shieldActiveInOS: Bool = false
    @Published var watchdogNote: String = "防卡死看門狗正常：退出或逾時自動解除護盾"
    private var lastAppliedAt: Date? = nil
    #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
    @Published var activitySelection = FamilyActivitySelection() {
        didSet {
            selectedAppTokenCount = activitySelection.applicationTokens.count + activitySelection.categoryTokens.count
        }
    }
    @Published var selectedAppTokenCount: Int = 0
    #else
    @Published var selectedAppTokenCount: Int = 0
    #endif

    func refreshStatus() {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved:
            systemShieldEnabled = true
            authorizationLabel = selectedAppTokenCount > 0
                ? "FamilyControls 系統授權已核准（已選 \(selectedAppTokenCount) 項）"
                : "FamilyControls 已授權（請於下方選擇要封鎖的 App）"
        case .denied:
            systemShieldEnabled = false
            isOSManagedSettingsEnforced = false
            shieldActiveInOS = false
            authorizationLabel = "系統 Screen Time 授權遭拒（目前僅端側護盾）"
        case .notDetermined:
            systemShieldEnabled = false
            isOSManagedSettingsEnforced = false
            shieldActiveInOS = false
            authorizationLabel = "尚未要求系統 Screen Time 授權（目前僅端側護盾）"
        @unknown default:
            systemShieldEnabled = false
            isOSManagedSettingsEnforced = false
            authorizationLabel = "Screen Time 備援待機中"
        }
        #else
        systemShieldEnabled = false
        isOSManagedSettingsEnforced = false
        shieldActiveInOS = false
        authorizationLabel = "模擬器／未簽證建置（僅端側現場鎖，未套用系統 Screen Time）"
        #endif
    }

    func requestAuthorizationIfSupported() async {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            systemShieldEnabled = (AuthorizationCenter.shared.authorizationStatus == .approved)
        } catch {
            systemShieldEnabled = false
            isOSManagedSettingsEnforced = false
            shieldActiveInOS = false
            watchdogNote = "無法取得 FamilyControls Entitlement，目前僅啟用 App 內靈動島護盾（\(error.localizedDescription)）"
        }
        #else
        systemShieldEnabled = false
        isOSManagedSettingsEnforced = false
        shieldActiveInOS = false
        watchdogNote = "模擬器／未配置 FamilyControls Entitlement：僅啟用 App 內現場鎖定，無法於系統層遮罩他廠 App"
        #endif
        refreshStatus()
    }

    func enforceShieldIfConfigured(blockedAppsCount: Int) {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
        guard systemShieldEnabled,
              AuthorizationCenter.shared.authorizationStatus == .approved else {
            shieldActiveInOS = false
            isOSManagedSettingsEnforced = false
            return
        }
        let appTokens = activitySelection.applicationTokens
        let categoryTokens = activitySelection.categoryTokens
        guard !appTokens.isEmpty || !categoryTokens.isEmpty else {
            shieldActiveInOS = false
            isOSManagedSettingsEnforced = false
            watchdogNote = "尚未在系統選擇器勾選 App Token；目前僅套用 App 內護盾（清單預設 \(blockedAppsCount) 項僅供參考）"
            return
        }
        let store = ManagedSettingsStore()
        store.shield.applications = appTokens.isEmpty ? nil : appTokens
        store.shield.applicationCategories = categoryTokens.isEmpty ? nil : .specific(categoryTokens)
        lastAppliedAt = Date()
        shieldActiveInOS = true
        isOSManagedSettingsEnforced = true
        watchdogNote = "OS Screen Time 護盾已生效（納管 \(selectedAppTokenCount) 項 · 具自動超時釋放防護）"
        #else
        // Honest fail-closed behavior when OS FamilyControls / ManagedSettings is unavailable
        shieldActiveInOS = false
        isOSManagedSettingsEnforced = false
        watchdogNote = "未具備實機 FamilyControls 系統遮罩權限；目前維持 App 內專注與靈動島現場鎖定"
        #endif
    }

    /// Emergency fail-safe clear ensuring ManagedSettings never traps the user after unlock/abort.
    func emergencyResetAllShields(reason: String = "手動／自動安全釋放") {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
        let store = ManagedSettingsStore()
        store.clearAllSettings()
        #endif
        shieldActiveInOS = false
        isOSManagedSettingsEnforced = false
        lastAppliedAt = nil
        watchdogNote = "已安全清除所有 OS 護盾（\(reason)）"
    }

    func checkFailSafeTimeout(maxLockMinutes: Int = 180) {
        guard shieldActiveInOS, let applied = lastAppliedAt else { return }
        if Date().timeIntervalSince(applied) > TimeInterval(maxLockMinutes * 60) {
            emergencyResetAllShields(reason: "看門狗超時防卡死保護")
        }
    }
}
