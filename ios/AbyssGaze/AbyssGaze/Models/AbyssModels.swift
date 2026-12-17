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
    let sessionToken: String?
    let status: String
    let platform: PlatformType
    let focusMode: FocusMode?
    let unlockGazeSeconds: Double
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case sessionToken = "session_token"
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

// MARK: - P2 Peer Gaze Co-Focus Room DTOs

struct PeerMemberState: Codable, Identifiable, Equatable {
    let memberId: String
    let displayName: String
    var equippedIrisId: String
    var mood: String
    var focusScore: Int
    var angerLevel: Int
    var isPetting: Bool
    var distractedSec: Int
    var isOnline: Bool
    var cameraEnabled: Bool = false
    var cameraFrameBase64: String? = nil
    var pendingNudgeFrom: String?
    var cheersCount: Int = 0
    var pendingCheerFrom: String? = nil
    var updatedAt: String
    var focusModeRaw: String = FocusMode.deskLock.rawValue

    var id: String { memberId }
    var focusMode: FocusMode { FocusMode(rawValue: focusModeRaw) ?? .deskLock }

    init(
        memberId: String,
        displayName: String,
        equippedIrisId: String,
        mood: String,
        focusScore: Int,
        angerLevel: Int,
        isPetting: Bool,
        distractedSec: Int,
        isOnline: Bool,
        cameraEnabled: Bool = false,
        cameraFrameBase64: String? = nil,
        pendingNudgeFrom: String?,
        cheersCount: Int = 0,
        pendingCheerFrom: String? = nil,
        updatedAt: String,
        focusModeRaw: String = FocusMode.deskLock.rawValue
    ) {
        self.memberId = memberId
        self.displayName = displayName
        self.equippedIrisId = equippedIrisId
        self.mood = mood
        self.focusScore = focusScore
        self.angerLevel = angerLevel
        self.isPetting = isPetting
        self.distractedSec = distractedSec
        self.isOnline = isOnline
        self.cameraEnabled = cameraEnabled
        self.cameraFrameBase64 = cameraFrameBase64
        self.pendingNudgeFrom = pendingNudgeFrom
        self.cheersCount = cheersCount
        self.pendingCheerFrom = pendingCheerFrom
        self.updatedAt = updatedAt
        self.focusModeRaw = focusModeRaw
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        memberId = try c.decode(String.self, forKey: .memberId)
        displayName = try c.decode(String.self, forKey: .displayName)
        equippedIrisId = try c.decodeIfPresent(String.self, forKey: .equippedIrisId) ?? "classic_amber"
        mood = try c.decodeIfPresent(String.self, forKey: .mood) ?? "IDLE"
        focusScore = try c.decodeIfPresent(Int.self, forKey: .focusScore) ?? 100
        angerLevel = try c.decodeIfPresent(Int.self, forKey: .angerLevel) ?? 1
        isPetting = try c.decodeIfPresent(Bool.self, forKey: .isPetting) ?? false
        distractedSec = try c.decodeIfPresent(Int.self, forKey: .distractedSec) ?? 0
        isOnline = try c.decodeIfPresent(Bool.self, forKey: .isOnline) ?? true
        cameraEnabled = try c.decodeIfPresent(Bool.self, forKey: .cameraEnabled) ?? false
        cameraFrameBase64 = try c.decodeIfPresent(String.self, forKey: .cameraFrameBase64)
        pendingNudgeFrom = try c.decodeIfPresent(String.self, forKey: .pendingNudgeFrom)
        cheersCount = try c.decodeIfPresent(Int.self, forKey: .cheersCount) ?? 0
        pendingCheerFrom = try c.decodeIfPresent(String.self, forKey: .pendingCheerFrom)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
        focusModeRaw = try c.decodeIfPresent(String.self, forKey: .focusModeRaw) ?? FocusMode.deskLock.rawValue
    }

