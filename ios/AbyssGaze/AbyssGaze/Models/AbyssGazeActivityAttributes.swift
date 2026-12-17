import ActivityKit
import Foundation

struct AbyssGazeActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var mood: String          // "IDLE" | "CURIOUS" | "ANGRY" | "JOYFUL" | "RESTING" | "DROWSY"
        var focusScore: Int
        var speechBubble: String
        var isAngryAlert: Bool
        var bounceUp: Bool = false
        var yawDeg: Double = 0.0
        var pitchDeg: Double = 0.0
        var angerLevel: Int = 1
        var distractedSince: Date? = nil
        var irisStyleId: String = "classic_amber"
        var launchNonce: String? = nil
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

enum AbyssDialMath {
    static let minMinutes: Int = 5
    static let maxMinutes: Int = 120
    static let stepMinutes: Int = 5

    static func clockwiseDegrees(dx: Double, dy: Double) -> Double {
        var deg = atan2(dx, -dy) * 180.0 / .pi
        if deg < 0 { deg += 360.0 }
        return deg
    }

    static func angleDegrees(forMinutes minutes: Int) -> Double {
        let clamped = min(maxMinutes, max(minMinutes, minutes))
        return (Double(clamped) / Double(maxMinutes)) * 360.0
    }

    static func snappedMinutes(
        forClockwiseDegrees deg: Double,
        previousMinutes: Int,
        clampCrossingBoundary: Bool
    ) -> Int {
        var safeDeg = deg.truncatingRemainder(dividingBy: 360.0)
        if safeDeg < 0 { safeDeg += 360.0 }

        if clampCrossingBoundary {
            if previousMinutes >= 100 && safeDeg < 75.0 {
                return maxMinutes
            }
            if previousMinutes <= 20 && safeDeg > 285.0 {
                return minMinutes
            }
        }

        let raw = (safeDeg / 360.0) * Double(maxMinutes)
        if raw >= Double(maxMinutes) - 2.5 || safeDeg >= 352.5 {
            return maxMinutes
        }
        let stepped = Int((raw / Double(stepMinutes)).rounded()) * stepMinutes
        return min(maxMinutes, max(minMinutes, stepped))
    }

    static func formattedDurationTitle(_ minutes: Int) -> String {
        let clamped = min(maxMinutes, max(minMinutes, minutes))
        let hrs = clamped / 60
        let rem = clamped % 60
        if hrs == 0 {
            return "\(clamped) 分鐘"
        }
        if rem == 0 {
            return "\(hrs) 小時"
        }
        return "\(hrs) 小時 \(rem) 分"
    }
}

enum AbyssDistractionTrigger {
    case appSwitch
    case deskPickup
    case whitelistViolation
    case gazeAway
}

enum AbyssIrisSkin: String, Codable, CaseIterable, Identifiable {
    case classicAmber = "classic_amber"
    case cosmicNebula = "cosmic_nebula"
    case mechaGold = "mecha_gold"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classicAmber: return "經典琥珀"
        case .cosmicNebula: return "深海星雲"
        case .mechaGold: return "機械金瞳"
        }
    }

    var unlockRequirementText: String {
        switch self {
        case .classicAmber: return "初始契約贈禮"
        case .cosmicNebula: return "累積 60m 或連勝 3 天"
        case .mechaGold: return "累積 180m（零破戒通關）"
        }
    }

    var requiredMinutes: Int {
        switch self {
        case .classicAmber: return 0
        case .cosmicNebula: return 60
        case .mechaGold: return 180
        }
    }

    func unlockProgressRatio(totalFocusMinutes: Int, streakDays: Int) -> Double {
        switch self {
        case .classicAmber:
            return 1.0
        case .cosmicNebula:
            return min(1.0, max(Double(totalFocusMinutes) / 60.0, Double(streakDays) / 3.0))
        case .mechaGold:
            return min(1.0, Double(totalFocusMinutes) / 180.0)
        }
    }

    func unlockProgressLabel(totalFocusMinutes: Int, streakDays: Int) -> String {
        switch self {
        case .classicAmber:
            return "已解鎖"
        case .cosmicNebula:
            return "條件：\(min(totalFocusMinutes, 60))/60m（或連勝 \(min(streakDays, 3))/3 天）"
        case .mechaGold:
            return "條件：\(min(totalFocusMinutes, 180))/180m（或連勝 \(min(streakDays, 7))/7 天＋零破戒）"
        }
    }
}

enum AbyssPersonalityTone: String, Codable, CaseIterable, Identifiable {
    case drillSergeant = "drill_sergeant"
    case tsundereSupervisor = "tsundere_supervisor"
    case gentleMentor = "gentle_mentor"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .drillSergeant: return "毒舌教官"
        case .tsundereSupervisor: return "傲嬌監督"
        case .gentleMentor: return "溫柔伴讀"
        }
    }
}

