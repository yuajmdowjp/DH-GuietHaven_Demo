import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Shared Entry & Timeline Provider

struct AbyssGazeStandByEntry: TimelineEntry {
    let date: Date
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
    let targetMinutes: Int
    let taskTitle: String
    let streakDays: Int
    let bondLevel: Int
    let focusStartDate: Date?
    let focusEndDate: Date?
    let restEndDate: Date?
    let victoryBonusCount: Int
    let isReacting: Bool
    let isBlinking: Bool
    let isReadingBook: Bool
    let isTouchGuardLocked: Bool
    let silentPeerCount: Int
    let isEndConfirmationArmed: Bool
    let displayStyle: AbyssStandByDisplayStyle
    let launchNonce: String?
}

@available(iOS 17.0, *)
struct AbyssGazeStandByProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> AbyssGazeStandByEntry {
        AbyssGazeStandByEntry(
            date: Date(),
            phase: .idle,
            mood: "IDLE",
            modeTitle: "待機陪伴",
            focusScore: 100,
            speechBubble: "輕觸眼靈互動 · 隨時開跑",
            yawDeg: 0,
            pitchDeg: 0,
            pokeDirection: 0,
            angerLevel: 1,
            irisStyleId: AbyssIrisSkin.classicAmber.rawValue,
            targetMinutes: 25,
            taskTitle: "",
            streakDays: 3,
            bondLevel: 2,
            focusStartDate: nil,
            focusEndDate: nil,
            restEndDate: nil,
            victoryBonusCount: 0,
            isReacting: false,
            isBlinking: false,
            isReadingBook: false,
            isTouchGuardLocked: false,
            silentPeerCount: 0,
            isEndConfirmationArmed: false,
            displayStyle: .companion,
            launchNonce: nil
        )
    }

    func snapshot(for configuration: AbyssGazeStandByConfigIntent, in context: Context) async -> AbyssGazeStandByEntry {
        makeEntry(for: Date(), configuration: configuration)
    }

    func timeline(for configuration: AbyssGazeStandByConfigIntent, in context: Context) async -> Timeline<AbyssGazeStandByEntry> {
        let now = Date()
        let defaults = AbyssGazeSharedState.store
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: now)
        let state = AbyssStandByEngine.loadState(from: defaults, now: now)
        let style = configuration.displayStyle.modelValue
        let timestamps = AbyssStandByEngine.timelineDates(for: state, displayStyle: style, from: now)

        let entries = timestamps.map { timestamp in
            makeEntry(
                for: timestamp,
                state: state,
                profile: profile,
                configuration: configuration
            )
        }

        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 7, to: now) ?? now.addingTimeInterval(420)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }

    private func makeEntry(
        for date: Date,
        configuration: AbyssGazeStandByConfigIntent
    ) -> AbyssGazeStandByEntry {
        let defaults = AbyssGazeSharedState.store
        let profile = AbyssGazeSharedState.loadProfile(from: defaults, now: date)
        let state = AbyssStandByEngine.loadState(from: defaults, now: date)
        return makeEntry(for: date, state: state, profile: profile, configuration: configuration)
    }

    private func makeEntry(
        for date: Date,
        state: AbyssStandByState,
        profile: AbyssUserProfile,
        configuration: AbyssGazeStandByConfigIntent
    ) -> AbyssGazeStandByEntry {
        let style = configuration.displayStyle.modelValue
        let resolved = AbyssStandByEngine.resolvedEntry(state: state, profile: profile, displayStyle: style, at: date)
        let preset = configuration.presetDuration.rawValue
        let resolvedMinutes = (resolved.phase == .idle && preset > 0 && state.source != "standby")
            ? preset
            : resolved.targetMinutes

        return AbyssGazeStandByEntry(
            date: date,
            phase: resolved.phase,
            mood: resolved.mood,
            modeTitle: resolved.modeTitle,
            focusScore: resolved.focusScore,
            speechBubble: resolved.speechBubble,
            yawDeg: resolved.yawDeg,
            pitchDeg: resolved.pitchDeg,
            pokeDirection: resolved.pokeDirection,
            angerLevel: resolved.angerLevel,
            irisStyleId: resolved.irisStyleId,
            targetMinutes: resolvedMinutes,
            taskTitle: resolved.taskTitle,
            streakDays: resolved.streakDays,
            bondLevel: resolved.bondLevel,
            focusStartDate: resolved.focusStartDate,
            focusEndDate: resolved.focusEndDate,
            restEndDate: resolved.restEndDate,
            victoryBonusCount: resolved.victoryBonusCount,
            isReacting: resolved.isReacting,
            isBlinking: resolved.isBlinking,
            isReadingBook: resolved.isReadingBook,
            isTouchGuardLocked: resolved.isTouchGuardLocked,
            silentPeerCount: resolved.silentPeerCount,
            isEndConfirmationArmed: resolved.isEndConfirmationArmed,
            displayStyle: style,
            launchNonce: resolved.launchNonce
        )
    }
}

