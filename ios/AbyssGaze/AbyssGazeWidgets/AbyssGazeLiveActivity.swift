import ActivityKit
import SwiftUI
import WidgetKit

struct AbyssGazeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AbyssGazeActivityAttributes.self) { context in
            // Lock Screen / StandBy / Alert Banner (Giant Eyeball + Short Words)
            StandByAndAlertBannerView(context: context)
                .activityBackgroundTint(
                    context.state.isAngryAlert
                        ? Color(red: 0.14, green: 0.03, blue: 0.03)
                        : Color(red: 0.07, green: 0.07, blue: 0.08)
                )
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    EyeBubbleAlertRow(
                        mood: context.state.mood,
                        speechBubble: context.state.speechBubble,
                        isAngryAlert: context.state.isAngryAlert,
                        bounceUp: context.state.bounceUp,
                        yawDeg: context.state.yawDeg,
                        pitchDeg: context.state.pitchDeg,
                        angerLevel: context.state.angerLevel,
                        distractedSince: context.state.distractedSince,
                        irisStyleId: context.state.irisStyleId,
                        eyeSize: context.state.isAngryAlert ? 82 : 72,
                        leadingPadding: 14
                    )
                    .padding(.vertical, 2)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    if !context.state.isAngryAlert {
                        Text(context.attributes.sessionStartDate, style: .timer)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.orange)
                            .padding(.top, 4)
                    }
                }
            } compactLeading: {
                WidgetEyeView(
                    mood: context.state.mood,
                    size: 22,
                    yawDeg: context.state.yawDeg,
                    pitchDeg: context.state.pitchDeg,
                    angerLevel: context.state.angerLevel,
                    irisStyleId: context.state.irisStyleId
                )
            } compactTrailing: {
                if context.state.isAngryAlert {
                    if let since = context.state.distractedSince {
                        Text(since, style: .timer)
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.42))
                            .frame(maxWidth: 46)
                    } else {
                        Text(context.state.angerLevel >= 3 ? "💢💢" : "💢")
                            .font(.caption2)
                    }
                } else {
                    Text(context.attributes.sessionStartDate, style: .timer)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.orange)
                        .frame(maxWidth: 44)
                }
            } minimal: {
                WidgetEyeView(
                    mood: context.state.mood,
                    size: 20,
                    yawDeg: context.state.yawDeg,
                    pitchDeg: context.state.pitchDeg,
                    angerLevel: context.state.angerLevel,
                    irisStyleId: context.state.irisStyleId
                )
            }
        }
    }
}

private struct StandByAndAlertBannerView: View {
    @Environment(\.isActivityFullscreen) private var isActivityFullscreen
    let context: ActivityViewContext<AbyssGazeActivityAttributes>

    var body: some View {
        EyeBubbleAlertRow(
            mood: context.state.mood,
            speechBubble: context.state.speechBubble,
            isAngryAlert: context.state.isAngryAlert,
            bounceUp: context.state.bounceUp,
            yawDeg: context.state.yawDeg,
            pitchDeg: context.state.pitchDeg,
            angerLevel: context.state.angerLevel,
            distractedSince: context.state.distractedSince,
            irisStyleId: context.state.irisStyleId,
            eyeSize: isActivityFullscreen
                ? (context.state.isAngryAlert ? 116 : 102)
                : (context.state.isAngryAlert ? 86 : 74),
            leadingPadding: isActivityFullscreen ? 18 : 8
        )
        .padding(.vertical, isActivityFullscreen ? 20 : 12)
        .padding(.horizontal, isActivityFullscreen ? 22 : 14)
        .widgetURL(AbyssStandByEngine.widgetDeepLinkURL(host: "focus", launchNonce: context.state.launchNonce))
    }
}

private struct EyeBubbleAlertRow: View {
    let mood: String
    let speechBubble: String
    let isAngryAlert: Bool
    let bounceUp: Bool
    let yawDeg: Double
    let pitchDeg: Double
    let angerLevel: Int
    let distractedSince: Date?
    let irisStyleId: String
    let eyeSize: CGFloat
    let leadingPadding: CGFloat