    enum CodingKeys: String, CodingKey {
        case memberId = "member_id"
        case displayName = "display_name"
        case equippedIrisId = "equipped_iris_id"
        case mood
        case focusScore = "focus_score"
        case angerLevel = "anger_level"
        case isPetting = "is_petting"
        case distractedSec = "distracted_sec"
        case isOnline = "is_online"
        case cameraEnabled = "camera_enabled"
        case cameraFrameBase64 = "camera_frame_base64"
        case pendingNudgeFrom = "pending_nudge_from"
        case cheersCount = "cheers_count"
        case pendingCheerFrom = "pending_cheer_from"
        case updatedAt = "updated_at"
        case focusModeRaw = "focus_mode"
    }
}

struct RoomCreateRequest: Codable {
    let hostName: String
    let roomTitle: String
    let targetMinutes: Int
    let equippedIrisId: String
    var taskTitle: String = ""
    var hostFocusModeRaw: String = FocusMode.deskLock.rawValue

    enum CodingKeys: String, CodingKey {
        case hostName = "host_name"
        case roomTitle = "room_title"
        case targetMinutes = "target_minutes"
        case equippedIrisId = "equipped_iris_id"
        case taskTitle = "task_title"
        case hostFocusModeRaw = "host_focus_mode"
    }
}

struct RoomJoinRequest: Codable {
    let displayName: String
    let equippedIrisId: String
    var focusModeRaw: String = FocusMode.deskLock.rawValue

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case equippedIrisId = "equipped_iris_id"
        case focusModeRaw = "focus_mode"
    }
}

struct RoomSyncStartRequest: Codable {
    let hostMemberId: String?

    enum CodingKeys: String, CodingKey {
        case hostMemberId = "host_member_id"
    }
}

struct RoomHeartbeatRequest: Codable {
    let memberId: String?
    let mood: String
    let focusScore: Int
    let angerLevel: Int
    let isPetting: Bool
    let distractedSec: Int
    let equippedIrisId: String?
    let cameraEnabled: Bool?
    let cameraFrameBase64: String?
    var focusModeRaw: String? = nil

    enum CodingKeys: String, CodingKey {
        case memberId = "member_id"
        case mood
        case focusScore = "focus_score"
        case angerLevel = "anger_level"
        case isPetting = "is_petting"
        case distractedSec = "distracted_sec"
        case equippedIrisId = "equipped_iris_id"
        case cameraEnabled = "camera_enabled"
        case cameraFrameBase64 = "camera_frame_base64"
        case focusModeRaw = "focus_mode"
    }
}

struct RoomNudgeRequest: Codable {
    let fromMemberId: String?
    let targetMemberId: String

    enum CodingKeys: String, CodingKey {
        case fromMemberId = "from_member_id"
        case targetMemberId = "target_member_id"
    }
}

struct CoFocusRoomResponse: Codable, Equatable {
    let roomCode: String
    let roomTitle: String
    let targetMinutes: Int
    let allianceStreakDays: Int
    let hostMemberId: String
    let joinedMemberId: String?
    let memberToken: String?
    var members: [PeerMemberState]
    let createdAt: String
    var taskTitle: String = ""
    var sessionStatus: String = "WAITING"
    var startedAt: String? = nil

