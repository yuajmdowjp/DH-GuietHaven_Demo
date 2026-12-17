import ActivityKit
import Foundation
import UIKit
import UserNotifications
import WidgetKit

@MainActor
final class LiveActivityManager: ObservableObject {
    @Published private(set) var liveActivityStatusText: String = "未啟動"
    private var currentActivity: Activity<AbyssGazeActivityAttributes>?
    private var backgroundReAlertTask: Task<Void, Never>?
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid

    func requestNotificationPermissionIfNeeded() {
        guard !ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    func cancelBackgroundAlertLoop() {
        backgroundReAlertTask?.cancel()
        backgroundReAlertTask = nil
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        endActiveBackgroundTask()
    }

    private func endActiveBackgroundTask() {
        if backgroundTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskId)
            backgroundTaskId = .invalid
        }
    }

    private var silentAlertSound: AlertConfiguration.AlertSound {
        .named("silent_alert.caf")
    }

    private func escalatedText(base: String, angerLevel: Int) -> String {
        let clean = base.trimmingCharacters(in: CharacterSet(charactersIn: "！!"))
        switch min(4, max(1, angerLevel)) {
        case 1: return "\(clean)！"
        case 2: return "\(clean)！！"
        default: return "\(clean)！！！"
        }
    }

    private func scheduleBackupEscalatingAlarms(baseSpeech: String) {
        guard !ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            // Schedule increasingly urgent silent visual alerts after iOS suspends ~30s background execution.
            let offsets: [(delay: TimeInterval, stage: Int)] = [
                (28.0, 3), (31.5, 4), (34.5, 4), (37.0, 4), (39.5, 4), (42.0, 4), (44.5, 4), (47.0, 4)
            ]
            for (idx, item) in offsets.enumerated() {
                let content = UNMutableNotificationContent()
                content.title = item.stage >= 4 ? "💢💢💢 非常生氣" : "💢💢 快回來"
                content.body = "\(baseSpeech.trimmingCharacters(in: CharacterSet(charactersIn: "！!")))！！！"
                content.sound = nil
                content.interruptionLevel = .timeSensitive
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: item.delay, repeats: false)
                let req = UNNotificationRequest(identifier: "abyss_escalate_\(idx)", content: content, trigger: trigger)
                center.add(req, withCompletionHandler: nil)
            }
        }
    }

    func startFocusActivity(modeTitle: String, irisStyleId: String = "classic_amber") {
        AbyssGazeSharedState.saveSnapshot(
            mood: "IDLE",
            modeTitle: modeTitle,
            focusScore: 100,
            statusText: "專注守護進行中",
            irisStyleId: irisStyleId
        )
        WidgetCenter.shared.reloadAllTimelines()

        let authInfo = ActivityAuthorizationInfo()
        guard authInfo.areActivitiesEnabled else {
            liveActivityStatusText = "系統未開啟「即時動態 (Live Activities)」權限"
            return
        }

        // End any stale activities from previous runs so Dynamic Island stays clean
        for old in Activity<AbyssGazeActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }

        let attrs = AbyssGazeActivityAttributes(
            focusModeTitle: modeTitle,
            sessionStartDate: Date()
        )
        let sbNonce = AbyssStandByEngine.loadState().launchNonce
        let state = AbyssGazeActivityAttributes.ContentState(
            mood: "IDLE",
            focusScore: 100,
            speechBubble: "專注守護中",
            isAngryAlert: false,
            bounceUp: false,
            yawDeg: 0.0,
            pitchDeg: 0.0,
            angerLevel: 1,
            distractedSince: nil,
            irisStyleId: irisStyleId,
            launchNonce: sbNonce
        )
        let content = ActivityContent(state: state, staleDate: nil)
        do {
            let requested = try Activity.request(
                attributes: attrs,
                content: content,
                pushType: nil
            )
            currentActivity = requested
            liveActivityStatusText = "Apple 靈動島即時動態已啟動 (\(requested.id.prefix(6)))"
        } catch {
            liveActivityStatusText = "靈動島啟動失敗：\(error.localizedDescription)"
        }
    }

    func updateFocusActivity(
        mood: String,
        modeTitle: String,
        focusScore: Int,
        speechBubble: String,
        isAngryAlert: Bool,
        popDynamicIslandAlert: Bool,
        yawDeg: Double = 0.0,
        pitchDeg: Double = 0.0,
        angerLevel: Int = 1,
        distractedSince: Date? = nil,
        irisStyleId: String = "classic_amber",
        speechForStage: (@MainActor (Int) -> String)? = nil,
        onEscalatedStage: (@MainActor (Int) -> Void)? = nil,
        shouldKeepBackgroundReAlerting: (@MainActor () -> Bool)? = nil,
        angleProvider: (@MainActor () -> (yaw: Double, pitch: Double))? = nil
    ) {
        AbyssGazeSharedState.saveSnapshot(
            mood: mood,
            modeTitle: modeTitle,
            focusScore: focusScore,
            statusText: speechBubble,
            yawDeg: yawDeg,
            pitchDeg: pitchDeg,
            angerLevel: angerLevel,
            irisStyleId: irisStyleId
        )
        WidgetCenter.shared.reloadAllTimelines()

        guard let activity = currentActivity ?? Activity<AbyssGazeActivityAttributes>.activities.first else {
            return
        }
        currentActivity = activity

        cancelBackgroundAlertLoop()

        let initialStage = min(4, max(1, angerLevel))
        let initialText = isAngryAlert ? escalatedText(base: speechBubble, angerLevel: initialStage) : speechBubble
        let activeSince = isAngryAlert ? (distractedSince ?? Date()) : nil
        let sbNonce = AbyssStandByEngine.loadState().launchNonce
        let initialState = AbyssGazeActivityAttributes.ContentState(
            mood: mood,
            focusScore: focusScore,
            speechBubble: initialText,
            isAngryAlert: isAngryAlert,
            bounceUp: popDynamicIslandAlert || isAngryAlert,
            yawDeg: yawDeg,
            pitchDeg: pitchDeg,
            angerLevel: initialStage,
            distractedSince: activeSince,
            irisStyleId: irisStyleId,
            launchNonce: sbNonce
        )
        let content = ActivityContent(state: initialState, staleDate: nil)

        // Hold a single background task so SpringBoard keeps re-popping the Dynamic Island with escalating urgency and gyro tilt.
        backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "AbyssGazeDynamicIslandAlert") { [weak self] in
            Task { @MainActor in
                self?.backgroundReAlertTask?.cancel()
                self?.backgroundReAlertTask = nil
                self?.endActiveBackgroundTask()
            }
        }

        backgroundReAlertTask = Task { [weak self] in
            if popDynamicIslandAlert {
                if shouldKeepBackgroundReAlerting?() == true {
                    self?.scheduleBackupEscalatingAlarms(baseSpeech: speechBubble)
                }
                let alert = AlertConfiguration(
                    title: LocalizedStringResource(stringLiteral: "💢"),
                    body: LocalizedStringResource(stringLiteral: initialText),
                    sound: self?.silentAlertSound ?? .default
                )
                await activity.update(content, alertConfiguration: alert)

                // Escalating visual re-pop schedule: shorter intervals + higher anger + vertical hopping (completely silent).
                let stages: [(delayNs: UInt64, level: Int, bounceUp: Bool)] = [
                    (5_800_000_000, 2, false),
                    (4_400_000_000, 3, true),
                    (3_200_000_000, 4, false),
                    (2_400_000_000, 4, true),
                    (2_100_000_000, 4, false),
                    (1_900_000_000, 4, true),
                    (1_900_000_000, 4, false),
                    (1_900_000_000, 4, true),
                    (1_900_000_000, 4, false),
                ]

                for step in stages {
                    guard !Task.isCancelled, let self, shouldKeepBackgroundReAlerting?() == true else { break }
                    try? await Task.sleep(nanoseconds: step.delayNs)
                    guard !Task.isCancelled, shouldKeepBackgroundReAlerting?() == true else { break }

                    let angles = angleProvider?() ?? (yaw: yawDeg, pitch: pitchDeg)
                    onEscalatedStage?(step.level)
                    let baseForStage = speechForStage?(step.level) ?? speechBubble
                    let text = self.escalatedText(base: baseForStage, angerLevel: step.level)
                    var standBy = AbyssStandByEngine.loadState()
                    if standBy.phase == .angry {
                        standBy.angerLevel = step.level
                        standBy.speechBubble = text
                        standBy.yawDeg = angles.yaw
                        standBy.pitchDeg = angles.pitch
                        standBy.modeTitle = "抓包生氣 Lv.\(step.level)"
                        standBy.updatedAt = Date()
                        AbyssStandByEngine.saveState(standBy)
                    } else {
                        AbyssGazeSharedState.saveSnapshot(
                            mood: mood,
                            modeTitle: modeTitle,
                            focusScore: focusScore,
                            statusText: text,
                            yawDeg: angles.yaw,
                            pitchDeg: angles.pitch,
                            angerLevel: step.level
                        )
                    }
                    WidgetCenter.shared.reloadAllTimelines()

                    let refreshState = AbyssGazeActivityAttributes.ContentState(
                        mood: mood,
                        focusScore: focusScore,
                        speechBubble: text,
                        isAngryAlert: isAngryAlert,
                        bounceUp: step.bounceUp,
                        yawDeg: angles.yaw,
                        pitchDeg: angles.pitch,
                        angerLevel: step.level,
                        distractedSince: activeSince,
                        irisStyleId: irisStyleId,
                        launchNonce: standBy.launchNonce
                    )
                    let marks = String(repeating: "💢", count: min(3, step.level))
                    let refreshAlert = AlertConfiguration(
                        title: LocalizedStringResource(stringLiteral: marks),
                        body: LocalizedStringResource(stringLiteral: text),
                        sound: self.silentAlertSound
                    )
                    await activity.update(
                        ActivityContent(state: refreshState, staleDate: nil),
                        alertConfiguration: refreshAlert
                    )
                }
            } else {
                await activity.update(content)
            }
            self?.endActiveBackgroundTask()
        }
    }

    func scheduleForgivenessReturnReminder(afterSeconds: TimeInterval = 90) {
        guard !ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["abyss_forgiveness_end"])
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "豁免時間到囉"
            content.body = "90 秒緊急暫離結束，回來繼續守護專注契約！"
            content.sound = nil
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(5, afterSeconds), repeats: false)
            let req = UNNotificationRequest(identifier: "abyss_forgiveness_end", content: content, trigger: trigger)
            center.add(req, withCompletionHandler: nil)
        }
    }

    func endFocusActivity(avgScore: Double, aborted: Bool = false, irisStyleId: String = "classic_amber") {
        cancelBackgroundAlertLoop()
        let moodStr = aborted ? "IDLE" : "JOYFUL"
        let status = aborted ? "本次契約已中斷" : "契約完成，來摸頭領賞吧！"
        AbyssGazeSharedState.saveSnapshot(
            mood: moodStr,
            modeTitle: "待機陪伴",
            focusScore: Int(avgScore.rounded()),
            statusText: status,
            yawDeg: 0,
            pitchDeg: 0,
            angerLevel: 1,
            irisStyleId: irisStyleId
        )
        WidgetCenter.shared.reloadAllTimelines()

        let activities = Activity<AbyssGazeActivityAttributes>.activities
        let finalState = AbyssGazeActivityAttributes.ContentState(
            mood: moodStr,
            focusScore: Int(avgScore.rounded()),
            speechBubble: aborted ? "下次我們再一起完成！" : "契約達成！快回來摸頭領賞",
            isAngryAlert: false,
            bounceUp: false,
            yawDeg: 0,
            pitchDeg: 0,
            angerLevel: 1,
            irisStyleId: irisStyleId
        )
        for activity in activities {
            Task {
                await activity.end(ActivityContent(state: finalState, staleDate: nil), dismissalPolicy: .immediate)
            }
        }
        currentActivity = nil
        liveActivityStatusText = aborted ? "契約中斷" : "契約圓滿完成"
    }
}