enum AbyssDynamicCopy {
    static func speechBubble(
        trigger: AbyssDistractionTrigger,
        angerLevel: Int,
        distractionCount: Int,
        hourOfDay: Int,
        personality: AbyssPersonalityTone = .tsundereSupervisor,
        taskTitle: String? = nil
    ) -> String {
        let clampedAnger = min(4, max(1, angerLevel))
        let isLateNight = (hourOfDay >= 23 || hourOfDay < 5)
        let cleanTask = (taskTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if !cleanTask.isEmpty {
            switch personality {
            case .drillSergeant:
                if clampedAnger >= 4 { return "【\(cleanTask)】還沒過關！立刻撫摸歸位！" }
                if clampedAnger == 3 { return "丟下【\(cleanTask)】偷懶第 \(max(1, distractionCount)) 次？給我動手！" }
                if trigger == .deskPickup { return "不准碰手機！【\(cleanTask)】自己不會完成！" }
                return isLateNight
                    ? "別在深夜放著【\(cleanTask)】當逃兵！"
                    : "為了滑這秒手機，要放著【\(cleanTask)】不管嗎？"

            case .gentleMentor:
                if clampedAnger >= 4 { return "擔心你分神了，一起回來把【\(cleanTask)】顧好吧 💛" }
                if clampedAnger == 3 { return "先放下分心，輕輕安撫我後再繼續【\(cleanTask)】吧" }
                if trigger == .deskPickup { return "先將手機放回桌上，我們穩穩推進【\(cleanTask)】" }
                return isLateNight
                    ? "夜深了，早點把【\(cleanTask)】收尾去休息吧"
                    : "為了滑手機這一下，要放著【\(cleanTask)】不管嗎？"

            case .tsundereSupervisor:
                if clampedAnger >= 4 {
                    return isLateNight
                        ? "笨蛋都深夜了！摸完我趕緊顧完【\(cleanTask)】去睡"
                        : "氣到發抖了啦！【\(cleanTask)】都被你晾在一邊了！"
                }
                if clampedAnger == 3 {
                    return trigger == .deskPickup
                        ? "放桌上！【\(cleanTask)】沒寫完只摸我也不行！"
                        : "第 \(max(1, distractionCount)) 次放下【\(cleanTask)】！快親手安撫我"
                }
                switch trigger {
                case .deskPickup:
                    return "手滑拿手機的話，【\(cleanTask)】要哭給你看了喔！"
                case .whitelistViolation:
                    return "這軟體能幫你完成【\(cleanTask)】嗎？快回來！"
                case .appSwitch:
                    return isLateNight
                        ? "深夜丟下【\(cleanTask)】偷滑最傷神，快回來！"
                        : "為了滑這 10 秒手機，要放著【\(cleanTask)】不管嗎？"
                case .gazeAway:
                    return "眼神飄去哪了？快回來盯著【\(cleanTask)】！"
                }
            }
        }

        switch personality {
        case .drillSergeant:
            if clampedAnger >= 4 { return "全軍集合！給我滑動撫摸消氣！" }
            if clampedAnger == 3 { return "偷懶第 \(max(1, distractionCount)) 次！手給我動起來！" }
            if trigger == .deskPickup { return "誰準你拿手機的！立刻放回！" }
            return isLateNight ? "別在深夜當逃兵，快滾回來！" : "視線歸位！現在立刻回來！"

        case .gentleMentor:
            if clampedAnger >= 4 { return "我有點著急了，回來輕輕撫摸好嗎" }
            if clampedAnger == 3 { return "已經離開一下囉，滑動安撫我吧" }
            if trigger == .deskPickup { return "先把手機放回桌上深呼吸喔" }
            return isLateNight ? "夜深了，專心收尾早點休息吧" : "別分心太久，我們繼續一起努力"

        case .tsundereSupervisor:
            if clampedAnger >= 4 {
                if isLateNight { return "笨蛋都深夜了！快摸我結束去睡" }
                return distractionCount >= 3 ? "別再滑了！快來摸我消氣" : "氣到發抖了啦！快來撫摸消氣"
            }
            if clampedAnger == 3 {
                if trigger == .deskPickup { return "手滑什麼！放桌上再摸我消氣" }
                if distractionCount >= 2 { return "第 \(distractionCount) 次抓包！必須親手安撫" }
                return "光是緊盯才不夠，快來回撫摸啦"
            }
            switch trigger {
            case .deskPickup:
                if clampedAnger == 2 { return "哼，誰准你偷拿手機的！" }
                return distractionCount >= 2 ? "手又癢囉？快點放回桌上" : "抓包！明明說好不拿手機的"
            case .whitelistViolation:
                return clampedAnger >= 2 ? "這可不在閱讀白名單內喔！" : "偷開分心軟體被我看見了"
            case .appSwitch:
                if isLateNight && clampedAnger == 1 { return "深夜偷滑最傷神，快回來啦" }
                if clampedAnger == 2 { return "超過 5.8 秒囉，再不切回就加罰！" }
                return distractionCount >= 2 ? "又偷切出去！第 \(distractionCount) 次抓包" : "哼，敢偷看就給我快回來專注！"
            case .gazeAway:
                if isLateNight { return "累了就合眼歇息，不准發呆！" }
                return clampedAnger >= 2 ? "眼神跑太遠囉，專心看著這裡" : "眼神飄走囉，回來盯著書本"
            }
        }
    }

    static func goalReflectionReason(baseReason: String, taskTitle: String) -> String {
        let cleanTask = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTask.isEmpty else { return baseReason }
        return "要為了分心這一刻，放著【\(cleanTask)】不管嗎？ · \(baseReason)"
    }

    static func selfRestraintPraise(personality: AbyssPersonalityTone) -> String {
        switch personality {
        case .drillSergeant:
            return "即時剎車算你反應快！繼續保持 👀"
        case .gentleMentor:
            return "差點拿起又主動放回桌面呢，做得很好 👀💛"
        case .tsundereSupervisor:
            return "算你克制住了，繼續加油 👀"
        }
    }

    static func noteResonanceWhisper(personality: AbyssPersonalityTone) -> String {
        switch personality {
        case .drillSergeant:
            return "偵測到你在翻頁抄寫筆記，戰況節奏不錯！👀"
        case .gentleMentor:
            return "我有看到你認真翻書寫筆記喔，我也陪著點點頭 💛✨"
        case .tsundereSupervisor:
            return "哼，看你這麼認真翻書記筆記，勉為其難點頭認同你 👀✨"
        }
    }

    static func reflectiveMemoryBanner(
        profile: AbyssUserProfile,
        latestRecord: FocusSessionRecord? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let tone = profile.personalityTone
        let hour = calendar.component(.hour, from: now)
        let isLateNightNow = hour >= 23 || hour < 5

        // Compute distinct late-night sessions (23:00-04:59) across stored sessionHistory + optional latest record
        var records = profile.sessionHistory
        if let latest = latestRecord, !records.contains(where: { $0.id == latest.id }) {
            records.insert(latest, at: 0)
        }
        let lateNightNights = Set(
            records.compactMap { rec -> String? in
                let h = calendar.component(.hour, from: rec.createdAt)
                guard h >= 23 || h < 5 else { return nil }
                // Group 00:00..04:59 under that night's logical date by shifting -5h
                let nightAnchor = calendar.date(byAdding: .hour, value: -5, to: rec.createdAt) ?? rec.createdAt
                return AbyssRetentionPolicy.dayKey(for: nightAnchor, calendar: calendar)
            }
        )

        if isLateNightNow && lateNightNights.count >= 2 {
            let n = lateNightNights.count
            switch tone {
            case .drillSergeant:
                return "夜間特訓第 \(n) 晚達成！戰果先收下，現在立刻關燈休戰！"
            case .gentleMentor:
                return "已經連續 \(n) 個晚上在深夜陪你搶進度了，收尾後記得快去休息 🌙"
            case .tsundereSupervisor:
                return "已經連續 \(n) 個晚上跟你在深夜搶進度了，別逞強快去休息！"
            }
        }

        if let rec = latestRecord {
            let repeatedTaskCount = records.filter {
                $0.taskTitle == rec.taskTitle && !$0.taskTitle.isEmpty && $0.taskTitle != "深淵專注契約"
            }.count
            if repeatedTaskCount >= 2 {
                switch tone {
                case .drillSergeant:
                    return "你已經第 \(repeatedTaskCount) 次推進【\(rec.taskTitle)】，離拿下這關不遠了！"
                case .gentleMentor:
                    return "這已經是第 \(repeatedTaskCount) 次一起守著【\(rec.taskTitle)】了，累積的力量很驚人 ✨"
                case .tsundereSupervisor:
                    return "為了【\(rec.taskTitle)】已經並肩第 \(repeatedTaskCount) 次囉… 算你有毅力！"
                }
            }
            if rec.distractionCount == 0 {
                switch tone {
                case .drillSergeant:
                    return "零分心完賽！這個定力可以列入戰史紀錄 ⚡"
                case .gentleMentor:
                    return "全程零分心圓滿結束呢，你今天跟自己的約定守得真穩 💛"
                case .tsundereSupervisor:
                    return "竟然一次都沒被我抓包… 這次就勉為其難誇你表現超群吧！"
                }
            }
        }

        if AbyssRetentionPolicy.isDrowsyRecall(profile, now: now) {
            switch tone {
            case .drillSergeant:
                return "失聯超過 3 天！轉動時間軸喚醒警覺神經！"
            case .gentleMentor:
                return "已經 3 天沒見了… 今天也從一小段專注慢慢找回節奏吧 💤"
            case .tsundereSupervisor:
                return "睡了快 3 天你才肯出現啊… 別再偷懶，快跟我立下新契約！"
            }
        }

        let morningCount = records.filter {
            let h = calendar.component(.hour, from: $0.createdAt)
            return h >= 5 && h < 9
        }.count
        if (hour >= 5 && hour < 9) && morningCount >= 2 {
            switch tone {
            case .drillSergeant:
                return "清晨第 \(morningCount) 次早起作戰報導！清晨效率最高，開始吧！"
            case .gentleMentor:
                return "這已經是你第 \(morningCount) 次在早晨喚醒我一起晨讀了 ☀️"
            case .tsundereSupervisor:
                return "清早第 \(morningCount) 次準時開工… 早起比我還勤快一點都不誇張！"
            }
        }

        if profile.streakDays >= 2 {
            switch tone {
            case .drillSergeant:
                return "連續作戰第 \(profile.streakDays) 天！紀律正在固化成你的戰力！"
            case .gentleMentor:
                return "已經連續專注 \(profile.streakDays) 天囉，累積 \(profile.totalFocusMinutes) 分鐘都很值得驕傲 💛"
            case .tsundereSupervisor:
                return "連勝推進到第 \(profile.streakDays) 天了嘛… 可別在今天就功虧一簣喔！"
            }
        }

        return profile.sessionHistory.isEmpty
            ? "寫下你想守護的目標名稱，一旦想偷看手機，我會用這份目標提醒你。"
            : "已累積 \(profile.totalFocusMinutes) 分鐘專注足跡 · \(tone.title)持續記著你的作息。"
    }
}

struct FocusSessionRecord: Codable, Identifiable, Equatable {
    let id: String
    let taskTitle: String
    let modeRaw: String
    let modeTitle: String
    let targetMinutes: Int
    let actualMinutes: Int
    let completionStatus: String // "COMPLETED" | "ABORTED"
    let averageFocusScore: Double
    let distractionCount: Int
    let xpEarned: Int
    let createdAt: Date
}

enum AbyssDeskArtifactKind: String, Codable, CaseIterable, Identifiable {
    case amberLamp = "amber_lamp"
    case openFolio = "open_folio"
    case matchaCup = "matcha_cup"
    case brassCompass = "brass_compass"
    case miniAstrolabe = "mini_astrolabe"
    case chronicleKeystone = "chronicle_keystone"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .amberLamp: return "琥珀夜燈"
        case .openFolio: return "精裝札記"
        case .matchaCup: return "焙茶陶杯"
        case .brassCompass: return "黃銅星盤"
        case .miniAstrolabe: return "微光天體儀"
        case .chronicleKeystone: return "時光印記盒"
        }
    }

    var shortLabel: String {
        switch self {
        case .amberLamp: return "夜燈"
        case .openFolio: return "札記"
        case .matchaCup: return "陶杯"
        case .brassCompass: return "星盤"
        case .miniAstrolabe: return "天體儀"
        case .chronicleKeystone: return "印記盒"
        }
    }

    var systemSymbol: String {
        switch self {
        case .amberLamp: return "lamp.desk.fill"
        case .openFolio: return "book.pages.fill"
        case .matchaCup: return "cup.and.saucer.fill"
        case .brassCompass: return "safari.fill"
        case .miniAstrolabe: return "sparkles"
        case .chronicleKeystone: return "archivebox.fill"
        }
    }

    var unlockClue: String {
        switch self {
        case .amberLamp: return "初見契約 · 點亮書桌微光"
        case .openFolio: return "完成首場專注（或閱讀／筆記契約）解鎖"
        case .matchaCup: return "累計 60 分鐘或 3 場專注（或創作／品茶任務）解鎖"
        case .brassCompass: return "累計 120 分鐘或數學／程式／論文類任務解鎖"
        case .miniAstrolabe: return "累計 240 分鐘或連續守護 7 天解鎖"
        case .chronicleKeystone: return "累計 600 分鐘或寫下人生紀元長程任務解鎖"
        }
    }

    var mysteryTeaser: String {
        switch self {
        case .amberLamp: return "書桌微光"
        case .openFolio: return "第一頁書卷？"
        case .matchaCup: return "溫熱茶香？"
        case .brassCompass: return "理性羅盤？"
        case .miniAstrolabe: return "星辰軌跡？"
        case .chronicleKeystone: return "十年印記？"
        }
    }

    var requiredMinutes: Int {
        switch self {
        case .amberLamp: return 0
        case .openFolio: return 15
        case .matchaCup: return 60
        case .brassCompass: return 120
        case .miniAstrolabe: return 240
        case .chronicleKeystone: return 600
        }
    }

    func progressBadgeText(totalFocusMinutes: Int) -> String {
        guard requiredMinutes > 0 else { return "已解鎖" }
        return "\(min(totalFocusMinutes, requiredMinutes))/\(requiredMinutes)m"
    }

    func memoryLine(unlockedBy task: String, era: String, tone: AbyssPersonalityTone) -> String {
        let taskLabel = task.isEmpty ? "最初的安靜夜晚" : "「\(task)」"
        switch tone {
        case .drillSergeant:
            return "這枚\(title)是在【\(era)】攻克\(taskLabel)時拿下的戰利品！"
        case .gentleMentor:
            return "看著桌上的\(title)，就想起【\(era)】陪你一起走過的\(taskLabel)。"
        case .tsundereSupervisor:
            return "哼，\(title)我一直幫你擦得很亮好嗎——那是你為了\(taskLabel)努力的證明。"
        }
    }
}