// MARK: - 1. StandBy 方框 A：完全的純淨眼球（無字、直接點擊互動）

@available(iOS 17.0, *)
struct AbyssGazeStandByWidget: Widget {
    let kind: String = "AbyssGazeStandByWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: AbyssGazeStandByConfigIntent.self,
            provider: AbyssGazeStandByProvider()
        ) { entry in
            AbyssGazePureEyeSquareView(entry: entry)
        }
        .configurationDisplayName("AbyssGaze 純淨眼靈")
        .description("極簡無字方框：只有完整可互動的 3D 眼靈（點擊可摸摸、驚嚇、喚醒或消氣），適合與時間方框搭配放在 StandBy。")
        .supportedFamilies([.systemSmall, .accessoryCircular])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(true)
    }
}

@available(iOS 17.0, *)
struct AbyssGazePureEyeSquareView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    let entry: AbyssGazeStandByEntry

    private var isStandByDarkCanvas: Bool { !showsBackground }
    private var isFullColor: Bool { renderingMode == .fullColor }
    private var isAngry: Bool { entry.phase == .angry || entry.mood == "ANGRY" }
    private var isJoyfulOrPetting: Bool { entry.mood == "JOYFUL" || entry.mood == "PETTING" }
    private var showBookProp: Bool {
        entry.isReadingBook
            && !isAngry
            && entry.phase != .resting
            && entry.mood != "DROWSY"
            && entry.mood != "PETTING"
    }

    private var glowColor: Color {
        if isAngry { return Color(red: 0.94, green: 0.27, blue: 0.27) }
        if isJoyfulOrPetting { return Color(red: 0.98, green: 0.75, blue: 0.14) }
        switch entry.irisStyleId {
        case "cosmic_nebula": return Color(red: 0.39, green: 0.40, blue: 0.95)
        case "mecha_gold": return Color(red: 0.92, green: 0.70, blue: 0.03)
        default: return Color(red: 0.85, green: 0.47, blue: 0.02)
        }
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Button(intent: StandByTapEyeIntent()) {
                WidgetEyeView(
                    mood: entry.mood,
                    size: 46,
                    yawDeg: entry.yawDeg,
                    pitchDeg: entry.pitchDeg,
                    angerLevel: entry.angerLevel,
                    irisStyleId: entry.irisStyleId,
                    pokeDirection: entry.pokeDirection,
                    isBlinking: entry.isBlinking
                )
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("互動輕觸眼靈")
            .containerBackground(for: .widget) { Color.clear }

        default:
            GeometryReader { geo in
                let orbSize = min(geo.size.width, geo.size.height) * (showBookProp ? 0.68 : 0.78)
                Button(intent: StandByTapEyeIntent()) {
                    ZStack {
                        if isStandByDarkCanvas && isFullColor {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [
                                            glowColor.opacity(isAngry ? 0.34 : (isJoyfulOrPetting ? 0.28 : 0.18)),
                                            Color.clear
                                        ],
                                        center: .center,
                                        startRadius: 10,
                                        endRadius: orbSize * 0.76
                                    )
                                )
                                .frame(width: geo.size.width, height: geo.size.height)
                                .widgetAccentable(false)
                        }

                        WidgetEyeView(
                            mood: entry.mood,
                            size: orbSize,
                            yawDeg: entry.yawDeg,
                            pitchDeg: entry.pitchDeg,
                            angerLevel: entry.angerLevel,
                            bounceUp: isAngry && entry.isReacting,
                            irisStyleId: entry.irisStyleId,
                            pokeDirection: entry.pokeDirection,
                            showBookProp: showBookProp,
                            isBlinking: entry.isBlinking,
                            warmBookCandlelight: isStandByDarkCanvas && showBookProp
                        )
                        .offset(y: showBookProp ? -orbSize * 0.08 : 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("互動輕觸眼靈")
            }
            .containerBackground(for: .widget) {
                AbyssWidgetCardBackground(
                    isStandByDarkCanvas: isStandByDarkCanvas,
                    isAngry: isAngry,
                    isJoyfulOrPetting: isJoyfulOrPetting
                )
            }
        }
    }
}

