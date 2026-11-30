import SwiftUI
import WidgetKit

struct AbyssGazeStandByEntry: TimelineEntry {
    let date: Date
    let mood: String
    let modeTitle: String
    let focusScore: Int
    let statusText: String
    let yawDeg: Double
    let pitchDeg: Double
    let angerLevel: Int
}

struct AbyssGazeStandByProvider: TimelineProvider {
    func placeholder(in context: Context) -> AbyssGazeStandByEntry {
        AbyssGazeStandByEntry(
            date: Date(),
            mood: "IDLE",
            modeTitle: "桌面防拿模式",
            focusScore: 100,
            statusText: "小眼睛待機陪伴中",
            yawDeg: 0,
            pitchDeg: 0,
            angerLevel: 1
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (AbyssGazeStandByEntry) -> Void) {
        let snap = AbyssGazeSharedState.loadSnapshot()
        completion(
            AbyssGazeStandByEntry(
                date: Date(),
                mood: snap.mood,
                modeTitle: snap.modeTitle,
                focusScore: snap.focusScore,
                statusText: snap.statusText,
                yawDeg: snap.yawDeg,
                pitchDeg: snap.pitchDeg,
                angerLevel: snap.angerLevel
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AbyssGazeStandByEntry>) -> Void) {
        let snap = AbyssGazeSharedState.loadSnapshot()
        let entry = AbyssGazeStandByEntry(
            date: Date(),
            mood: snap.mood,
            modeTitle: snap.modeTitle,
            focusScore: snap.focusScore,
            statusText: snap.statusText,
            yawDeg: snap.yawDeg,
            pitchDeg: snap.pitchDeg,
            angerLevel: snap.angerLevel
        )
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

struct AbyssGazeStandByWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AbyssGazeStandByEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            WidgetEyeView(mood: entry.mood, size: 46, yawDeg: entry.yawDeg, pitchDeg: entry.pitchDeg, angerLevel: entry.angerLevel)
                .containerBackground(for: .widget) { Color.clear }

        case .accessoryRectangular:
            HStack(spacing: 8) {
                WidgetEyeView(mood: entry.mood, size: 34, yawDeg: entry.yawDeg, pitchDeg: entry.pitchDeg, angerLevel: entry.angerLevel)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AbyssGaze · [\(entry.mood)]")
                        .font(.caption2.bold())
                    Text("\(entry.modeTitle) · \(entry.focusScore)%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .containerBackground(for: .widget) { Color.clear }

        default:
            // iOS 17+ StandBy systemSmall Widget Card
            VStack(spacing: 8) {
                HStack {
                    Text("[\(entry.mood)]")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(entry.mood == "ANGRY" ? Color.red : Color.orange)
                    Spacer()
                    Text("\(entry.focusScore)%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.primary)
                }

                WidgetEyeView(mood: entry.mood, size: 74, yawDeg: entry.yawDeg, pitchDeg: entry.pitchDeg, angerLevel: entry.angerLevel)

                Text(entry.modeTitle)
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
            }
            .padding(4)
            .containerBackground(for: .widget) {
                entry.mood == "ANGRY"
                    ? Color(red: 0.99, green: 0.90, blue: 0.90)
                    : Color(red: 0.95, green: 0.94, blue: 0.92)
            }
        }
    }
}

struct AbyssGazeStandByWidget: Widget {
    let kind: String = "AbyssGazeStandByWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AbyssGazeStandByProvider()) { entry in
            AbyssGazeStandByWidgetView(entry: entry)
        }
        .configurationDisplayName("AbyssGaze 待機陪伴")
        .description("在 iPhone 待機模式（StandBy）與桌面顯示即時小眼睛陪伴狀態。")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}