struct AbyssUnlockedArtifact: Codable, Equatable, Identifiable {
    var id: String
    var unlockedAt: Date
    var unlockedByTaskTitle: String
    var lifeEraAtUnlock: String

    var kind: AbyssDeskArtifactKind? {
        AbyssDeskArtifactKind(rawValue: id)
    }

    static func starterAmberLamp(now: Date = Date(), era: String = "初啟章 · 求學探索期") -> AbyssUnlockedArtifact {
        AbyssUnlockedArtifact(
            id: AbyssDeskArtifactKind.amberLamp.rawValue,
            unlockedAt: now,
            unlockedByTaskTitle: "初見契約 · 點亮書桌",
            lifeEraAtUnlock: era
        )
    }
}

struct AbyssMemoryCapsuleExport: Codable, Equatable {
    static let currentSchemaVersion = "abyssgaze.capsule.v1"

    let schemaVersion: String
    let exportedAt: Date
    let companionSinceDate: Date
    let lifeEraTitle: String
    let totalFocusMinutes: Int
    let streakDays: Int
    let bondXp: Int
    let bondLevel: Int
    let equippedIrisId: String
    let personalityId: String
    let unlockedArtifacts: [AbyssUnlockedArtifact]
    let sessionHistory: [FocusSessionRecord]

