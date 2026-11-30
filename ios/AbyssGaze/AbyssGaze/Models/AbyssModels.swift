import Foundation
import SwiftUI

enum PlatformType: String, Codable, CaseIterable {
    case desktop = "DESKTOP"
    case android = "ANDROID"
    case ios = "IOS"
}

enum FocusMode: String, Codable, CaseIterable, Identifiable {
    case deskLock = "DESK_LOCK"
    case standGaze = "STAND_GAZE"
    case handheld = "HANDHELD"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deskLock: return "桌面防拿模式"
        case .standGaze: return "立架視線陪伴"
        case .handheld: return "手持閱讀專注"
        }
    }

    var subtitle: String {
        switch self {
        case .deskLock: return "手機放桌上，只要拿起或晃動（≥10°）立刻抓包"
        case .standGaze: return "忽略手機移動，純粹以邊緣端 YOLO 辨識眼睛是否看著書本／螢幕"
        case .handheld: return "忽略手持晃動！允許閱讀白名單軟體，並以 YOLO 監控眼球視線轉動"
        }
    }

    var badge: String {
        switch self {
        case .deskLock: return "超省電黑屏 + 陀螺儀"
        case .standGaze: return "邊緣 YOLO 讀書／螢幕"
        case .handheld: return "閱讀白名單 + YOLO 眼球"
        }
    }

    var usesCamera: Bool {
        self != .deskLock
    }
}

enum GazeState: String, Codable, Equatable {
    case focused = "FOCUSED"
    case drifting = "DRIFTING"
    case distracted = "DISTRACTED"

    var displayTitle: String {
        switch self {
        case .focused: return "專注鎖定"
        case .drifting: return "視線飄移"
        case .distracted: return "深淵封鎖"
        }
    }

    var accentColor: Color {
        switch self {
        case .focused: return Color(hex: "#38BDF8")
        case .drifting: return Color(hex: "#FF6B35")
        case .distracted: return Color(hex: "#EF4444")
        }
    }
}

enum DynamicIslandStatus: String, Codable, Equatable {
    case focusing = "FOCUSING"
    case gazeDriftWarn = "GAZE_DRIFT_WARN"
    case shieldLocked = "SHIELD_LOCKED"

    var badgeText: String {
        switch self {
        case .focusing: return "FOCUSING · 凝視監控中"
        case .gazeDriftWarn: return "GAZE_DRIFT_WARN · 視線飄移"
        case .shieldLocked: return "SHIELD_LOCKED · 護盾已啟動"
        }
    }
}

// MARK: - FastAPI Contract DTOs

struct SessionStartRequest: Codable {
    let userId: String
    let platform: PlatformType
    let focusMode: FocusMode
    let targetMinutes: Int
    let blockedApps: [String]
    let unlockGazeSeconds: Double

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case platform
        case focusMode = "focus_mode"
        case targetMinutes = "target_minutes"
        case blockedApps = "blocked_apps"
        case unlockGazeSeconds = "unlock_gaze_seconds"
    }
}

struct SessionStartResponse: Codable {
    let sessionId: String
    let status: String
    let platform: PlatformType
    let focusMode: FocusMode?
    let unlockGazeSeconds: Double
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case status
        case platform
        case focusMode = "focus_mode"
        case unlockGazeSeconds = "unlock_gaze_seconds"
        case createdAt = "created_at"
    }
}

struct GazeTelemetryRequest: Codable {
    let sessionId: String
    let platform: PlatformType
    let yawDeg: Double
    let pitchDeg: Double
    let foregroundApp: String?
    let gyroMagRadS: Double
    let tiltDeltaDeg: Double
    let accelDeltaG: Double

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case platform
        case yawDeg = "yaw_deg"
        case pitchDeg = "pitch_deg"
        case foregroundApp = "foreground_app"
        case gyroMagRadS = "gyro_mag_rad_s"
        case tiltDeltaDeg = "tilt_delta_deg"
        case accelDeltaG = "accel_delta_g"
    }
}

struct InterventionCommand: Codable, Equatable {
    let action: String
    let accentHex: String
    let requiredGazeReturnSec: Double
    let dynamicIslandStatus: String?
    let reason: String

    enum CodingKeys: String, CodingKey {
        case action
        case accentHex = "accent_hex"
        case requiredGazeReturnSec = "required_gaze_return_sec"
        case dynamicIslandStatus = "dynamic_island_status"
        case reason
    }
}

struct GazeTelemetryResponse: Codable {
    let sessionId: String
    let gazeState: GazeState
    let focusScore: Int
    let oppressionLevel: Int
    let intervention: InterventionCommand

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case gazeState = "gaze_state"
        case focusScore = "focus_score"
        case oppressionLevel = "oppression_level"
        case intervention
    }
}

struct UnlockChallengeRequest: Codable {
    let sessionId: String
    let sustainedGazeSeconds: Double
    let arkitOrMediapipeVerified: Bool

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case sustainedGazeSeconds = "sustained_gaze_seconds"
        case arkitOrMediapipeVerified = "arkit_or_mediapipe_verified"
    }
}

struct UnlockChallengeResponse: Codable {
    let unlocked: Bool
    let remainingSeconds: Double
    let message: String

    enum CodingKeys: String, CodingKey {
        case unlocked
        case remainingSeconds = "remaining_seconds"
        case message
    }
}

struct SessionSummaryResponse: Codable {
    let sessionId: String
    let userId: String
    let platform: PlatformType
    let status: String
    let totalTelemetryFrames: Int
    let distractionCount: Int
    let locked: Bool
    let averageFocusScore: Double

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case userId = "user_id"
        case platform
        case status
        case totalTelemetryFrames = "total_telemetry_frames"
        case distractionCount = "distraction_count"
        case locked
        case averageFocusScore = "average_focus_score"
    }
}

struct TelemetryEventLog: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let gazeState: GazeState
    let focusScore: Int
    let oppressionLevel: Int
    let message: String
}

extension Color {
    static let abyssBackground = Color(hex: "#F3F1EC")
    static let abyssCard = Color(hex: "#FFFFFF")
    static let abyssBorder = Color(hex: "#E5DFD3")
    static let abyssFocus = Color(hex: "#D97706")
    static let abyssWarn = Color(hex: "#EA580C")
    static let abyssAlert = Color(hex: "#DC2626")
    static let abyssInk = Color(hex: "#2B2623")

    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (255, 255, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
