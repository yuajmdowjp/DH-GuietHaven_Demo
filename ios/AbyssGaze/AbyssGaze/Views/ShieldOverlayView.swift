import SwiftUI

struct ShieldOverlayView: View {
    @ObservedObject var viewModel: AbyssGazeViewModel

    private var progress: Double {
        guard viewModel.unlockGazeSeconds > 0 else { return 0 }
        return min(1.0, viewModel.sustainedUnlockSeconds / viewModel.unlockGazeSeconds)
    }

    var body: some View {
        ZStack {
            Color(hex: "#F3F1EC").opacity(0.95)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled")
                    Text("IOS · SCREEN TIME SHIELD ACTIVE")
                }
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.abyssAlert)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.abyssAlert.opacity(0.12))
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(Color.abyssAlert.opacity(0.35), lineWidth: 1)
                )

                Text("深淵凝視介入中")
                    .font(.title2.bold())
                    .foregroundStyle(Color.abyssInk)

                let trimmedGoal = viewModel.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedGoal.isEmpty {
                    Text("🎯 守護目標：【\(trimmedGoal)】")
                        .font(.caption.bold())
                        .foregroundStyle(Color.abyssAlert)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.abyssAlert.opacity(0.10))
                        .clipShape(Capsule())
                        .accessibilityIdentifier("shieldGoalPill")
                }

                Text(viewModel.lastInterventionReason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)

                // Circular Gaze Hold Progress + Abyss Eye
                ZStack {
                    Circle()
                        .stroke(Color.abyssBorder, lineWidth: 8)
                        .frame(width: 196, height: 196)

                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            Color.abyssFocus,
                            style: StrokeStyle(lineWidth: 8, lineCap: .round)
                        )
                        .frame(width: 196, height: 196)
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.1), value: progress)

                    AbyssEyeView(
                        gazeState: viewModel.isHoldingGazeUnlock ? .focused : .distracted,
                        yawDeg: 0,
                        pitchDeg: 0,
                        size: 132,
                        isJoyful: viewModel.isHoldingGazeUnlock || viewModel.isPhysicalRecoverySteady
                    )
                }
                .padding(.vertical, 6)

                VStack(spacing: 6) {
                    Text(String(format: "%.1f / %.1f 秒", viewModel.sustainedUnlockSeconds, viewModel.unlockGazeSeconds))
                        .font(.system(size: 20, weight: .heavy, design: .monospaced))
                        .foregroundStyle(viewModel.isHoldingGazeUnlock ? Color.abyssFocus : Color.abyssAlert)

                    Text(viewModel.unlockMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                // Hold-to-Gaze Unlock Button
                Text(viewModel.isHoldingGazeUnlock ? "持續注視深淵中..." : "按住「注視深淵」滿 5 秒解鎖")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(viewModel.isHoldingGazeUnlock ? Color.abyssFocus : Color.abyssAlert)
                    )
                    .padding(.horizontal, 24)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                viewModel.beginGazeUnlockHold()
                            }
                            .onEnded { _ in
                                viewModel.cancelGazeUnlockHold()
                            }
                    )
                    .accessibilityIdentifier("holdToUnlockButton")
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 28)
                    .fill(Color.abyssCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28)
                            .strokeBorder(Color.abyssAlert.opacity(0.5), lineWidth: 1.5)
                    )
            )
            .padding(20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shieldOverlayView")
    }
}