    static func encodeJSON(from profile: AbyssUserProfile, now: Date = Date()) -> Data? {
        let capsule = AbyssMemoryCapsuleExport(
            schemaVersion: currentSchemaVersion,
            exportedAt: now,
            companionSinceDate: profile.companionSinceDate,
            lifeEraTitle: profile.lifeEraTitle,
            totalFocusMinutes: profile.totalFocusMinutes,
            streakDays: profile.streakDays,
            bondXp: profile.bondXp,
            bondLevel: profile.bondLevel,
            equippedIrisId: profile.equippedIrisId,
            personalityId: profile.personalityId,
            unlockedArtifacts: profile.unlockedArtifacts,
            sessionHistory: profile.sessionHistory
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(capsule)
    }
}

struct AbyssUserProfile: Codable, Equatable {
    var streakDays: Int = 0
    var lastCompletedDayKey: String? = nil
    var totalFocusMinutes: Int = 0
    var bondXp: Int = 0
    var weeklyForgivenessPasses: Int = 2
    var forgivenessWeekKey: String? = nil
    var equippedIrisId: String = AbyssIrisSkin.classicAmber.rawValue
    var unlockedIrisIds: [String] = [AbyssIrisSkin.classicAmber.rawValue]
    var personalityId: String = AbyssPersonalityTone.tsundereSupervisor.rawValue
    var lastActiveSessionAt: Date? = nil
    var sessionHistory: [FocusSessionRecord] = []
    var lifeEraTitle: String = "初啟章 · 求學探索期"
    var companionSinceDate: Date = Date()
    var unlockedArtifacts: [AbyssUnlockedArtifact] = [AbyssUnlockedArtifact.starterAmberLamp()]
    var equippedDeskArtifactIds: [String] = [AbyssDeskArtifactKind.amberLamp.rawValue]