    init(
        roomCode: String,
        roomTitle: String,
        targetMinutes: Int,
        allianceStreakDays: Int,
        hostMemberId: String,
        joinedMemberId: String?,
        memberToken: String? = nil,
        members: [PeerMemberState],
        createdAt: String,
        taskTitle: String = "",
        sessionStatus: String = "WAITING",
        startedAt: String? = nil
    ) {
        self.roomCode = roomCode
        self.roomTitle = roomTitle
        self.targetMinutes = targetMinutes
        self.allianceStreakDays = allianceStreakDays
        self.hostMemberId = hostMemberId
        self.joinedMemberId = joinedMemberId
        self.memberToken = memberToken
        self.members = members
        self.createdAt = createdAt
        self.taskTitle = taskTitle
        self.sessionStatus = sessionStatus
        self.startedAt = startedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        roomCode = try c.decode(String.self, forKey: .roomCode)
        roomTitle = try c.decode(String.self, forKey: .roomTitle)
        targetMinutes = try c.decode(Int.self, forKey: .targetMinutes)
        allianceStreakDays = try c.decodeIfPresent(Int.self, forKey: .allianceStreakDays) ?? 1
        hostMemberId = try c.decode(String.self, forKey: .hostMemberId)
        joinedMemberId = try c.decodeIfPresent(String.self, forKey: .joinedMemberId)
        memberToken = try c.decodeIfPresent(String.self, forKey: .memberToken)
        members = try c.decodeIfPresent([PeerMemberState].self, forKey: .members) ?? []
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        taskTitle = try c.decodeIfPresent(String.self, forKey: .taskTitle) ?? ""
        sessionStatus = try c.decodeIfPresent(String.self, forKey: .sessionStatus) ?? "WAITING"
        startedAt = try c.decodeIfPresent(String.self, forKey: .startedAt)
    }

    enum CodingKeys: String, CodingKey {
        case roomCode = "room_code"
        case roomTitle = "room_title"
        case targetMinutes = "target_minutes"
        case allianceStreakDays = "alliance_streak_days"
        case hostMemberId = "host_member_id"
        case joinedMemberId = "joined_member_id"
        case memberToken = "member_token"
        case members
        case createdAt = "created_at"
        case taskTitle = "task_title"
        case sessionStatus = "session_status"
        case startedAt = "started_at"
    }
}

struct CoFocusSyncInvitation: Equatable {
    let roomCode: String
    let roomTitle: String
    let hostDisplayName: String
    let targetMinutes: Int
    let taskTitle: String
    let startedAtIso: String
}

enum AbyssBackendEndpointPolicy {
    private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1"]

    static func isLoopbackHost(_ host: String) -> Bool {
        loopbackHosts.contains(host.lowercased())
    }

    /// Validates user-supplied backend URL using URLComponents.
    /// Permits HTTPS for remote servers, and restricts cleartext HTTP strictly to loopback in DEBUG builds.
    static func validatedHTTPBaseURL(from raw: String, allowDebugLoopbackHTTP: Bool = {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }()) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
            return nil
        }

        if scheme == "https" {
            // Valid TLS endpoint
        } else if scheme == "http" {
            guard allowDebugLoopbackHTTP, isLoopbackHost(host) else {
                return nil
            }
        } else {
            return nil
        }

        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        return components.url
    }

    static func validatedWebSocketURL(from rawBase: String, roomCode: String) -> URL? {
        guard AbyssRoomCodePolicy.isValid(roomCode),
              let base = validatedHTTPBaseURL(from: rawBase),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased() else {
            return nil
        }
        if scheme == "https" {
            components.scheme = "wss"
        } else if scheme == "http" {
            components.scheme = "ws"
        } else {
            return nil
        }
        let basePath = components.path == "/" ? "" : components.path
        components.path = "\(basePath)/api/v1/ws/rooms/\(roomCode)"
        components.query = nil
        components.fragment = nil
        return components.url
    }

    static func isValidSessionIdentifier(_ sessionId: String) -> Bool {
        guard (4...64).contains(sessionId.count) else { return false }
        return sessionId.unicodeScalars.allSatisfy {
            ($0.value >= 48 && $0.value <= 57) // 0-9
            || ($0.value >= 65 && $0.value <= 90) // A-Z
            || ($0.value >= 97 && $0.value <= 122) // a-z
            || $0.value == 95 || $0.value == 45 // _ -
        }
    }
}

