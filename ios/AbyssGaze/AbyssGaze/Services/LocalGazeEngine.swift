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