    enum CodingKeys: String, CodingKey {
        case streakDays
        case lastCompletedDayKey
        case totalFocusMinutes
        case bondXp
        case weeklyForgivenessPasses
        case forgivenessWeekKey
        case equippedIrisId
        case unlockedIrisIds
        case personalityId
        case lastActiveSessionAt
        case sessionHistory
        case lifeEraTitle
        case companionSinceDate
        case unlockedArtifacts
        case equippedDeskArtifactIds
    }

    init(
        streakDays: Int = 0,
        lastCompletedDayKey: String? = nil,
        totalFocusMinutes: Int = 0,
        bondXp: Int = 0,
        weeklyForgivenessPasses: Int = 2,
        forgivenessWeekKey: String? = nil,
        equippedIrisId: String = AbyssIrisSkin.classicAmber.rawValue,
        unlockedIrisIds: [String] = [AbyssIrisSkin.classicAmber.rawValue],
        personalityId: String = AbyssPersonalityTone.tsundereSupervisor.rawValue,
        lastActiveSessionAt: Date? = nil,
        sessionHistory: [FocusSessionRecord] = [],
        lifeEraTitle: String = "初啟章 · 求學探索期",
        companionSinceDate: Date = Date(),
        unlockedArtifacts: [AbyssUnlockedArtifact] = [AbyssUnlockedArtifact.starterAmberLamp()],
        equippedDeskArtifactIds: [String] = [AbyssDeskArtifactKind.amberLamp.rawValue]
    ) {
        self.streakDays = streakDays
        self.lastCompletedDayKey = lastCompletedDayKey
        self.totalFocusMinutes = totalFocusMinutes
        self.bondXp = bondXp
        self.weeklyForgivenessPasses = weeklyForgivenessPasses
        self.forgivenessWeekKey = forgivenessWeekKey
        self.equippedIrisId = equippedIrisId
        self.unlockedIrisIds = unlockedIrisIds
        self.personalityId = personalityId
        self.lastActiveSessionAt = lastActiveSessionAt
        self.sessionHistory = sessionHistory
        self.lifeEraTitle = lifeEraTitle
        self.companionSinceDate = companionSinceDate
        self.unlockedArtifacts = unlockedArtifacts
        self.equippedDeskArtifactIds = equippedDeskArtifactIds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        streakDays = try c.decodeIfPresent(Int.self, forKey: .streakDays) ?? 0
        lastCompletedDayKey = try c.decodeIfPresent(String.self, forKey: .lastCompletedDayKey)
        totalFocusMinutes = try c.decodeIfPresent(Int.self, forKey: .totalFocusMinutes) ?? 0
        bondXp = try c.decodeIfPresent(Int.self, forKey: .bondXp) ?? 0
        weeklyForgivenessPasses = try c.decodeIfPresent(Int.self, forKey: .weeklyForgivenessPasses) ?? 2
        forgivenessWeekKey = try c.decodeIfPresent(String.self, forKey: .forgivenessWeekKey)
        equippedIrisId = try c.decodeIfPresent(String.self, forKey: .equippedIrisId) ?? AbyssIrisSkin.classicAmber.rawValue
        unlockedIrisIds = try c.decodeIfPresent([String].self, forKey: .unlockedIrisIds) ?? [AbyssIrisSkin.classicAmber.rawValue]
        personalityId = try c.decodeIfPresent(String.self, forKey: .personalityId) ?? AbyssPersonalityTone.tsundereSupervisor.rawValue
        lastActiveSessionAt = try c.decodeIfPresent(Date.self, forKey: .lastActiveSessionAt)
        sessionHistory = try c.decodeIfPresent([FocusSessionRecord].self, forKey: .sessionHistory) ?? []
        lifeEraTitle = try c.decodeIfPresent(String.self, forKey: .lifeEraTitle) ?? "初啟章 · 求學探索期"
        companionSinceDate = try c.decodeIfPresent(Date.self, forKey: .companionSinceDate) ?? (lastActiveSessionAt ?? Date())
        let decodedArtifacts = try c.decodeIfPresent([AbyssUnlockedArtifact].self, forKey: .unlockedArtifacts)
        unlockedArtifacts = (decodedArtifacts?.isEmpty == false)
            ? decodedArtifacts!
            : [AbyssUnlockedArtifact.starterAmberLamp(now: companionSinceDate, era: lifeEraTitle)]
        let decodedEquipped = try c.decodeIfPresent([String].self, forKey: .equippedDeskArtifactIds)
        equippedDeskArtifactIds = decodedEquipped ?? [AbyssDeskArtifactKind.amberLamp.rawValue]
    }