// MARK: - 2. StandBy 方框 B：時間與互動控制方框

@available(iOS 17.0, *)
struct AbyssGazeTimerWidget: Widget {
    let kind: String = "AbyssGazeTimerWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: AbyssGazeStandByConfigIntent.self,
            provider: AbyssGazeStandByProvider()
        ) { entry in
            AbyssGazeTimerSquareView(entry: entry)
        }
        .configurationDisplayName("AbyssGaze 專注時間與控制")
        .description("搭配純淨眼靈放在 StandBy 另一側方框，顯示即時時間、倒數計時、狀態提示與專注控制鍵。")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(true)
    }
}

@available(iOS 17.0, *)
struct AbyssGazeTimerSquareView: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    let entry: AbyssGazeStandByEntry

    private var theme: AbyssWidgetTheme {
        AbyssWidgetTheme(entry: entry, showsBackground: showsBackground, renderingMode: renderingMode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                AbyssStatusBadge(entry: entry, theme: theme)
                Spacer(minLength: 2)
                AbyssTouchGuardToggleButton(isLocked: entry.isTouchGuardLocked, theme: theme)
                AbyssOpenAppCircleLink(launchNonce: entry.launchNonce, theme: theme)
            }

            Spacer(minLength: 0)

            AbyssHeroClockDisplay(entry: entry, theme: theme, timerFontSize: 30, clockFontSize: 28)

            AbyssTimerSubCaption(entry: entry, theme: theme)

            Spacer(minLength: 0)

            AbyssInteractiveDockView(entry: entry, theme: theme)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .containerBackground(for: .widget) {
            AbyssWidgetCardBackground(
                isStandByDarkCanvas: theme.isStandByDarkCanvas,
                isAngry: theme.isAngry,
                isJoyfulOrPetting: theme.isJoyfulOrPetting
            )
        }
        .widgetURL(AbyssStandByEngine.widgetDeepLinkURL(host: "focus", launchNonce: entry.launchNonce))
    }
}

// MARK: - 3. 長條形 A（.systemMedium）：合併左純眼球 + 右時間與互動控制

@available(iOS 17.0, *)
struct AbyssGazeMergedWideWidget: Widget {
    let kind: String = "AbyssGazeMergedWideWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: AbyssGazeStandByConfigIntent.self,
            provider: AbyssGazeStandByProvider()
        ) { entry in
            AbyssGazeMergedWideView(entry: entry)
        }
        .configurationDisplayName("AbyssGaze 眼靈專注長條面板")
        .description("長條雙欄設計：左側顯示可點擊互動的完整眼靈，右側顯示即時時鐘倒數與專注控制。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(true)
    }
}

