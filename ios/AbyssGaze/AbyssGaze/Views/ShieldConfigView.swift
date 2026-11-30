import SwiftUI

struct ShieldConfigView: View {
    @ObservedObject var viewModel: AbyssGazeViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "shield.checkered")
                            .foregroundStyle(Color.abyssWarn)
                        Text("iOS Screen Time 護盾架構")
                            .font(.headline)
                            .foregroundStyle(Color.abyssInk)
                    }

                    Text("透過相機（ARKit / Vision）與陀螺儀（CoreMotion）雙感測偵測分心，並於實機搭配 FamilyControls / ManagedSettings 觸發系統級 ShieldConfiguration 護盾，需持續回歸注視方能解除。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider().background(Color.abyssBorder)

                    HStack {
                        Text("目前護盾狀態")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(viewModel.isShieldLocked ? "SHIELD_LOCKED" : "STANDBY")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(viewModel.isShieldLocked ? Color.abyssAlert : Color.abyssFocus)
                    }
                }
                .padding(16)
                .background(cardBackground())

                VStack(alignment: .leading, spacing: 12) {
                    Text("受保護黑名單 App 清單 (ManagedSettings)")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)

                    ForEach(viewModel.blockedApps, id: \.self) { bundleId in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(appDisplayName(for: bundleId))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.abyssInk)
                                Text(bundleId)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("已納管")
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.abyssFocus.opacity(0.14))
                                .foregroundStyle(Color.abyssFocus)
                                .clipShape(Capsule())
                        }
                        .padding(10)
                        .background(Color.abyssBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(16)
                .background(cardBackground())

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("解除封鎖需持續回歸時間")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.abyssInk)
                        Spacer()
                        Text(String(format: "%.1f 秒", viewModel.unlockGazeSeconds))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.abyssFocus)
                    }
                    Slider(value: $viewModel.unlockGazeSeconds, in: 2...15, step: 0.5)
                        .tint(Color.abyssFocus)
                }
                .padding(16)
                .background(cardBackground())
            }
            .padding(16)
        }
        .background(Color.abyssBackground)
    }

    private func appDisplayName(for bundleId: String) -> String {
        switch bundleId {
        case "com.burbn.instagram": return "Instagram"
        case "com.zhiliaoapp.musically": return "TikTok"
        case "com.google.ios.youtube": return "YouTube"
        case "com.atebits.Tweetie2": return "X (Twitter)"
        default: return bundleId
        }
    }

    private func cardBackground() -> some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(Color.abyssCard)
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Color.abyssBorder, lineWidth: 1)
            )
    }
}