    var bondLevel: Int {
        max(1, 1 + (bondXp / 150))
    }

    var xpProgressInLevel: Int {
        max(0, bondXp % 150)
    }

    var xpLevelFraction: Double {
        Double(xpProgressInLevel) / 150.0
    }

    var equippedIris: AbyssIrisSkin {
        AbyssIrisSkin(rawValue: equippedIrisId) ?? .classicAmber
    }

    var personalityTone: AbyssPersonalityTone {
        AbyssPersonalityTone(rawValue: personalityId) ?? .tsundereSupervisor
    }

    var equippedDeskArtifacts: [AbyssUnlockedArtifact] {
        equippedDeskArtifactIds.compactMap { id in
            unlockedArtifacts.first(where: { $0.id == id })
        }
    }

    func companionTenureLabel(now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = max(1, (calendar.dateComponents([.day], from: companionSinceDate, to: now).day ?? 0) + 1)
        if days >= 365 {
            let years = days / 365
            return "相伴第 \(years) 年"
        }
        return "相伴第 \(days) 天"
    }
}

enum AbyssRetentionPolicy {
    static let maxWeeklyForgivenessPasses = 2
    static let blinkBreakDurationSeconds = 60
    static let forgivenessWindowSeconds = 90
    static let presetDurationsMinutes: [Int] = [15, 25, 45, 90]
    static let drowsyAbsenceThresholdSec: TimeInterval = 3 * 24 * 3600

    static func isDrowsyRecall(_ profile: AbyssUserProfile, now: Date = Date()) -> Bool {
        guard let last = profile.lastActiveSessionAt else { return false }
        return now.timeIntervalSince(last) >= drowsyAbsenceThresholdSec
    }

    static func refreshUnlockedIrises(_ profile: AbyssUserProfile) -> AbyssUserProfile {
        var next = profile
        var unlocked = Set(next.unlockedIrisIds)
        unlocked.insert(AbyssIrisSkin.classicAmber.rawValue)
        if next.totalFocusMinutes >= 60 || next.streakDays >= 3 {
            unlocked.insert(AbyssIrisSkin.cosmicNebula.rawValue)
        }
        let hasCleanWin = next.sessionHistory.contains { $0.completionStatus == "COMPLETED" && $0.distractionCount == 0 }
        if next.totalFocusMinutes >= 180 || (next.streakDays >= 7 && hasCleanWin) {
            unlocked.insert(AbyssIrisSkin.mechaGold.rawValue)
        }
        next.unlockedIrisIds = AbyssIrisSkin.allCases.map(\.rawValue).filter { unlocked.contains($0) }
        return next
    }