@available(iOS 17.0, *)
struct AbyssGazeMergedWideView: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    let entry: AbyssGazeStandByEntry

    private var theme: AbyssWidgetTheme {
        AbyssWidgetTheme(entry: entry, showsBackground: showsBackground, renderingMode: renderingMode)
    }

    private var showBookProp: Bool {
        entry.isReadingBook
            && !theme.isAngry
            && entry.phase != .resting
            && entry.mood != "DROWSY"
            && entry.mood != "PETTING"
    }

    var body: some View {
        GeometryReader { geo in
            let eyeSize = min(geo.size.height * (showBookProp ? 0.64 : 0.74), geo.size.width * 0.34)
            HStack(spacing: 12) {
                Button(intent: StandByTapEyeIntent()) {
                    ZStack {
                        if theme.isStandByDarkCanvas && theme.isFullColor {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [theme.accentColor.opacity(0.24), Color.clear],
                                        center: .center,
                                        startRadius: 8,
                                        endRadius: eyeSize * 0.75
                                    )
                                )
                                .frame(width: eyeSize * 1.15, height: eyeSize * 1.15)
                                .widgetAccentable(false)
                        }
                        WidgetEyeView(
                            mood: entry.mood,
                            size: eyeSize,
                            yawDeg: entry.yawDeg,
                            pitchDeg: entry.pitchDeg,
                            angerLevel: entry.angerLevel,
                            bounceUp: theme.isAngry && entry.isReacting,
                            irisStyleId: entry.irisStyleId,
                            pokeDirection: entry.pokeDirection,
                            showBookProp: showBookProp,
                            isBlinking: entry.isBlinking,
                            warmBookCandlelight: theme.isStandByDarkCanvas && showBookProp
                        )
                        .offset(y: showBookProp ? -eyeSize * 0.08 : 0)
                    }
                    .frame(width: geo.size.width * 0.38, height: geo.size.height - 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("互動輕觸眼靈")

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        AbyssStatusBadge(entry: entry, theme: theme)
                        if entry.silentPeerCount > 0 {
                            AbyssSilentCoFocusPill(count: entry.silentPeerCount, theme: theme)
                        }
                        Spacer(minLength: 2)
                        AbyssTouchGuardToggleButton(isLocked: entry.isTouchGuardLocked, theme: theme)
                        AbyssOpenAppCircleLink(launchNonce: entry.launchNonce, theme: theme)
                    }

                    Spacer(minLength: 0)

                    AbyssHeroClockDisplay(entry: entry, theme: theme, timerFontSize: 28, clockFontSize: 26)

                    AbyssTimerSubCaption(entry: entry, theme: theme)

                    Spacer(minLength: 0)

                    AbyssInteractiveDockView(entry: entry, theme: theme)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .containerBackground(for: .widget) {
            AbyssWidgetCardBackground(
                isStandByDarkCanvas: theme.isStandByDarkCanvas,
                isAngry: theme.isAngry,
                isJoyfulOrPetting: theme.isJoyfulOrPetting
            )
        }
        .widgetURL(AbyssStandByEngine.widgetDeepLinkURL(host: "focus", launchNonce: entry.launchNonce))
    }
}

// MARK: - 4. 長條形 B（.systemMedium / .accessoryRectangular）：單獨只有置中大眼睛（完全無字如圖）

@available(iOS 17.0, *)
struct AbyssGazeSoloEyeWideWidget: Widget {
    let kind: String = "AbyssGazeSoloEyeWideWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: AbyssGazeStandByConfigIntent.self,
            provider: AbyssGazeStandByProvider()
        ) { entry in
            AbyssGazeSoloEyeWideView(entry: entry)
        }
        .configurationDisplayName("AbyssGaze 獨眼凝視長條")
        .description("純粹置中的大型互動眼球長條小工具，完全無文字干擾，輕觸即可摸摸或互動。")
        .supportedFamilies([.systemMedium, .accessoryRectangular])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(true)
    }
}

