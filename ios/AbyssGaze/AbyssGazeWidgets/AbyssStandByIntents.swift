import AppIntents
import Foundation
import WidgetKit

@available(iOS 17.0, *)
enum StandByDisplayStyleAppEnum: String, AppEnum {
    case companion
    case readingBuddy
    case minimalClock

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "StandBy 顯示風格"
    }

    static var caseDisplayRepresentations: [StandByDisplayStyleAppEnum: DisplayRepresentation] {
        [
            .companion: DisplayRepresentation(title: "互動陪伴眼靈（預設）", subtitle: "輕觸互動氣泡 + 專注與休憩按鈕"),
            .readingBuddy: DisplayRepresentation(title: "伴讀書桌眼靈", subtitle: "待機與專注時陪你翻書看書"),
            .minimalClock: DisplayRepresentation(title: "極簡專注鐘", subtitle: "放大倒數計時與極簡雙眼互動")
        ]
    }

    var modelValue: AbyssStandByDisplayStyle {
        switch self {
        case .companion: return .companion
        case .readingBuddy: return .readingBuddy
        case .minimalClock: return .minimalClock
        }
    }
}

@available(iOS 17.0, *)
enum StandByDurationPresetAppEnum: Int, AppEnum {
    case followApp = 0
    case m15 = 15
    case m25 = 25
    case m45 = 45
    case m90 = 90

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "預設專注時長"
    }

    static var caseDisplayRepresentations: [StandByDurationPresetAppEnum: DisplayRepresentation] {
        [
            .followApp: "跟隨目前設定",
            .m15: "15 分鐘",
            .m25: "25 分鐘",
            .m45: "45 分鐘",
            .m90: "90 分鐘"
        ]
    }
}

@available(iOS 17.0, *)
struct AbyssGazeStandByConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "AbyssGaze StandBy 陪伴設定"
    static var description = IntentDescription("自訂 iPhone StandBy 方框內的眼靈顯示風格與預設專注時長。")

    @Parameter(title: "顯示風格", default: .companion)
    var displayStyle: StandByDisplayStyleAppEnum

    @Parameter(title: "預設專注時長", default: .followApp)
    var presetDuration: StandByDurationPresetAppEnum

    @Parameter(title: "顯示互動台詞氣泡", default: true)
    var showSpeechBubble: Bool

    init() {}
}

// MARK: - Interactive StandBy Widget Intents (Run in-place without opening the app)

@available(iOS 17.0, *)
struct StandByTapEyeIntent: AppIntent {
    static var title: LocalizedStringResource = "互動輕觸眼靈"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.tapEye()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct StartStandByFocusIntent: AppIntent {
    static var title: LocalizedStringResource = "在 StandBy 開始專注"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "專注分鐘數")
    var minutesOverride: Int?

    init() {
        self.minutesOverride = nil
    }

    init(minutesOverride: Int?) {
        self.minutesOverride = minutesOverride
    }

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.startFocus(minutesOverride: minutesOverride)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct CycleStandByDurationIntent: AppIntent {
    static var title: LocalizedStringResource = "切換 StandBy 專注時長"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.cycleDuration()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct ToggleStandByRestIntent: AppIntent {
    static var title: LocalizedStringResource = "StandBy 合眼歇息 60 秒"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.toggleRest()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct ToggleStandByTouchGuardIntent: AppIntent {
    static var title: LocalizedStringResource = "切換 StandBy 防誤觸／防潮鎖定"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.toggleTouchGuard()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct EndStandByFocusIntent: AppIntent {
    static var title: LocalizedStringResource = "結束 StandBy 專注"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.requestGuardedEndFocus()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct SootheStandByAngerIntent: AppIntent {
    static var title: LocalizedStringResource = "安撫 StandBy 眼靈消氣"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.sootheAnger()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

@available(iOS 17.0, *)
struct ResetStandByToIdleIntent: AppIntent {
    static var title: LocalizedStringResource = "收下獎勵並回到待機"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        _ = AbyssStandByEngine.claimVictoryAndReset()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
