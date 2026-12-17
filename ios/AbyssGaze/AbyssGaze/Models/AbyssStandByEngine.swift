import Foundation
import Security

enum AbyssStandByDisplayStyle: String, Codable, CaseIterable, Equatable {
    case companion
    case minimalClock
    case readingBuddy
}

enum AbyssStandByPhase: String, Codable, Equatable {
    case idle
    case focusing
    case resting
    case angry
    case victory
}

struct AbyssStandByState: Codable, Equatable {
    var phase: AbyssStandByPhase = .idle
    var mood: String = "IDLE"
    var modeTitle: String = "待機陪伴"
    var focusScore: Int = 100
    var speechBubble: String = "輕觸眼靈互動 · 隨時開跑"
    var yawDeg: Double = 0.0
    var pitchDeg: Double = 0.0
    var pokeDirection: Double = 0.0
    var angerLevel: Int = 1
    var irisStyleId: String = AbyssIrisSkin.classicAmber.rawValue
    var personalityId: String = AbyssPersonalityTone.tsundereSupervisor.rawValue
    var targetMinutes: Int = 25
    var taskTitle: String = ""
    var streakDays: Int = 0
    var bondLevel: Int = 1
    var focusStartDate: Date? = nil
    var focusEndDate: Date? = nil
    var pausedRemainingSeconds: Int? = nil
    var restEndDate: Date? = nil
    var reactionExpiresAt: Date? = nil
    var interactionCount: Int = 0
    var victoryBonusCount: Int = 0
    var focusCompletionRecorded: Bool = false
    var source: String = "app"
    var soothedByStandByAt: Date? = nil
    var isTouchGuardLocked: Bool = false
    var silentPeerCount: Int = 0
    var pendingEndConfirmExpiresAt: Date? = nil
    var launchNonce: String? = nil
    var updatedAt: Date = Date()