@available(iOS 17.0, *)
struct AbyssGazeSoloEyeWideView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    let entry: AbyssGazeStandByEntry

    private var theme: AbyssWidgetTheme {
        AbyssWidgetTheme(entry: entry, showsBackground: showsBackground, renderingMode: renderingMode)
    }

    private var showBookProp: Bool {
        entry.isReadingBook
            && !theme.isAngry
            && entry.phase != .resting
            && entry.mood != "DROWSY"
            && entry.mood != "PETTING"
    }

    var body: some View {
        switch family {
        case .accessoryRectangular:
            GeometryReader { geo in
                let orbSize = min(geo.size.height * (showBookProp ? 0.78 : 0.96), geo.size.width * 0.44)
                Button(intent: StandByTapEyeIntent()) {
                    WidgetEyeView(
                        mood: entry.mood,
                        size: orbSize,
                        yawDeg: entry.yawDeg,
                        pitchDeg: entry.pitchDeg,
                        angerLevel: entry.angerLevel,
                        bounceUp: theme.isAngry && entry.isReacting,
                        irisStyleId: entry.irisStyleId,
                        pokeDirection: entry.pokeDirection,
                        showBookProp: showBookProp,
                        isBlinking: entry.isBlinking
                    )
                    .offset(y: showBookProp ? -orbSize * 0.08 : 0)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("互動輕觸眼靈")
            }
            .containerBackground(for: .widget) { Color.clear }

        default:
            GeometryReader { geo in
                let orbSize = min(geo.size.height * (showBookProp ? 0.72 : 0.90), geo.size.width * 0.46)
                Button(intent: StandByTapEyeIntent()) {
                    ZStack {
                        if theme.isStandByDarkCanvas && theme.isFullColor {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [theme.accentColor.opacity(0.24), Color.clear],
                                        center: .center,
                                        startRadius: 10,
                                        endRadius: orbSize * 0.78
                                    )
                                )
                                .frame(width: orbSize * 1.25, height: orbSize * 1.15)
                                .widgetAccentable(false)
                        }

                        WidgetEyeView(
                            mood: entry.mood,
                            size: orbSize,
                            yawDeg: entry.yawDeg,
                            pitchDeg: entry.pitchDeg,
                            angerLevel: entry.angerLevel,
                            bounceUp: theme.isAngry && entry.isReacting,
                            irisStyleId: entry.irisStyleId,
                            pokeDirection: entry.pokeDirection,
                            showBookProp: showBookProp,
                            isBlinking: entry.isBlinking,
                            warmBookCandlelight: theme.isStandByDarkCanvas && showBookProp
                        )
                        .offset(y: showBookProp ? -orbSize * 0.08 : 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("互動輕觸眼靈")
            }
            .containerBackground(for: .widget) {
                AbyssWidgetCardBackground(
                    isStandByDarkCanvas: theme.isStandByDarkCanvas,
                    isAngry: theme.isAngry,
                    isJoyfulOrPetting: theme.isJoyfulOrPetting
                )
            }
        }
    }
}

// MARK: - Shared UI Building Blocks

@available(iOS 17.0, *)
private struct AbyssWidgetTheme {
    let isStandByDarkCanvas: Bool
    let isFullColor: Bool
    let isAngry: Bool
    let isJoyfulOrPetting: Bool
    let irisStyleId: String

    init(entry: AbyssGazeStandByEntry, showsBackground: Bool, renderingMode: WidgetRenderingMode) {
        self.isStandByDarkCanvas = !showsBackground
        self.isFullColor = renderingMode == .fullColor
        self.isAngry = entry.phase == .angry || entry.mood == "ANGRY"
        self.isJoyfulOrPetting = entry.mood == "JOYFUL" || entry.mood == "PETTING"
        self.irisStyleId = entry.irisStyleId
    }

    var primaryInk: Color {
        (isStandByDarkCanvas || !isFullColor)
            ? Color.white
            : Color(red: 0.17, green: 0.15, blue: 0.14)
    }

    var secondaryInk: Color {
        (isStandByDarkCanvas || !isFullColor)
            ? Color.white.opacity(0.74)
            : Color(red: 0.45, green: 0.42, blue: 0.39)
    }

    var accentColor: Color {
        if isAngry { return Color(red: 0.94, green: 0.27, blue: 0.27) }
        switch irisStyleId {
        case "cosmic_nebula": return Color(red: 0.39, green: 0.40, blue: 0.95)
        case "mecha_gold": return Color(red: 0.92, green: 0.70, blue: 0.03)
        default: return Color(red: 0.85, green: 0.47, blue: 0.02)
        }
    }

    func pillFillColor(emphasized: Bool) -> Color {
        if !isFullColor {
            return Color.white.opacity(emphasized ? 0.28 : 0.12)
        }
        if isStandByDarkCanvas {
            if emphasized {
                if !isAngry && irisStyleId == "mecha_gold" {
                    return Color(red: 0.72, green: 0.50, blue: 0.02).opacity(0.92)
                }
                return accentColor.opacity(0.86)
            }
            return Color.white.opacity(0.13)
        }
        if emphasized {
            return isAngry ? Color(red: 0.86, green: 0.15, blue: 0.15) : Color(red: 0.17, green: 0.15, blue: 0.14)
        }
        return Color.white.opacity(0.90)
    }
}

private struct AbyssWidgetCardBackground: View {
    let isStandByDarkCanvas: Bool
    let isAngry: Bool
    let isJoyfulOrPetting: Bool

    var body: some View {
        if isStandByDarkCanvas {
            Color.black
        } else if isAngry {
            Color(red: 0.99, green: 0.90, blue: 0.90)
        } else if isJoyfulOrPetting {
            Color(red: 1.0, green: 0.98, blue: 0.92)
        } else {
            Color(red: 0.95, green: 0.94, blue: 0.92)
        }
    }
}

@available(iOS 17.0, *)
private struct AbyssStatusBadge: View {
    let entry: AbyssGazeStandByEntry
    let theme: AbyssWidgetTheme

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(theme.accentColor)
                .frame(width: 6, height: 6)
                .widgetAccentable()

            if entry.phase == .focusing {
                Text("專注中")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(theme.accentColor)
                    .widgetAccentable()
            } else if entry.phase == .resting {
                Text("護眼歇息")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(theme.accentColor)
                    .widgetAccentable()
            } else if theme.isAngry {
                Text("分心 Lv.\(entry.angerLevel)")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(theme.isFullColor ? Color(red: 0.86, green: 0.15, blue: 0.15) : theme.primaryInk)
                    .widgetAccentable()
            } else if entry.phase == .victory {
                Text("契約達成")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(theme.accentColor)
                    .widgetAccentable()
            } else {
                Text(entry.streakDays > 0 ? "🔥 \(entry.streakDays)天 · Lv.\(entry.bondLevel)" : "Lv.\(entry.bondLevel)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.secondaryInk)
            }
        }
        .lineLimit(1)
    }
}