    static func refreshUnlockedArtifacts(
        _ profile: AbyssUserProfile,
        latestCompletedTaskTitle: String? = nil,
        now: Date = Date()
    ) -> (profile: AbyssUserProfile, newlyUnlocked: [AbyssDeskArtifactKind]) {
        var next = profile
        let completedRecords = next.sessionHistory.filter { $0.completionStatus == "COMPLETED" }
        let completedCount = completedRecords.count
        let loweredLatest = (latestCompletedTaskTitle ?? "").lowercased()
        let completedTitles = completedRecords.map { $0.taskTitle.lowercased() }

        func matchedTaskTitle(for keywords: [String]) -> String? {
            if !loweredLatest.isEmpty, keywords.contains(where: { loweredLatest.contains($0) }) {
                return latestCompletedTaskTitle
            }
            return completedRecords.first { rec in
                let lower = rec.taskTitle.lowercased()
                return keywords.contains(where: { lower.contains($0) })
            }?.taskTitle
        }

        let unlockDate = latestCompletedTaskTitle != nil ? now : (next.lastActiveSessionAt ?? next.companionSinceDate)
        var existingById = Dictionary(uniqueKeysWithValues: next.unlockedArtifacts.map { ($0.id, $0) })
        var newlyUnlocked: [AbyssDeskArtifactKind] = []

        func ensureUnlocked(_ kind: AbyssDeskArtifactKind, condition: Bool, contextTask: String) {
            guard condition else { return }
            if existingById[kind.rawValue] == nil {
                let artifact = AbyssUnlockedArtifact(
                    id: kind.rawValue,
                    unlockedAt: unlockDate,
                    unlockedByTaskTitle: contextTask.isEmpty ? "深淵專注契約" : contextTask,
                    lifeEraAtUnlock: next.lifeEraTitle
                )
                existingById[kind.rawValue] = artifact
                newlyUnlocked.append(kind)
            }
        }

        ensureUnlocked(.amberLamp, condition: true, contextTask: "初見契約 · 點亮書桌")

        let folioMatch = matchedTaskTitle(for: ["讀", "書", "筆記", "札記", "論文", "章", "read", "book", "paper"])
        ensureUnlocked(
            .openFolio,
            condition: completedCount >= 1 || next.totalFocusMinutes >= 15 || folioMatch != nil,
            contextTask: folioMatch ?? latestCompletedTaskTitle ?? completedRecords.first?.taskTitle ?? "首場專注紀念"
        )

        let teaMatch = matchedTaskTitle(for: ["茶", "寫", "畫", "設計", "音樂", "靜", "coffee"])
        ensureUnlocked(
            .matchaCup,
            condition: next.totalFocusMinutes >= 60 || completedCount >= 3 || teaMatch != nil,
            contextTask: teaMatch ?? latestCompletedTaskTitle ?? "累計專注 60 分鐘"
        )

        let compassMatch = matchedTaskTitle(for: ["微積分", "高微", "數學", "程式", "演算法", "算", "論文", "研究", "math", "code"])
        ensureUnlocked(
            .brassCompass,
            condition: next.totalFocusMinutes >= 120 || next.streakDays >= 3 || compassMatch != nil,
            contextTask: compassMatch ?? latestCompletedTaskTitle ?? "邏輯與連續守護里程碑"
        )

        let astrolabeMatch = matchedTaskTitle(for: ["星", "宇宙", "語言", "英文", "複習", "天體"])
        ensureUnlocked(
            .miniAstrolabe,
            condition: next.totalFocusMinutes >= 240 || next.streakDays >= 7 || astrolabeMatch != nil,
            contextTask: astrolabeMatch ?? latestCompletedTaskTitle ?? "累計專注 240 分鐘"
        )

        let chronicleMatch = matchedTaskTitle(for: ["人生", "年", "回憶", "生涯", "家族", "膠囊"])
        ensureUnlocked(
            .chronicleKeystone,
            condition: next.totalFocusMinutes >= 600 || next.streakDays >= 14 || chronicleMatch != nil,
            contextTask: chronicleMatch ?? latestCompletedTaskTitle ?? "深時守護印記"
        )

        _ = completedTitles
        next.unlockedArtifacts = AbyssDeskArtifactKind.allCases.compactMap { existingById[$0.rawValue] }

        // Keep equipped slots valid and auto-place newly earned items while desk slots (< 2) have room
        var validEquipped = next.equippedDeskArtifactIds.filter { existingById[$0] != nil }
        for kind in newlyUnlocked.reversed() where validEquipped.count < 2 && !validEquipped.contains(kind.rawValue) {
            validEquipped.append(kind.rawValue)
        }
        if validEquipped.isEmpty, let first = next.unlockedArtifacts.first {
            validEquipped.append(first.id)
        }
        next.equippedDeskArtifactIds = Array(validEquipped.prefix(2))
        return (next, newlyUnlocked)
    }

    static func toggleDeskArtifactEquipment(_ kind: AbyssDeskArtifactKind, in profile: AbyssUserProfile) -> AbyssUserProfile {
        var next = profile
        guard next.unlockedArtifacts.contains(where: { $0.id == kind.rawValue }) else {
            return next
        }
        if let idx = next.equippedDeskArtifactIds.firstIndex(of: kind.rawValue) {
            next.equippedDeskArtifactIds.remove(at: idx)
        } else {
            if next.equippedDeskArtifactIds.count >= 2 {
                next.equippedDeskArtifactIds.removeFirst()
            }
            next.equippedDeskArtifactIds.append(kind.rawValue)
        }
        return next
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    static func weekKey(for date: Date, calendar: Calendar = .current) -> String {
        let iso = Calendar(identifier: .iso8601)
        let yr = iso.component(.yearForWeekOfYear, from: date)
        let wk = iso.component(.weekOfYear, from: date)
        return String(format: "%04d-W%02d", yr, wk)
    }

    static func replenishedProfile(_ profile: AbyssUserProfile, now: Date = Date()) -> AbyssUserProfile {
        var copy = profile
        let curWeek = weekKey(for: now)
        if copy.forgivenessWeekKey != curWeek {
            copy.forgivenessWeekKey = curWeek
            copy.weeklyForgivenessPasses = maxWeeklyForgivenessPasses
        }
        copy = refreshUnlockedArtifacts(copy, latestCompletedTaskTitle: nil, now: now).profile
        return copy
    }

    static func calculateCompletionXp(
        targetMinutes: Int,
        distractionCount: Int,
        averageFocusScore: Double
    ) -> Int {
        let base = max(15, targetMinutes * 2)
        let cleanBonus = distractionCount == 0 ? 30 : 0
        let scoreBonus = averageFocusScore >= 90.0 ? 20 : (averageFocusScore >= 75.0 ? 10 : 0)
        return base + cleanBonus + scoreBonus
    }

    static func applySessionOutcome(
        to profile: AbyssUserProfile,
        taskTitle: String,
        modeRaw: String,
        modeTitle: String,
        targetMinutes: Int,
        actualElapsedSeconds: Int,
        completed: Bool,
        averageFocusScore: Double,
        distractionCount: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (profile: AbyssUserProfile, record: FocusSessionRecord) {
        var next = replenishedProfile(profile, now: now)
        let actualMinutes = max(completed ? targetMinutes : 0, actualElapsedSeconds / 60)
        let cleanTask = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = cleanTask.isEmpty ? "深淵專注契約" : cleanTask

        var earnedXp = 0
        if completed {
            earnedXp = calculateCompletionXp(
                targetMinutes: targetMinutes,
                distractionCount: distractionCount,
                averageFocusScore: averageFocusScore
            )
            next.bondXp += earnedXp
            next.totalFocusMinutes += max(1, targetMinutes)

            let today = dayKey(for: now, calendar: calendar)
            if next.lastCompletedDayKey == today {
                next.streakDays = max(1, next.streakDays)
            } else if let prevDay = next.lastCompletedDayKey,
                      let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: now),
                      prevDay == dayKey(for: yesterdayDate, calendar: calendar) {
                next.streakDays = max(1, next.streakDays + 1)
            } else {
                next.streakDays = 1
            }
            next.lastCompletedDayKey = today
        }

        let rec = FocusSessionRecord(
            id: UUID().uuidString,
            taskTitle: resolvedTitle,
            modeRaw: modeRaw,
            modeTitle: modeTitle,
            targetMinutes: targetMinutes,
            actualMinutes: actualMinutes,
            completionStatus: completed ? "COMPLETED" : "ABORTED",
            averageFocusScore: (averageFocusScore * 10).rounded() / 10,
            distractionCount: distractionCount,
            xpEarned: earnedXp,
            createdAt: now
        )
        next.lastActiveSessionAt = now
        next.sessionHistory.insert(rec, at: 0)
        if next.sessionHistory.count > 30 {
            next.sessionHistory.removeLast(next.sessionHistory.count - 30)
        }
        next = refreshUnlockedIrises(next)
        if completed {
            next = refreshUnlockedArtifacts(next, latestCompletedTaskTitle: resolvedTitle, now: now).profile
        } else {
            next = refreshUnlockedArtifacts(next, latestCompletedTaskTitle: nil, now: now).profile
        }
        return (next, rec)
    }

    static func applyVictoryRewardStroke(to profile: AbyssUserProfile, currentBonusCount: Int, now: Date = Date()) -> (profile: AbyssUserProfile, xpAdded: Int) {
        guard currentBonusCount < 5 else {
            return (profile, 0)
        }
        var next = replenishedProfile(profile, now: now)
        next.bondXp += 5
        return (next, 5)
    }

    static func consumeForgivenessPass(from profile: AbyssUserProfile, now: Date = Date()) -> (profile: AbyssUserProfile, granted: Bool) {
        var next = replenishedProfile(profile, now: now)
        guard next.weeklyForgivenessPasses > 0 else {
            return (next, false)
        }
        next.weeklyForgivenessPasses -= 1
        return (next, true)
    }
}

enum AbyssGazeSharedState {
    // Fallback to standard defaults when App Group entitlement is not configured on free/simulator builds.
    static let suiteName = "group.com.abyssgaze.shared"
    private static let profileKey = "abyss_user_profile_v1"