    init(
        phase: AbyssStandByPhase = .idle,
        mood: String = "IDLE",
        modeTitle: String = "待機陪伴",
        focusScore: Int = 100,
        speechBubble: String = "輕觸眼靈互動 · 隨時開跑",
        yawDeg: Double = 0.0,
        pitchDeg: Double = 0.0,
        pokeDirection: Double = 0.0,
        angerLevel: Int = 1,
        irisStyleId: String = AbyssIrisSkin.classicAmber.rawValue,
        personalityId: String = AbyssPersonalityTone.tsundereSupervisor.rawValue,
        targetMinutes: Int = 25,
        taskTitle: String = "",
        streakDays: Int = 0,
        bondLevel: Int = 1,
        focusStartDate: Date? = nil,
        focusEndDate: Date? = nil,
        pausedRemainingSeconds: Int? = nil,
        restEndDate: Date? = nil,
        reactionExpiresAt: Date? = nil,
        interactionCount: Int = 0,
        victoryBonusCount: Int = 0,
        focusCompletionRecorded: Bool = false,
        source: String = "app",
        soothedByStandByAt: Date? = nil,
        isTouchGuardLocked: Bool = false,
        silentPeerCount: Int = 0,
        pendingEndConfirmExpiresAt: Date? = nil,
        launchNonce: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.phase = phase
        self.mood = mood
        self.modeTitle = modeTitle
        self.focusScore = focusScore
        self.speechBubble = speechBubble
        self.yawDeg = yawDeg
        self.pitchDeg = pitchDeg
        self.pokeDirection = pokeDirection
        self.angerLevel = angerLevel
        self.irisStyleId = irisStyleId
        self.personalityId = personalityId
        self.targetMinutes = targetMinutes
        self.taskTitle = taskTitle
        self.streakDays = streakDays
        self.bondLevel = bondLevel
        self.focusStartDate = focusStartDate
        self.focusEndDate = focusEndDate
        self.pausedRemainingSeconds = pausedRemainingSeconds
        self.restEndDate = restEndDate
        self.reactionExpiresAt = reactionExpiresAt
        self.interactionCount = interactionCount
        self.victoryBonusCount = victoryBonusCount
        self.focusCompletionRecorded = focusCompletionRecorded
        self.source = source
        self.soothedByStandByAt = soothedByStandByAt
        self.isTouchGuardLocked = isTouchGuardLocked
        self.silentPeerCount = silentPeerCount
        self.pendingEndConfirmExpiresAt = pendingEndConfirmExpiresAt
        self.launchNonce = launchNonce
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phase = try c.decodeIfPresent(AbyssStandByPhase.self, forKey: .phase) ?? .idle
        mood = try c.decodeIfPresent(String.self, forKey: .mood) ?? "IDLE"
        modeTitle = try c.decodeIfPresent(String.self, forKey: .modeTitle) ?? "待機陪伴"
        focusScore = try c.decodeIfPresent(Int.self, forKey: .focusScore) ?? 100
        speechBubble = try c.decodeIfPresent(String.self, forKey: .speechBubble) ?? "輕觸眼靈互動 · 隨時開跑"
        yawDeg = try c.decodeIfPresent(Double.self, forKey: .yawDeg) ?? 0.0
        pitchDeg = try c.decodeIfPresent(Double.self, forKey: .pitchDeg) ?? 0.0
        pokeDirection = try c.decodeIfPresent(Double.self, forKey: .pokeDirection) ?? 0.0
        angerLevel = try c.decodeIfPresent(Int.self, forKey: .angerLevel) ?? 1
        irisStyleId = try c.decodeIfPresent(String.self, forKey: .irisStyleId) ?? AbyssIrisSkin.classicAmber.rawValue
        personalityId = try c.decodeIfPresent(String.self, forKey: .personalityId) ?? AbyssPersonalityTone.tsundereSupervisor.rawValue
        targetMinutes = try c.decodeIfPresent(Int.self, forKey: .targetMinutes) ?? 25
        taskTitle = try c.decodeIfPresent(String.self, forKey: .taskTitle) ?? ""
        streakDays = try c.decodeIfPresent(Int.self, forKey: .streakDays) ?? 0
        bondLevel = try c.decodeIfPresent(Int.self, forKey: .bondLevel) ?? 1
        focusStartDate = try c.decodeIfPresent(Date.self, forKey: .focusStartDate)
        focusEndDate = try c.decodeIfPresent(Date.self, forKey: .focusEndDate)
        pausedRemainingSeconds = try c.decodeIfPresent(Int.self, forKey: .pausedRemainingSeconds)
        restEndDate = try c.decodeIfPresent(Date.self, forKey: .restEndDate)
        reactionExpiresAt = try c.decodeIfPresent(Date.self, forKey: .reactionExpiresAt)
        interactionCount = try c.decodeIfPresent(Int.self, forKey: .interactionCount) ?? 0
        victoryBonusCount = try c.decodeIfPresent(Int.self, forKey: .victoryBonusCount) ?? 0
        focusCompletionRecorded = try c.decodeIfPresent(Bool.self, forKey: .focusCompletionRecorded) ?? false
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "app"
        soothedByStandByAt = try c.decodeIfPresent(Date.self, forKey: .soothedByStandByAt)
        isTouchGuardLocked = try c.decodeIfPresent(Bool.self, forKey: .isTouchGuardLocked) ?? false
        silentPeerCount = try c.decodeIfPresent(Int.self, forKey: .silentPeerCount) ?? 0
        pendingEndConfirmExpiresAt = try c.decodeIfPresent(Date.self, forKey: .pendingEndConfirmExpiresAt)
        launchNonce = try c.decodeIfPresent(String.self, forKey: .launchNonce)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

struct AbyssStandByResolvedSnapshot: Equatable {
    let phase: AbyssStandByPhase
    let mood: String
    let modeTitle: String
    let focusScore: Int
    let speechBubble: String
    let yawDeg: Double
    let pitchDeg: Double
    let pokeDirection: Double
    let angerLevel: Int
    let irisStyleId: String
    let personalityId: String
    let targetMinutes: Int
    let taskTitle: String
    let streakDays: Int
    let bondLevel: Int
    let focusStartDate: Date?
    let focusEndDate: Date?
    let restEndDate: Date?
    let victoryBonusCount: Int
    let isReacting: Bool
    let isDrowsy: Bool
    let isBlinking: Bool
    let isReadingBook: Bool
    let isTouchGuardLocked: Bool
    let silentPeerCount: Int
    let isEndConfirmationArmed: Bool
    let launchNonce: String?
}

enum AbyssStandByEngine {
    static let durationPresets: [Int] = AbyssRetentionPolicy.presetDurationsMinutes
    static let stateKey = "abyss_standby_widget_state_v1"

    static func generateLaunchNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        return (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func widgetDeepLinkURL(host: String = "focus", launchNonce: String?) -> URL {
        guard let launchNonce, launchNonce.count >= 16,
              var components = URLComponents(string: "abyssgaze://\(host)") else {
            return URL(string: "abyssgaze://home")!
        }
        components.queryItems = [URLQueryItem(name: "token", value: launchNonce)]
        return components.url ?? URL(string: "abyssgaze://home")!
    }

    static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count, !a.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }

    static func loadState(
        from defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        if let data = defaults.data(forKey: stateKey),
           var decoded = try? JSONDecoder().decode(AbyssStandByState.self, from: data) {
            decoded.irisStyleId = profile.equippedIrisId
            decoded.personalityId = profile.personalityId
            decoded.streakDays = profile.streakDays
            decoded.bondLevel = profile.bondLevel
            return decoded
        }

        let snap = AbyssGazeSharedState.loadSnapshot(from: defaults)
        let isDrowsy = AbyssRetentionPolicy.isDrowsyRecall(profile, now: now)
        return AbyssStandByState(
            phase: snap.mood == "ANGRY" ? .angry : (snap.mood == "RESTING" ? .resting : .idle),
            mood: isDrowsy && snap.mood == "IDLE" ? "DROWSY" : snap.mood,
            modeTitle: isDrowsy ? "眼靈打瞌睡中" : snap.modeTitle,
            focusScore: snap.focusScore,
            speechBubble: isDrowsy ? "超過 3 天未見，點我喚醒 💤" : snap.statusText,
            yawDeg: snap.yawDeg,
            pitchDeg: snap.pitchDeg,
            angerLevel: snap.angerLevel,
            irisStyleId: profile.equippedIrisId,
            personalityId: profile.personalityId,
            targetMinutes: 25,
            streakDays: profile.streakDays,
            bondLevel: profile.bondLevel,
            launchNonce: generateLaunchNonce(),
            updatedAt: now
        )
    }

    static func saveState(
        _ state: AbyssStandByState,
        to defaults: UserDefaults = AbyssGazeSharedState.store
    ) {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: stateKey)
        }
        AbyssGazeSharedState.saveSnapshot(
            mood: state.mood,
            modeTitle: state.modeTitle,
            focusScore: state.focusScore,
            statusText: state.speechBubble,
            yawDeg: state.yawDeg,
            pitchDeg: state.pitchDeg,
            angerLevel: state.angerLevel,
            irisStyleId: state.irisStyleId,
            to: defaults
        )
    }