@available(iOS 17.0, *)
private struct AbyssSilentCoFocusPill: View {
    let count: Int
    let theme: AbyssWidgetTheme

    var body: some View {
        HStack(spacing: 3) {
            Text("••")
                .font(.system(size: 8, weight: .black))
                .foregroundStyle(theme.accentColor.opacity(0.9))
            Image(systemName: "person.2.fill")
                .font(.system(size: 8.5, weight: .bold))
            Text("\(count)人靜音")
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(theme.secondaryInk)
        .lineLimit(1)
    }
}

@available(iOS 17.0, *)
private struct AbyssTouchGuardToggleButton: View {
    let isLocked: Bool
    let theme: AbyssWidgetTheme

    var body: some View {
        Button(intent: ToggleStandByTouchGuardIntent()) {
            Image(systemName: isLocked ? "drop.halffull" : "shield")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(isLocked ? Color(red: 0.98, green: 0.75, blue: 0.14) : theme.secondaryInk)
                .padding(4.5)
                .background(
                    isLocked
                        ? Color(red: 0.96, green: 0.62, blue: 0.04).opacity(theme.isStandByDarkCanvas ? 0.25 : 0.16)
                        : theme.pillFillColor(emphasized: false)
                )
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(isLocked ? Color(red: 0.96, green: 0.62, blue: 0.04).opacity(0.70) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isLocked ? "防誤觸鎖定中" : "開啟防誤觸鎖定")
    }
}

@available(iOS 17.0, *)
private struct AbyssOpenAppCircleLink: View {
    let launchNonce: String?
    let theme: AbyssWidgetTheme