    var body: some View {
        let clampedAnger = min(4, max(1, angerLevel))
        let penaltySec = Int(AbyssPenaltyPolicy.unlockSeconds(forAngerLevel: clampedAnger))
        let needsPet = AbyssPenaltyPolicy.requiresPetting(forAngerLevel: clampedAnger)

        HStack(alignment: .center, spacing: 10) {
            WidgetEyeView(
                mood: mood,
                size: eyeSize,
                yawDeg: yawDeg,
                pitchDeg: pitchDeg,
                angerLevel: angerLevel,
                bounceUp: bounceUp,
                irisStyleId: irisStyleId
            )
            .padding(.leading, leadingPadding)

            VStack(alignment: .trailing, spacing: 6) {
                WidgetSpeechBubbleView(
                    text: speechBubble,
                    isAngry: isAngryAlert,
                    bounceUp: bounceUp,
                    angerLevel: angerLevel
                )

                if isAngryAlert, let since = distractedSince {
                    HStack(spacing: 3) {
                        Text("偷看")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.72))
                        Text(since, style: .timer)
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 34, alignment: .trailing)
                            .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.45))
                        Text(needsPet ? "· 需撫摸\(penaltySec)s" : "· 懲罰\(penaltySec)s")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Color.white.opacity(0.92))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color(red: 0.28, green: 0.05, blue: 0.06).opacity(0.92))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(Color(red: 0.94, green: 0.27, blue: 0.27).opacity(0.65), lineWidth: 1)
                    )
                }
            }

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WidgetSpeechBubbleView: View {
    let text: String
    let isAngry: Bool
    let bounceUp: Bool
    let angerLevel: Int

    var body: some View {
        let clampedAnger = min(4, max(1, angerLevel))
        Text(text)
            .font(.system(size: isAngry ? CGFloat(17 + clampedAnger) : 15, weight: .black))
            .foregroundStyle(
                isAngry
                    ? Color(red: 0.72, green: 0.06, blue: 0.09)
                    : Color.white
            )
            .lineLimit(3)
            .minimumScaleFactor(0.68)
            .padding(.leading, 22)
            .padding(.trailing, 15)
            .padding(.vertical, 11)
            .background(
                ComicSpeechBubbleShape(tailWidth: 10, cornerRadius: 16)
                    .fill(
                        isAngry
                            ? LinearGradient(
                                colors: [Color.white, Color(red: 1.0, green: 0.89 - Double(clampedAnger) * 0.03, blue: 0.89 - Double(clampedAnger) * 0.03)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            : LinearGradient(
                                colors: [Color(red: 0.17, green: 0.17, blue: 0.21), Color(red: 0.12, green: 0.12, blue: 0.15)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                    )
            )
            .overlay(
                ComicSpeechBubbleShape(tailWidth: 10, cornerRadius: 16)
                    .stroke(
                        isAngry ? Color(red: 0.94, green: 0.22 - Double(clampedAnger) * 0.03, blue: 0.22) : Color.orange.opacity(0.45),
                        lineWidth: isAngry ? CGFloat(2.0 + Double(clampedAnger) * 0.5) : 1.5
                    )
            )
            .shadow(
                color: isAngry ? Color.red.opacity(0.35) : Color.black.opacity(0.25),
                radius: 8,
                x: 0,
                y: 4
            )
            .scaleEffect(isAngry ? (bounceUp ? 1.06 : 1.0) : 1.0, anchor: .leading)
            .offset(y: isAngry ? (bounceUp ? -6 : 0) : 0)
            .rotationEffect(.degrees(isAngry ? (bounceUp ? -2.2 : -0.5) : 0), anchor: .leading)
            .animation(.spring(response: 0.30, dampingFraction: 0.44), value: bounceUp)
            .animation(.spring(response: 0.36, dampingFraction: 0.48), value: isAngry)
    }
}

private struct ComicSpeechBubbleShape: Shape {
    let tailWidth: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let left = rect.minX + tailWidth
        let right = rect.maxX
        let top = rect.minY
        let bottom = rect.maxY
        let midY = rect.midY
        let r = min(cornerRadius, rect.height * 0.45, (rect.width - tailWidth) * 0.45)

        var path = Path()
        path.move(to: CGPoint(x: left + r, y: top))
        path.addLine(to: CGPoint(x: right - r, y: top))
        path.addQuadCurve(to: CGPoint(x: right, y: top + r), control: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: right, y: bottom - r))
        path.addQuadCurve(to: CGPoint(x: right - r, y: bottom), control: CGPoint(x: right, y: bottom))
        path.addLine(to: CGPoint(x: left + r, y: bottom))
        path.addQuadCurve(to: CGPoint(x: left, y: bottom - r), control: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: left, y: midY + 7))
        path.addLine(to: CGPoint(x: rect.minX, y: midY + 1))
        path.addLine(to: CGPoint(x: left, y: midY - 6))
        path.addLine(to: CGPoint(x: left, y: top + r))
        path.addQuadCurve(to: CGPoint(x: left + r, y: top), control: CGPoint(x: left, y: top))
        path.closeSubpath()
        return path
    }
}