    /// Normalizes elapsed timers (resting 60s expiry, focus completion, reaction expiry) at `now`.
    static func normalizedState(
        _ raw: AbyssStandByState,
        profile: AbyssUserProfile,
        at now: Date
    ) -> AbyssStandByState {
        var next = raw
        next.irisStyleId = profile.equippedIrisId
        next.personalityId = profile.personalityId
        next.streakDays = profile.streakDays
        next.bondLevel = profile.bondLevel

        if next.phase == .resting, let restEnd = next.restEndDate, now >= restEnd {
            let rem = max(1, next.pausedRemainingSeconds ?? (next.targetMinutes * 60))
            next.phase = .focusing
            next.focusStartDate = restEnd
            next.focusEndDate = restEnd.addingTimeInterval(TimeInterval(rem))
            next.pausedRemainingSeconds = nil
            next.restEndDate = nil
            next.modeTitle = next.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "StandBy 專注守護"
                : next.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if next.reactionExpiresAt == nil || now >= next.reactionExpiresAt! {
                next.mood = "IDLE"
                next.speechBubble = "歇息完畢，繼續守護契約！"
                next.yawDeg = 0
                next.pitchDeg = 0
            }
        }

        if next.phase == .focusing, let focusEnd = next.focusEndDate, now >= focusEnd {
            next.phase = .victory
            next.mood = "JOYFUL"
            next.modeTitle = "契約達成！"
            next.yawDeg = 0
            next.pitchDeg = 0
            next.pokeDirection = 0
            next.reactionExpiresAt = nil
            next.speechBubble = "契約達成！點我摸頭 +XP 🎉"
        }

        if let endExp = next.pendingEndConfirmExpiresAt, now >= endExp {
            next.pendingEndConfirmExpiresAt = nil
        }

        if let exp = next.reactionExpiresAt, now >= exp {
            next.reactionExpiresAt = nil
            next.pokeDirection = 0
            let tone = AbyssPersonalityTone(rawValue: next.personalityId) ?? .tsundereSupervisor
            let cleanTask = next.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            switch next.phase {
            case .idle:
                if AbyssRetentionPolicy.isDrowsyRecall(profile, now: now) {
                    next.mood = "DROWSY"
                    next.modeTitle = "眼靈打瞌睡中"
                    next.yawDeg = 0
                    next.pitchDeg = -4
                    next.speechBubble = "好久沒見了…點我喚醒 💤"
                } else {
                    next.mood = "IDLE"
                    next.modeTitle = "待機陪伴"
                    next.yawDeg = 0
                    next.pitchDeg = 0
                    next.speechBubble = cleanTask.isEmpty ? idleBaselineCopy(tone: tone) : "待命守護【\(cleanTask)】"
                }
            case .focusing:
                next.mood = "IDLE"
                next.modeTitle = cleanTask.isEmpty ? "StandBy 專注中" : cleanTask
                next.yawDeg = 0
                next.pitchDeg = 0
                next.speechBubble = cleanTask.isEmpty ? focusingBaselineCopy(tone: tone) : "盯著你守護【\(cleanTask)】👀"
            case .resting:
                next.mood = "RESTING"
                next.modeTitle = "合眼護眼歇息"
                next.yawDeg = 0
                next.pitchDeg = 0
                next.speechBubble = "合眼歇息中 · 護眼 60s"
            case .angry:
                next.mood = "ANGRY"
                next.modeTitle = "抓包生氣 Lv.\(min(4, max(1, next.angerLevel)))"
                next.yawDeg = 0
                next.pitchDeg = 0
                next.speechBubble = next.angerLevel >= 3 ? "快點摸摸我消氣啦 💢" : "別分心！點我撫摸歸位"
            case .victory:
                next.mood = "JOYFUL"
                next.modeTitle = "契約達成！"
                next.yawDeg = 0
                next.pitchDeg = 0
                next.speechBubble = "契約達成！點我摸頭 +XP 🎉"
            }
        }

        return next
    }

    private static let livingIntroDelay: TimeInterval = 6.0
    private static let livingCycleDuration: TimeInterval = 60.0
    private static let livingCycleOffsets: [TimeInterval] = [0, 6, 8, 14, 22, 24, 34, 46]
    private static let distantLivingOffsets: [TimeInterval] = [0, 14, 34]