    var body: some View {
        Link(destination: AbyssStandByEngine.widgetDeepLinkURL(host: "focus", launchNonce: launchNonce)) {
            Image(systemName: "arrow.up.forward.app.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.secondaryInk)
                .padding(4.5)
                .background(theme.pillFillColor(emphasized: false))
                .clipShape(Circle())
        }
        .accessibilityLabel("開啟 AbyssGaze 全螢幕專注")
    }
}

@available(iOS 17.0, *)
private struct AbyssHeroClockDisplay: View {
    let entry: AbyssGazeStandByEntry
    let theme: AbyssWidgetTheme
    let timerFontSize: CGFloat
    let clockFontSize: CGFloat

    var body: some View {
        if entry.phase == .focusing, let end = entry.focusEndDate, end > entry.date {
            VStack(alignment: .leading, spacing: 4) {
                Text(end, style: .timer)
                    .font(.system(size: timerFontSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .widgetAccentable()

                if let start = entry.focusStartDate, end > start {
                    ProgressView(timerInterval: start...end, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.linear)
                    .tint(theme.accentColor)
                    .scaleEffect(y: 1.15)
                    .clipShape(Capsule())
                    .widgetAccentable()
                }
            }
        } else if entry.phase == .resting, let restEnd = entry.restEndDate, restEnd > entry.date {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("😴")
                    .font(.system(size: timerFontSize * 0.65))
                Text(restEnd, style: .timer)
                    .font(.system(size: timerFontSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.accentColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .widgetAccentable()
            }
        } else if theme.isAngry {
            Text("💢 Lv.\(entry.angerLevel)")
                .font(.system(size: clockFontSize * 0.88, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.isFullColor ? Color(red: 0.86, green: 0.15, blue: 0.15) : theme.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .widgetAccentable()
        } else if entry.phase == .victory {
            Text("🎉 +\(entry.victoryBonusCount * 5) XP")
                .font(.system(size: clockFontSize * 0.84, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.accentColor)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .widgetAccentable()
        } else {
            Text(entry.date, style: .time)
                .font(.system(size: clockFontSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .widgetAccentable()
        }
    }
}

@available(iOS 17.0, *)
private struct AbyssTimerSubCaption: View {
    let entry: AbyssGazeStandByEntry
    let theme: AbyssWidgetTheme

    private var captionText: String {
        if entry.isReacting
            || entry.isReadingBook
            || entry.mood == "CURIOUS"
            || theme.isAngry
            || entry.phase == .victory
            || entry.mood == "DROWSY" {
            return entry.speechBubble
        }
        let cleanTask = entry.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTask.isEmpty {
            return cleanTask
        }
        if entry.phase == .focusing {
            return "目標 \(entry.targetMinutes) 分鐘 · 守備中"
        }
        if entry.phase == .resting {
            return "合眼歇息 · 保護雙眼"
        }
        return "契約時長 \(entry.targetMinutes) 分鐘"
    }

    var body: some View {
        Text(captionText)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(
                theme.isAngry && theme.isFullColor
                    ? (theme.isStandByDarkCanvas ? Color(red: 1.0, green: 0.72, blue: 0.72) : Color(red: 0.65, green: 0.08, blue: 0.10))
                    : theme.secondaryInk
            )
            .lineLimit(1)
            .minimumScaleFactor(0.78)
    }
}

@available(iOS 17.0, *)
private struct AbyssInteractiveDockView: View {
    let entry: AbyssGazeStandByEntry
    let theme: AbyssWidgetTheme

    var body: some View {
        switch entry.phase {
        case .idle:
            HStack(spacing: 6) {
                Button(intent: StartStandByFocusIntent(minutesOverride: entry.targetMinutes)) {
                    dockButtonLabel(icon: "play.fill", text: "專注", emphasized: true)
                }
                .buttonStyle(.plain)

                Button(intent: CycleStandByDurationIntent()) {
                    dockButtonLabel(icon: "timer", text: "\(entry.targetMinutes)m", emphasized: false)
                }
                .buttonStyle(.plain)
            }

        case .focusing:
            HStack(spacing: 6) {
                Button(intent: ToggleStandByRestIntent()) {
                    dockButtonLabel(icon: "eye.slash.fill", text: "歇60s", emphasized: false)
                }
                .buttonStyle(.plain)

                Button(intent: EndStandByFocusIntent()) {
                    dockButtonLabel(
                        icon: entry.isEndConfirmationArmed ? "checkmark.shield.fill" : "stop.fill",
                        text: entry.isEndConfirmationArmed
                            ? "確認結束"
                            : (entry.isTouchGuardLocked ? "雙擊結束" : "結束"),
                        emphasized: true
                    )
                }
                .buttonStyle(.plain)
            }

        case .resting:
            HStack(spacing: 6) {
                Button(intent: ToggleStandByRestIntent()) {
                    dockButtonLabel(icon: "eye.fill", text: "回歸", emphasized: true)
                }
                .buttonStyle(.plain)

                Button(intent: EndStandByFocusIntent()) {
                    dockButtonLabel(icon: "stop.fill", text: "結束", emphasized: false)
                }
                .buttonStyle(.plain)
            }

        case .angry:
            HStack(spacing: 6) {
                Button(intent: SootheStandByAngerIntent()) {
                    dockButtonLabel(icon: "hand.wave.fill", text: "消氣", emphasized: true)
                }
                .buttonStyle(.plain)

                Link(destination: AbyssStandByEngine.widgetDeepLinkURL(host: "focus", launchNonce: entry.launchNonce)) {
                    dockButtonLabel(icon: "camera.viewfinder", text: "回App", emphasized: false)
                }
            }

        case .victory:
            HStack(spacing: 6) {
                Button(intent: StandByTapEyeIntent()) {
                    dockButtonLabel(icon: "heart.fill", text: "摸頭\(entry.victoryBonusCount)/5", emphasized: true)
                }
                .buttonStyle(.plain)

                Button(intent: ResetStandByToIdleIntent()) {
                    dockButtonLabel(icon: "checkmark", text: "完成", emphasized: false)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func dockButtonLabel(icon: String, text: String, emphasized: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(text)
                .font(.system(size: 10.5, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(emphasized ? Color.white : theme.primaryInk)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(
            Capsule()
                .fill(theme.pillFillColor(emphasized: emphasized))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            (emphasized ? theme.accentColor : theme.primaryInk).opacity(theme.isStandByDarkCanvas ? 0.45 : 0.14),
                            lineWidth: 1
                        )
                )
        )
        .widgetAccentable(emphasized)
    }
}
