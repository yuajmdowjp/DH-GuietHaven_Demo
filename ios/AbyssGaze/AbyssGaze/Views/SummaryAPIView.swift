import SwiftUI

struct SummaryAPIView: View {
    @ObservedObject var viewModel: AbyssGazeViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Metrics Grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    metricCard(title: "遙測總幀數", value: "\(viewModel.totalFrames)", color: .abyssFocus)
                    metricCard(title: "分心攔截次數", value: "\(viewModel.distractionCount)", color: .abyssAlert)
                    metricCard(title: "平均專注分數", value: String(format: "%.1f", viewModel.averageFocusScore), color: .abyssWarn)
                    metricCard(title: "觸覺震動提醒", value: viewModel.hapticsEnabled ? "開啟" : "關閉", color: .abyssInk)
                }

                // FastAPI Backend Connection
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("FastAPI 後端同步設定")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.abyssInk)
                        Spacer()
                        Toggle("同步", isOn: $viewModel.useRemoteBackend)
                            .labelsHidden()
                            .tint(Color.abyssFocus)
                    }

                    TextField("https://api.abyssgaze.example", text: $viewModel.backendURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                        .padding(10)
                        .background(Color.abyssBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(Color.abyssInk)

                    if !viewModel.backendEndpointWarning.isEmpty {
                        Text(viewModel.backendEndpointWarning)
                            .font(.caption2)
                            .foregroundStyle(Color.abyssAlert)
                    }

                    HStack {
                        Button("測試 /health 連線") {
                            Task { await viewModel.checkBackendHealth() }
                        }
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.abyssFocus.opacity(0.2))
                        .foregroundStyle(Color.abyssFocus)
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                        Spacer()

                        Text(viewModel.backendReachable ? "已連線" : "單機離線引擎")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(viewModel.backendReachable ? Color.abyssFocus : .secondary)
                    }
                }
                .padding(16)
                .background(cardBackground())

                // Event Log Stream
                VStack(alignment: .leading, spacing: 10) {
                    Text("Panopticon 事件紀錄流")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)

                    if viewModel.eventLogs.isEmpty {
                        Text("尚無遙測紀錄，請啟動專注場次。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.eventLogs) { log in
                            HStack(alignment: .top, spacing: 10) {
                                Circle()
                                    .fill(log.gazeState.accentColor)
                                    .frame(width: 8, height: 8)
                                    .padding(.top, 5)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("[\(log.gazeState.rawValue)] 分數 \(log.focusScore) · LV.\(log.oppressionLevel)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(log.gazeState.accentColor)
                                    Text(log.message)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.88))
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .padding(16)
                .background(cardBackground())
            }
            .padding(16)
        }
        .background(Color.abyssBackground)
    }

    private func metricCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .heavy, design: .monospaced))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground())
    }

    private func cardBackground() -> some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(Color.abyssCard)
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Color.abyssBorder, lineWidth: 1)
            )
    }
}
