import ActivityKit
import Foundation

struct AbyssGazeActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var mood: String          // "IDLE" | "CURIOUS" | "ANGRY" | "JOYFUL"
        var focusScore: Int
        var speechBubble: String
        var isAngryAlert: Bool
        var bounceUp: Bool = false
        var yawDeg: Double = 0.0
        var pitchDeg: Double = 0.0
        var angerLevel: Int = 1
        var distractedSince: Date? = nil
    }

    var focusModeTitle: String
    var sessionStartDate: Date
}

enum AbyssPenaltyPolicy {
    static func angerLevel(forDistractedElapsed elapsed: TimeInterval) -> Int {
        if elapsed < 5.8 { return 1 }
        if elapsed < 10.2 { return 2 }
        if elapsed < 13.4 { return 3 }
        return 4
    }

    static func unlockSeconds(forAngerLevel level: Int) -> Double {
        switch min(4, max(1, level)) {
        case 1: return 3.0
        case 2: return 6.0
        case 3: return 10.0
        default: return 15.0
        }
    }

    static func requiresPetting(forAngerLevel level: Int) -> Bool {
        min(4, max(1, level)) >= 3
    }

    static func coolingAngerLevel(peakAnger: Int, recoveryProgress: Double) -> Int {
        let clampedPeak = min(4, max(1, peakAnger))
        let remaining = max(0.0, 1.0 - max(0.0, min(1.0, recoveryProgress)))
        return max(1, min(clampedPeak, Int(ceil(remaining * Double(clampedPeak)))))
    }
}

enum AbyssGazeSharedState {
    // Fallback to standard defaults when App Group entitlement is not configured on free/simulator builds.
    static let suiteName = "group.com.abyssgaze.shared"

    static var store: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static func saveSnapshot(
        mood: String,
        modeTitle: String,
        focusScore: Int,
        statusText: String,
        yawDeg: Double = 0.0,
        pitchDeg: Double = 0.0,
        angerLevel: Int = 1
    ) {
        store.set(mood, forKey: "abyss_mood")
        store.set(modeTitle, forKey: "abyss_mode")
        store.set(focusScore, forKey: "abyss_score")
        store.set(statusText, forKey: "abyss_status")
        store.set(yawDeg, forKey: "abyss_yaw")
        store.set(pitchDeg, forKey: "abyss_pitch")
        store.set(angerLevel, forKey: "abyss_anger_level")
    }

    static func loadSnapshot() -> (mood: String, modeTitle: String, focusScore: Int, statusText: String, yawDeg: Double, pitchDeg: Double, angerLevel: Int) {
        let mood = store.string(forKey: "abyss_mood") ?? "IDLE"
        let mode = store.string(forKey: "abyss_mode") ?? "待機陪伴"
        let score = store.object(forKey: "abyss_score") as? Int ?? 100
        let status = store.string(forKey: "abyss_status") ?? "正在凝視守護你的專注"
        let yawDeg = store.double(forKey: "abyss_yaw")
        let pitchDeg = store.double(forKey: "abyss_pitch")
        let angerLevel = max(1, store.integer(forKey: "abyss_anger_level"))
        return (mood, mode, score, status, yawDeg, pitchDeg, angerLevel)
    }
}