    static func resolvedEntry(
        state raw: AbyssStandByState,
        profile: AbyssUserProfile,
        displayStyle: AbyssStandByDisplayStyle = .companion,
        at date: Date
    ) -> AbyssStandByResolvedSnapshot {
        var resolved = normalizedState(raw, profile: profile, at: date)
        let isReacting = resolved.reactionExpiresAt.map { date < $0 } ?? false
        let isDrowsy = resolved.phase == .idle
            && !isReacting
            && AbyssRetentionPolicy.isDrowsyRecall(profile, now: date)
        var isBlinking = false
        var isReadingBook = false

        if isDrowsy {
            resolved.mood = "DROWSY"
            resolved.modeTitle = "眼靈打瞌睡中"
            resolved.speechBubble = "超過 3 天未見，點我喚醒 💤"
            resolved.yawDeg = 0
            resolved.pitchDeg = -4
        } else if isReacting {
            if resolved.mood == "READING" && displayStyle != .minimalClock {
                isReadingBook = true
            }
        } else if resolved.phase == .idle || resolved.phase == .focusing {
            let anchor = raw.reactionExpiresAt ?? raw.updatedAt
            let since = max(0, date.timeIntervalSince(anchor))
            let isFocusing = resolved.phase == .focusing
            let cleanTask = resolved.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)

            if since < livingIntroDelay {
                if displayStyle == .readingBuddy {
                    isReadingBook = true
                    resolved.pitchDeg = -22.0
                }
            } else {
                let cyclePos = (since - livingIntroDelay).truncatingRemainder(dividingBy: livingCycleDuration)
                let showBook = (displayStyle != .minimalClock)
                let alwaysBook = (displayStyle == .readingBuddy)

                switch cyclePos {
                case 0..<6:
                    resolved.mood = "IDLE"
                    resolved.yawDeg = 0
                    resolved.pitchDeg = alwaysBook ? -22.0 : 0
                    isReadingBook = alwaysBook
                case 6..<8:
                    resolved.mood = "IDLE"
                    resolved.yawDeg = 0
                    resolved.pitchDeg = alwaysBook ? -22.0 : 0
                    isBlinking = true
                    isReadingBook = alwaysBook
                case 8..<14:
                    resolved.mood = "CURIOUS"
                    resolved.yawDeg = resolved.interactionCount.isMultiple(of: 2) ? -14.0 : 14.0
                    resolved.pitchDeg = -4.0
                    isReadingBook = alwaysBook
                    resolved.speechBubble = isFocusing
                        ? "盯——節奏很穩喔，繼續！👀"
                        : "發什麼呆？有在陪你喔 ✨"
                case 14..<22:
                    resolved.mood = showBook ? "READING" : "CURIOUS"
                    resolved.yawDeg = showBook ? -13.0 : -8.0
                    resolved.pitchDeg = showBook ? -23.0 : -2.0
                    isReadingBook = showBook
                    if cleanTask.isEmpty {
                        resolved.speechBubble = isFocusing
                            ? "翻書陪你專注用功 📖"
                            : "低頭看書中…隨時開跑 📖"
                    }
                case 22..<24:
                    resolved.mood = "IDLE"
                    resolved.yawDeg = 0
                    resolved.pitchDeg = showBook ? -22.0 : 0
                    isBlinking = true
                    isReadingBook = showBook
                case 24..<34:
                    resolved.mood = showBook ? "READING" : "IDLE"
                    resolved.yawDeg = showBook ? 13.0 : 8.0
                    resolved.pitchDeg = showBook ? -23.0 : -2.0
                    isReadingBook = showBook
                    if cleanTask.isEmpty {
                        resolved.speechBubble = isFocusing
                            ? "翻到下一頁啦，穩穩推進 📖"
                            : "讀到精彩處了…一起專注？📖"
                    }
                case 34..<46:
                    resolved.mood = "CURIOUS"
                    resolved.yawDeg = resolved.interactionCount.isMultiple(of: 2) ? 15.0 : -15.0
                    resolved.pitchDeg = -6.0
                    isReadingBook = alwaysBook
                    resolved.speechBubble = isFocusing
                        ? "盯——你有認真沒偷懶吧？👀"
                        : "有在看書嗎？隨時點我開跑 ✨"
                default:
                    resolved.mood = "IDLE"
                    resolved.yawDeg = 0
                    resolved.pitchDeg = alwaysBook ? -22.0 : 0
                    isReadingBook = alwaysBook
                }
            }
        }

        let isEndConfirmationArmed = resolved.pendingEndConfirmExpiresAt.map { date < $0 } ?? false