enum AbyssCoFocusSyncMath {
    private static func parseISO(_ iso: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: iso) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: iso)
    }

    static func clampedTargetMinutes(_ raw: Int) -> Int {
        min(max(raw, 5), 120)
    }

    static func isExpiredSyncedStart(targetMinutes: Int, startedAtIso: String?, now: Date = Date()) -> Bool {
        guard let startedAtIso, !startedAtIso.isEmpty, let started = parseISO(startedAtIso) else {
            return true
        }
        // Reject far-future clock skew (> 5 min) or expired contracts (< 15s remaining)
        if started.timeIntervalSince(now) > 300 {
            return true
        }
        let remaining = syncedRemainingSeconds(targetMinutes: targetMinutes, startedAtIso: startedAtIso, now: now)
        return remaining < 15
    }

    static func syncedRemainingSeconds(targetMinutes: Int, startedAtIso: String?, now: Date = Date()) -> Int {
        let clampedMinutes = min(max(targetMinutes, 1), 120)
        let total = clampedMinutes * 60
        guard let startedAtIso, !startedAtIso.isEmpty, let started = parseISO(startedAtIso) else {
            return total
        }
        let elapsed = max(0, Int(now.timeIntervalSince(started).rounded(.down)))
        return max(0, total - elapsed)
    }
}

struct RoomNudgeResponse: Codable {
    let delivered: Bool
    let message: String
}

struct RoomCheerRequest: Codable {
    let fromMemberId: String
    let targetMemberId: String
    var reactionEmoji: String = "❤️"

    enum CodingKeys: String, CodingKey {
        case fromMemberId = "from_member_id"
        case targetMemberId = "target_member_id"
        case reactionEmoji = "reaction_emoji"
    }
}

struct RoomCheerResponse: Codable {
    let delivered: Bool
    let message: String
    let targetCheersCount: Int

    enum CodingKeys: String, CodingKey {
        case delivered
        case message
        case targetCheersCount = "target_cheers_count"
    }
}

/// Detects natural focused reading/note-taking bilateral head micro-motion (e.g., turning book pages
/// or glancing down at notes and back) so the orb can respond with an empathetic tilt/nod cue.
struct FocusHeadResonanceDetector {
    private var samples: [(yawDeg: Double, timestamp: Date)] = []
    private var lastTriggerAt: Date = .distantPast

    mutating func reset() {
        samples.removeAll()
        lastTriggerAt = .distantPast
    }

    mutating func ingest(yawDeg: Double, isFocused: Bool, at now: Date = Date()) -> Bool {
        guard isFocused, abs(yawDeg) <= 20.0 else {
            samples.removeAll()
            return false
        }
        samples.append((yawDeg, now))
        samples.removeAll { now.timeIntervalSince($0.timestamp) > 2.8 }

        guard now.timeIntervalSince(lastTriggerAt) >= 10.0, samples.count >= 5 else {
            return false
        }

        var cumulativeTravel = 0.0
        var reversals = 0
        var prevDir = 0
        for i in 1..<samples.count {
            let delta = samples[i].yawDeg - samples[i - 1].yawDeg
            cumulativeTravel += abs(delta)
            if abs(delta) >= 2.2 {
                let dir = delta > 0 ? 1 : -1
                if prevDir != 0 && dir != prevDir {
                    reversals += 1
                }
                prevDir = dir
            }
        }

        if cumulativeTravel >= 12.0 && reversals >= 2 {
            lastTriggerAt = now
            samples.removeAll()
            return true
        }
        return false
    }
}

/// Enforces strict 4-digit numeric Co-Focus room codes across UI input and API requests.
enum AbyssRoomCodePolicy {
    static func sanitize(_ raw: String) -> String {
        let digitsOnly = raw.filter { $0.isASCII && $0.isNumber }
        return String(digitsOnly.prefix(4))
    }

    static func isValid(_ raw: String) -> Bool {
        raw.count == 4 && raw.allSatisfy { $0.isASCII && $0.isNumber }
    }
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
