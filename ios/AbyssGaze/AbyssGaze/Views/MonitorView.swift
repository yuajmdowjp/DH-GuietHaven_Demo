import SwiftUI

struct MonitorView: View {
    @ObservedObject var viewModel: AbyssGazeViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                DynamicIslandBanner(
                    status: viewModel.dynamicIslandStatus,
                    gazeState: viewModel.gazeState,
                    focusScore: viewModel.focusScore
                )

                // Living Eye Hero Card
                VStack(spacing: 12) {
                    HStack {
                        Label(viewModel.gazeState.displayTitle, systemImage: "eye.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(viewModel.gazeState.accentColor)

                        Spacer()

                        Text("LV.\(viewModel.oppressionLevel)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(viewModel.gazeState.accentColor.opacity(0.14))
                            .foregroundStyle(viewModel.gazeState.accentColor)
                            .clipShape(Capsule())
                    }

                    AbyssEyeView(
                        gazeState: viewModel.gazeState,
                        yawDeg: viewModel.yawDeg,
                        pitchDeg: viewModel.pitchDeg,
                        size: 168,
                        isJoyful: viewModel.isJoyful
                    )
                    .padding(.vertical, 6)

                    Text(viewModel.lastInterventionReason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .background(cardBackground(borderColor: viewModel.gazeState.accentColor.opacity(0.35)))

                // Session Control Button
                Button {
                    Task {
                        if viewModel.isSessionActive {
                            viewModel.endSession()
                        } else {
                            await viewModel.startSession()
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: viewModel.isSessionActive ? "stop.circle.fill" : "scope")
                        Text(viewModel.isSessionActive ? "結束深淵監控" : "校正基準姿態並開始專注")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(viewModel.isSessionActive ? Color.abyssAlert : Color.abyssInk)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .accessibilityIdentifier("sessionToggleButton")

                // Real Hardware Sensor Telemetry Card (No mock sliders/presets)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("實體感測器即時讀數")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.abyssInk)
                        Spacer()
                        if viewModel.isSessionActive && viewModel.motionTrackingEnabled {
                            Button("重新校正基準") {
                                viewModel.recalibrateMotionBaseline()
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.abyssFocus.opacity(0.15))
                            .foregroundStyle(Color.abyssFocus)
                            .clipShape(Capsule())
                            .accessibilityIdentifier("recalibrateButton")
                        }
                    }

                    // Sensor Source Status Row
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: "camera.viewfinder")
                                .foregroundStyle(Color.abyssFocus)
                            Text("相機追蹤：\(viewModel.arKitTracker.trackingModeLabel)")
                                .font(.caption)
                                .foregroundStyle(Color.abyssInk)
                            Spacer()
                            Toggle("", isOn: $viewModel.cameraTrackingEnabled)
                                .labelsHidden()
                                .tint(Color.abyssFocus)
                        }

                        HStack {
                            Image(systemName: "gyroscope")
                                .foregroundStyle(Color.abyssWarn)
                            Text(
                                viewModel.motionTracker.isMotionAvailable
                                    ? "陀螺儀與動態感測器已就緒 (10Hz)"
                                    : "無可用實體陀螺儀（例如模擬器）"
                            )
                            .font(.caption)
                            .foregroundStyle(Color.abyssInk)
                            Spacer()
                            Toggle("", isOn: $viewModel.motionTrackingEnabled)
                                .labelsHidden()
                                .tint(Color.abyssWarn)
                        }
                    }

                    Divider().background(Color.abyssBorder)

                    // Live Readout Grid
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        sensorTile(
                            title: "陀螺儀角速度",
                            value: String(format: "%.2f rad/s", viewModel.gyroMagRadS)
                        )
                        sensorTile(
                            title: "裝置傾角偏移",
                            value: String(format: "%.1f°", viewModel.tiltDeltaDeg)
                        )
                        sensorTile(
                            title: "頭部 Yaw / Pitch",
                            value: String(format: "%.0f° / %.0f°", viewModel.yawDeg, viewModel.pitchDeg)
                        )
                        sensorTile(
                            title: "人臉視線鎖定",
                            value: viewModel.faceDetected ? "正臉鎖定" : "未偵測"
                        )
                    }
                }
                .padding(16)
                .background(cardBackground())
            }
            .padding(16)
        }
        .background(Color.abyssBackground)
    }

    private func sensorTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.abyssInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.abyssBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func cardBackground(borderColor: Color = .abyssBorder) -> some View {
        RoundedRectangle(cornerRadius: 22)
            .fill(Color.abyssCard)
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(borderColor, lineWidth: 1)
            )
    }
}