        return AbyssStandByResolvedSnapshot(
            phase: resolved.phase,
            mood: resolved.mood,
            modeTitle: resolved.modeTitle,
            focusScore: resolved.focusScore,
            speechBubble: resolved.speechBubble,
            yawDeg: resolved.yawDeg,
            pitchDeg: resolved.pitchDeg,
            pokeDirection: resolved.pokeDirection,
            angerLevel: min(4, max(1, resolved.angerLevel)),
            irisStyleId: resolved.irisStyleId,
            personalityId: resolved.personalityId,
            targetMinutes: resolved.targetMinutes,
            taskTitle: resolved.taskTitle,
            streakDays: resolved.streakDays,
            bondLevel: resolved.bondLevel,
            focusStartDate: resolved.focusStartDate,
            focusEndDate: resolved.focusEndDate,
            restEndDate: resolved.restEndDate,
            victoryBonusCount: resolved.victoryBonusCount,
            isReacting: isReacting,
            isDrowsy: isDrowsy,
            isBlinking: isBlinking,
            isReadingBook: isReadingBook,
            isTouchGuardLocked: resolved.isTouchGuardLocked,
            silentPeerCount: max(0, resolved.silentPeerCount),
            isEndConfirmationArmed: isEndConfirmationArmed,
            launchNonce: resolved.launchNonce
        )
    }

    static func timelineDates(
        for state: AbyssStandByState,
        displayStyle: AbyssStandByDisplayStyle = .companion,
        from now: Date = Date()
    ) -> [Date] {
        var dates: [Date] = [now]

        if let exp = state.reactionExpiresAt, exp > now, exp.timeIntervalSince(now) <= 900 {
            dates.append(exp)
        }
        if let endExp = state.pendingEndConfirmExpiresAt, endExp > now, endExp.timeIntervalSince(now) <= 900 {
            dates.append(endExp)
        }

        if state.phase == .resting, let restEnd = state.restEndDate, restEnd > now {
            dates.append(restEnd)
            if let rem = state.pausedRemainingSeconds {
                let resumedFinish = restEnd.addingTimeInterval(TimeInterval(max(1, rem)))
                if resumedFinish.timeIntervalSince(now) <= 7200 {
                    dates.append(resumedFinish)
                }
            }
        }

        if state.phase == .focusing, let focusEnd = state.focusEndDate, focusEnd > now, focusEnd.timeIntervalSince(now) <= 7200 {
            dates.append(focusEnd)
        }

        // Exact minute ticks over next 7 minutes so Text(..., style: .time) never freezes behind status bar.
        let calendar = Calendar.current
        if let nextMinute = calendar.nextDate(
            after: now,
            matching: DateComponents(second: 0),
            matchingPolicy: .nextTime,
            direction: .forward
        ) {
            for minuteOffset in 0..<7 {
                dates.append(nextMinute.addingTimeInterval(TimeInterval(minuteOffset * 60)))
            }
        }

        if state.phase == .idle || state.phase == .focusing {
            let anchor = state.reactionExpiresAt ?? state.updatedAt
            let upperBound = min(state.focusEndDate ?? now.addingTimeInterval(420), now.addingTimeInterval(420))
            let detailHorizon = now.addingTimeInterval(180)

            let introDate = anchor.addingTimeInterval(livingIntroDelay)
            if introDate > now && introDate < upperBound {
                dates.append(introDate)
            }

            let earliestCycleOffset = max(0, now.timeIntervalSince(introDate))
            let startCycle = Int(floor(earliestCycleOffset / livingCycleDuration))
            for cycleIdx in startCycle..<(startCycle + 7) {
                let cycleStart = introDate.addingTimeInterval(TimeInterval(cycleIdx) * livingCycleDuration)
                let offsets = cycleStart < detailHorizon ? livingCycleOffsets : distantLivingOffsets
                for offset in offsets {
                    if displayStyle == .minimalClock && (offset == 22 || offset == 24) {
                        continue
                    }
                    let d = cycleStart.addingTimeInterval(offset)
                    if d > now.addingTimeInterval(0.4) && d < upperBound {
                        dates.append(d)
                    }
                }
            }
        }

        // Deduplicate timestamps closer than 0.4s and preserve ascending order.
        let sorted = dates.sorted()
        var unique: [Date] = []
        for d in sorted {
            if let last = unique.last, abs(d.timeIntervalSince(last)) < 0.4 {
                continue
            }
            unique.append(d)
        }
        return unique
    }

    // MARK: - Interactive Widget Actions

    @discardableResult
    static func tapEye(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        var profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)
        let tone = profile.personalityTone
        let wasDrowsy = state.phase == .idle && (state.mood == "DROWSY" || AbyssRetentionPolicy.isDrowsyRecall(profile, now: now))

        if wasDrowsy {
            profile.lastActiveSessionAt = now
            AbyssGazeSharedState.saveProfile(profile, to: defaults)
            state.interactionCount += 1
            state.mood = "JOYFUL"
            state.modeTitle = "已喚醒！"
            state.yawDeg = 0
            state.pitchDeg = 0
            state.pokeDirection = 0
            state.speechBubble = drowsyWakeCopy(tone: tone)
            state.reactionExpiresAt = now.addingTimeInterval(4.0)
            state.updatedAt = now
            saveState(state, to: defaults)
            return state
        }

        if state.phase == .victory {
            profile = commitCompletedStandBySessionIfNeeded(state: &state, profile: profile, now: now)
            if state.victoryBonusCount < 5 {
                let res = AbyssRetentionPolicy.applyVictoryRewardStroke(
                    to: profile,
                    currentBonusCount: state.victoryBonusCount,
                    now: now
                )
                profile = res.profile
                state.victoryBonusCount += 1
                AbyssGazeSharedState.saveProfile(profile, to: defaults)
                state.speechBubble = "摸頭嘉獎 +\(res.xpAdded) XP (\(state.victoryBonusCount)/5) 💛"
            } else {
                state.speechBubble = "好滿足！點下方完成開新契約 ✨"
            }
            state.interactionCount += 1
            state.mood = "JOYFUL"
            state.modeTitle = "摸頭慶祝中"
            state.yawDeg = 0
            state.pitchDeg = -3
            state.reactionExpiresAt = now.addingTimeInterval(3.2)
            state.updatedAt = now
            saveState(state, to: defaults)
            return state
        }

        if state.phase == .angry {
            return sootheAngerStep(state: state, profile: profile, in: defaults, now: now)
        }

        if state.phase == .resting {
            state.interactionCount += 1
            state.mood = "CURIOUS"
            state.yawDeg = state.interactionCount.isMultiple(of: 2) ? 16 : -16
            state.pitchDeg = -4
            state.speechBubble = "偷看你一眼…好好合眼休息 👀"
            state.reactionExpiresAt = now.addingTimeInterval(2.6)
            state.updatedAt = now
            saveState(state, to: defaults)
            return state
        }

        if state.phase == .focusing && state.isTouchGuardLocked {
            state.mood = "READING"
            state.yawDeg = 0
            state.pitchDeg = -20.0
            state.pokeDirection = 0
            state.speechBubble = "💧 防誤觸鎖保護中 · 安心翻書陪伴"
            state.reactionExpiresAt = now.addingTimeInterval(2.6)
            state.updatedAt = now
            saveState(state, to: defaults)
            return state
        }

        // Idle or active focusing playful tactile reactions (4/5 keep eyes wide open!)
        state.interactionCount += 1
        var duration: TimeInterval = 4.0
        switch state.interactionCount % 5 {
        case 1:
            state.mood = "PETTING"
            state.yawDeg = 0
            state.pitchDeg = -4
            state.pokeDirection = 0
            state.speechBubble = pettingReactionCopy(tone: tone)
            duration = 3.8
        case 2:
            let dir = state.interactionCount.isMultiple(of: 2) ? 1.0 : -1.0
            state.mood = "STARTLED"
            state.pokeDirection = dir
            state.yawDeg = dir * 16.0
            state.pitchDeg = 8.0
            state.speechBubble = pokeReactionCopy(tone: tone)
            duration = 4.0
        case 3:
            state.mood = "CURIOUS"
            state.pokeDirection = 0
            state.yawDeg = state.interactionCount.isMultiple(of: 2) ? 20.0 : -20.0
            state.pitchDeg = -8.0
            state.speechBubble = curiousCheckCopy(tone: tone, isFocusing: state.phase == .focusing)
            duration = 4.5
        case 4:
            state.mood = "READING"
            state.pokeDirection = 0
            state.yawDeg = state.interactionCount.isMultiple(of: 2) ? -10.0 : 10.0
            state.pitchDeg = -23.0
            state.speechBubble = readingReactionCopy(tone: tone, isFocusing: state.phase == .focusing)
            duration = 7.5
        default:
            state.mood = "JOYFUL"
            state.pokeDirection = 0
            state.yawDeg = 0
            state.pitchDeg = 0
            state.speechBubble = squishCheerCopy(tone: tone, isFocusing: state.phase == .focusing)
            duration = 4.5
        }
        state.reactionExpiresAt = now.addingTimeInterval(duration)
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func sootheAnger(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        let state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)
        guard state.phase == .angry else {
            return tapEye(in: defaults, now: now)
        }
        return sootheAngerStep(state: state, profile: profile, in: defaults, now: now)
    }

    private static func sootheAngerStep(
        state initial: AbyssStandByState,
        profile: AbyssUserProfile,
        in defaults: UserDefaults,
        now: Date
    ) -> AbyssStandByState {
        var state = initial
        state.interactionCount += 1
        state.soothedByStandByAt = now
        let tone = profile.personalityTone

        if state.angerLevel > 1 {
            state.angerLevel -= 1
            state.mood = "PETTING"
            state.yawDeg = 0
            state.pitchDeg = -4
            state.pokeDirection = 0
            state.modeTitle = "撫摸消氣中 Lv.\(state.angerLevel)"
            state.speechBubble = "消氣中 Lv.\(state.angerLevel)…再撫摸一下 💛"
            state.reactionExpiresAt = now.addingTimeInterval(2.8)
        } else {
            let stillFocusing = state.focusEndDate.map { $0 > now } ?? false
            state.phase = stillFocusing ? .focusing : .idle
            state.angerLevel = 1
            state.focusScore = max(state.focusScore, 92)
            state.mood = "JOYFUL"
            state.yawDeg = 0
            state.pitchDeg = 0
            state.pokeDirection = 0
            state.modeTitle = stillFocusing ? "專注守護中" : "待機陪伴"
            state.speechBubble = forgivenCopy(tone: tone)
            state.reactionExpiresAt = now.addingTimeInterval(3.5)
        }
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func cycleDuration(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)
        let idx = durationPresets.firstIndex(of: state.targetMinutes) ?? -1
        let nextMinutes = durationPresets[(idx + 1) % durationPresets.count]
        state.targetMinutes = nextMinutes
        state.interactionCount += 1
        state.mood = "CURIOUS"
        state.yawDeg = 12
        state.pitchDeg = -14
        state.pokeDirection = 0
        state.speechBubble = "目標設為 \(AbyssDialMath.formattedDurationTitle(nextMinutes)) ✨"
        state.reactionExpiresAt = now.addingTimeInterval(2.8)
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func startFocus(
        minutesOverride: Int? = nil,
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        var profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        if AbyssRetentionPolicy.isDrowsyRecall(profile, now: now) {
            profile.lastActiveSessionAt = now
            AbyssGazeSharedState.saveProfile(profile, to: defaults)
        }
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)
        if let minutesOverride, minutesOverride > 0 {
            state.targetMinutes = min(120, max(5, minutesOverride))
        }
        let durationSec = TimeInterval(state.targetMinutes * 60)
        let cleanTask = state.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        state.phase = .focusing
        state.mood = "CURIOUS"
        state.modeTitle = cleanTask.isEmpty ? "StandBy 專注中" : cleanTask
        state.focusScore = 100
        state.angerLevel = 1
        state.pendingEndConfirmExpiresAt = nil
        state.yawDeg = 0
        state.pitchDeg = -4
        state.pokeDirection = 0
        state.focusStartDate = now
        state.focusEndDate = now.addingTimeInterval(durationSec)
        state.pausedRemainingSeconds = nil
        state.restEndDate = nil
        state.victoryBonusCount = 0
        state.focusCompletionRecorded = false
        state.source = "standby"
        state.launchNonce = generateLaunchNonce()
        state.speechBubble = "契約啟動！我會陪你專注 \(state.targetMinutes)m 👀"
        state.reactionExpiresAt = now.addingTimeInterval(3.2)
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func toggleTouchGuard(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)
        state.isTouchGuardLocked.toggle()
        state.pendingEndConfirmExpiresAt = nil
        state.interactionCount += 1
        state.speechBubble = state.isTouchGuardLocked
            ? "💧 防誤觸／防潮鎖已開啟 · 雙擊確認防誤觸"
            : "🛡️ 防誤觸鎖已解除 · 恢復直接互動"
        state.reactionExpiresAt = now.addingTimeInterval(3.0)
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func requestGuardedEndFocus(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)

        if state.phase == .focusing && state.isTouchGuardLocked {
            if let exp = state.pendingEndConfirmExpiresAt, now < exp {
                state.pendingEndConfirmExpiresAt = nil
                saveState(state, to: defaults)
                return endFocus(in: defaults, now: now)
            }
            state.pendingEndConfirmExpiresAt = now.addingTimeInterval(4.5)
            state.speechBubble = "防誤觸鎖定中 · 再按一次「確認結束」(4s)"
            state.reactionExpiresAt = now.addingTimeInterval(4.5)
            state.updatedAt = now
            saveState(state, to: defaults)
            return state
        }

        return endFocus(in: defaults, now: now)
    }

    @discardableResult
    static func toggleRest(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)

        if state.phase == .focusing && state.isTouchGuardLocked {
            state.speechBubble = "💧 防誤觸鎖定中 · 先點右上方解除守護鎖"
            state.reactionExpiresAt = now.addingTimeInterval(2.6)
            state.updatedAt = now
            saveState(state, to: defaults)
            return state
        }

        if state.phase == .focusing {
            let rem = state.focusEndDate.map { max(1, Int($0.timeIntervalSince(now).rounded())) } ?? (state.targetMinutes * 60)
            state.phase = .resting
            state.mood = "RESTING"
            state.modeTitle = "合眼護眼歇息"
            state.pausedRemainingSeconds = rem
            state.focusEndDate = nil
            state.restEndDate = now.addingTimeInterval(TimeInterval(AbyssRetentionPolicy.blinkBreakDurationSeconds))
            state.yawDeg = 0
            state.pitchDeg = 0
            state.reactionExpiresAt = nil
            state.speechBubble = "合眼歇息 60s · 保護雙眼"
        } else if state.phase == .resting {
            let rem = max(1, state.pausedRemainingSeconds ?? (state.targetMinutes * 60))
            let cleanTask = state.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            state.phase = .focusing
            state.mood = "IDLE"
            state.modeTitle = cleanTask.isEmpty ? "StandBy 專注中" : cleanTask
            state.focusStartDate = now
            state.focusEndDate = now.addingTimeInterval(TimeInterval(rem))
            state.pausedRemainingSeconds = nil
            state.restEndDate = nil
            state.yawDeg = 0
            state.pitchDeg = 0
            state.speechBubble = "歇息完畢，繼續守護契約！"
            state.reactionExpiresAt = now.addingTimeInterval(2.5)
        }
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func endFocus(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        var profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)

        if state.phase == .victory {
            profile = commitCompletedStandBySessionIfNeeded(state: &state, profile: profile, now: now)
            return claimVictoryAndReset(in: defaults, now: now)
        }

        state.phase = .idle
        state.mood = "IDLE"
        state.modeTitle = "待機陪伴"
        state.focusStartDate = nil
        state.focusEndDate = nil
        state.pausedRemainingSeconds = nil
        state.restEndDate = nil
        state.angerLevel = 1
        state.pendingEndConfirmExpiresAt = nil
        state.yawDeg = 0
        state.pitchDeg = 0
        state.pokeDirection = 0
        state.speechBubble = "已結束專注 · 輕觸眼靈互動"
        state.reactionExpiresAt = now.addingTimeInterval(3.0)
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func claimVictoryAndReset(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> AbyssStandByState {
        var profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)
        profile = commitCompletedStandBySessionIfNeeded(state: &state, profile: profile, now: now)

        state.phase = .idle
        state.mood = "IDLE"
        state.modeTitle = "待機陪伴"
        state.focusStartDate = nil
        state.focusEndDate = nil
        state.pausedRemainingSeconds = nil
        state.restEndDate = nil
        state.victoryBonusCount = 0
        state.focusCompletionRecorded = false
        state.pendingEndConfirmExpiresAt = nil
        state.streakDays = profile.streakDays
        state.bondLevel = profile.bondLevel
        state.yawDeg = 0
        state.pitchDeg = 0
        state.pokeDirection = 0
        state.speechBubble = "獎勵已入袋 · 連勝 \(profile.streakDays) 天 🔥"
        state.reactionExpiresAt = now.addingTimeInterval(3.5)
        state.updatedAt = now
        saveState(state, to: defaults)
        return state
    }

    @discardableResult
    static func commitCompletedStandBySessionIfNeeded(
        state: inout AbyssStandByState,
        profile: AbyssUserProfile,
        now: Date = Date()
    ) -> AbyssUserProfile {
        guard state.source == "standby", !state.focusCompletionRecorded else {
            return profile
        }
        let target = max(1, state.targetMinutes)
        let outcome = AbyssRetentionPolicy.applySessionOutcome(
            to: profile,
            taskTitle: state.taskTitle.isEmpty ? "StandBy 桌面專注" : state.taskTitle,
            modeRaw: "STANDBY_COMPANION",
            modeTitle: "StandBy 陪伴",
            targetMinutes: target,
            actualElapsedSeconds: target * 60,
            completed: true,
            averageFocusScore: Double(state.focusScore),
            distractionCount: 0,
            now: now
        )
        state.focusCompletionRecorded = true
        state.streakDays = outcome.profile.streakDays
        state.bondLevel = outcome.profile.bondLevel
        return outcome.profile
    }

    /// Reconciles any completed StandBy session or XP reward back into `AbyssUserProfile` when the host app opens.
    static func reconcileForAppForeground(
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) -> (profile: AbyssUserProfile, standByState: AbyssStandByState) {
        var profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        var state = normalizedState(loadState(from: defaults, now: now), profile: profile, at: now)
        if state.phase == .victory && state.source == "standby" && !state.focusCompletionRecorded {
            profile = commitCompletedStandBySessionIfNeeded(state: &state, profile: profile, now: now)
            AbyssGazeSharedState.saveProfile(profile, to: defaults)
            saveState(state, to: defaults)
        }
        return (profile, state)
    }

    static func syncFromMainApp(
        phase: AbyssStandByPhase,
        mood: String,
        modeTitle: String,
        focusScore: Int,
        speechBubble: String,
        yawDeg: Double = 0.0,
        pitchDeg: Double = 0.0,
        angerLevel: Int = 1,
        targetMinutes: Int,
        taskTitle: String,
        focusStartDate: Date? = nil,
        focusEndDate: Date? = nil,
        restEndDate: Date? = nil,
        isTouchGuardLocked: Bool? = nil,
        silentPeerCount: Int? = nil,
        profile: AbyssUserProfile,
        in defaults: UserDefaults = AbyssGazeSharedState.store,
        now: Date = Date()
    ) {
        var next = loadState(from: defaults, now: now)
        next.phase = phase
        next.mood = mood
        next.modeTitle = modeTitle
        next.focusScore = focusScore
        next.speechBubble = speechBubble
        next.yawDeg = yawDeg
        next.pitchDeg = pitchDeg
        next.pokeDirection = 0
        next.angerLevel = min(4, max(1, angerLevel))
        next.irisStyleId = profile.equippedIrisId
        next.personalityId = profile.personalityId
        next.targetMinutes = targetMinutes
        next.taskTitle = taskTitle
        next.streakDays = profile.streakDays
        next.bondLevel = profile.bondLevel
        next.focusStartDate = focusStartDate
        next.focusEndDate = focusEndDate
        next.restEndDate = restEndDate
        next.pausedRemainingSeconds = nil
        if let isTouchGuardLocked {
            next.isTouchGuardLocked = isTouchGuardLocked
        }
        if let silentPeerCount {
            next.silentPeerCount = max(0, silentPeerCount)
        }
        if phase == .idle || phase == .victory {
            next.pendingEndConfirmExpiresAt = nil
        }
        if phase != .victory && (mood == "JOYFUL" || mood == "PETTING" || mood == "CURIOUS" || mood == "READING") {
            next.reactionExpiresAt = now.addingTimeInterval(mood == "READING" ? 7.5 : 4.5)
        } else {
            next.reactionExpiresAt = nil
        }
        next.source = "app"
        next.soothedByStandByAt = nil
        if (next.launchNonce ?? "").count < 16 {
            next.launchNonce = generateLaunchNonce()
        }
        next.updatedAt = now
        saveState(next, to: defaults)
    }

    // MARK: - Personality-Tuned Interactive Micro-Copy

    private static func idleBaselineCopy(tone: AbyssPersonalityTone) -> String {
        switch tone {
        case .drillSergeant: return "待機警戒中 · 點擊或立即開工！"
        case .gentleMentor: return "在待機陪伴你喔 · 點我可以互動 💛"
        case .tsundereSupervisor: return "輕觸眼靈互動 · 隨時準備開跑"
        }
    }

    private static func focusingBaselineCopy(tone: AbyssPersonalityTone) -> String {
        switch tone {
        case .drillSergeant: return "全神貫注守備中 · 不准偷滑！"
        case .gentleMentor: return "穩穩陪著你專注中，辛苦了 💛"
        case .tsundereSupervisor: return "我有在盯著你專注喔，繼續！"
        }
    }

    private static func pettingReactionCopy(tone: AbyssPersonalityTone) -> String {
        switch tone {
        case .drillSergeant: return "士氣不錯！繼續保持專注火力 ⚡"
        case .gentleMentor: return "呼嚕…被溫柔摸摸頭好安心 💛"
        case .tsundereSupervisor: return "哼…只准摸這一下喔 💛"
        }
    }

    private static func pokeReactionCopy(tone: AbyssPersonalityTone) -> String {
        switch tone {
        case .drillSergeant: return "偷襲教官？給我專心看書 ❗"
        case .gentleMentor: return "哇！嚇我一跳…我還在陪你喔 ❗"
        case .tsundereSupervisor: return "哎唷！不要突然戳眼睛啦 ❗"
        }
    }

    private static func curiousCheckCopy(tone: AbyssPersonalityTone, isFocusing: Bool) -> String {
        switch tone {
        case .drillSergeant:
            return isFocusing ? "盯——節奏不錯，別鬆懈！👀" : "盯——目標定好就出發！👀"
        case .gentleMentor:
            return isFocusing ? "我有看到你在努力喔，加油 ✨" : "今天想一起完成什麼任務呢？👀"
        case .tsundereSupervisor:
            return isFocusing ? "盯——你有在認真沒偷懶吧？👀" : "發什麼呆，快點開始契約啦 👀"
        }
    }

    private static func readingReactionCopy(tone: AbyssPersonalityTone, isFocusing: Bool) -> String {
        switch tone {
        case .drillSergeant:
            return isFocusing ? "跟教官一起低頭啃書，不許分心 📖" : "我都在提前用功了，快跟上 📖"
        case .gentleMentor:
            return isFocusing ? "正在安靜翻書陪著你一起努力喔 📖" : "先陪你看書熱身，準備好就開始 📖"
        case .tsundereSupervisor:
            return isFocusing ? "我、我也在認真陪你翻書啦 📖" : "別吵…人家在看書呢，要開工了沒 📖"
        }
    }

    private static func squishCheerCopy(tone: AbyssPersonalityTone, isFocusing: Bool) -> String {
        switch tone {
        case .drillSergeant:
            return isFocusing ? "戰況穩定！繼續推進目標 ⚡" : "隨時都能按下開始衝刺！"
        case .gentleMentor:
            return isFocusing ? "元氣充電完成，陪你繼續加油 ✨" : "想專注時按下方開始就好喔 ✨"
        case .tsundereSupervisor:
            return isFocusing ? "看在你這麼努力份上幫你打氣 ✨" : "別只顧著戳我，點下方開跑啦 ✨"
        }
    }

    private static func drowsyWakeCopy(tone: AbyssPersonalityTone) -> String {
        switch tone {
        case .drillSergeant: return "失聯 3 天終於歸隊！快開工 ⚡"
        case .gentleMentor: return "歡迎回來…今天也慢慢找回節奏 💛"
        case .tsundereSupervisor: return "睡這麼久才出現…快跟我立契約！💛"
        }
    }

    private static func forgivenCopy(tone: AbyssPersonalityTone) -> String {
        switch tone {
        case .drillSergeant: return "算你誠意夠，立刻歸位繼續！"
        case .gentleMentor: return "已經不氣囉，我們繼續一起努力 💛"
        case .tsundereSupervisor: return "哼…才不是輕易原諒你呢，快專注！"
        }
    }
}