    static var store: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static func loadProfile(from defaults: UserDefaults = AbyssGazeSharedState.store, now: Date = Date()) -> AbyssUserProfile {
        let base: AbyssUserProfile
        if let data = defaults.data(forKey: profileKey),
           let decoded = try? JSONDecoder().decode(AbyssUserProfile.self, from: data) {
            base = decoded
        } else {
            base = AbyssUserProfile()
        }
        let refreshed = AbyssRetentionPolicy.replenishedProfile(base, now: now)
        if refreshed != base {
            saveProfile(refreshed, to: defaults)
        }
        return refreshed
    }

    static func saveProfile(_ profile: AbyssUserProfile, to defaults: UserDefaults = AbyssGazeSharedState.store) {
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: profileKey)
        }
    }

    static func clearProfile(in defaults: UserDefaults = AbyssGazeSharedState.store) {
        defaults.removeObject(forKey: profileKey)
    }

    static func saveSnapshot(
        mood: String,
        modeTitle: String,
        focusScore: Int,
        statusText: String,
        yawDeg: Double = 0.0,
        pitchDeg: Double = 0.0,
        angerLevel: Int = 1,
        irisStyleId: String? = nil,
        to defaults: UserDefaults = AbyssGazeSharedState.store
    ) {
        defaults.set(mood, forKey: "abyss_mood")
        defaults.set(modeTitle, forKey: "abyss_mode")
        defaults.set(focusScore, forKey: "abyss_score")
        defaults.set(statusText, forKey: "abyss_status")
        defaults.set(yawDeg, forKey: "abyss_yaw")
        defaults.set(pitchDeg, forKey: "abyss_pitch")
        defaults.set(angerLevel, forKey: "abyss_anger_level")
        if let irisStyleId {
            defaults.set(irisStyleId, forKey: "abyss_iris_style")
        }
    }

    static func loadSnapshot(from defaults: UserDefaults = AbyssGazeSharedState.store) -> (mood: String, modeTitle: String, focusScore: Int, statusText: String, yawDeg: Double, pitchDeg: Double, angerLevel: Int, irisStyleId: String) {
        let mood = defaults.string(forKey: "abyss_mood") ?? "IDLE"
        let mode = defaults.string(forKey: "abyss_mode") ?? "待機陪伴"
        let score = defaults.object(forKey: "abyss_score") as? Int ?? 100
        let status = defaults.string(forKey: "abyss_status") ?? "正在凝視守護你的專注"
        let yawDeg = defaults.double(forKey: "abyss_yaw")
        let pitchDeg = defaults.double(forKey: "abyss_pitch")
        let angerLevel = max(1, defaults.integer(forKey: "abyss_anger_level"))
        let irisStyleId = defaults.string(forKey: "abyss_iris_style") ?? AbyssIrisSkin.classicAmber.rawValue
        return (mood, mode, score, status, yawDeg, pitchDeg, angerLevel, irisStyleId)
    }
}
