import SwiftUI
#if canImport(FamilyControls) && !targetEnvironment(simulator)
import FamilyControls
#endif

struct ShieldConfigView: View {
    @ObservedObject var viewModel: AbyssGazeViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showFamilyPicker: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "shield.checkered")
                                .foregroundStyle(Color.abyssWarn)
                            Text("iOS Screen Time 防卡死護盾")
                                .font(.headline)
                                .foregroundStyle(Color.abyssInk)
                        }

                        Text("整合端側 AI 視線與系統級 FamilyControls / ManagedSettings 護盾，並內建防卡死看門狗（避開同類軟體永久鎖死 Bug）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Divider().background(Color.abyssBorder)

                        HStack {
                            Text("系統護盾權限")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(viewModel.shieldBridge.authorizationLabel)
                                .font(.caption2.bold())
                                .foregroundStyle(Color.abyssInk)
                        }

                        Text(viewModel.shieldBridge.watchdogNote)
                            .font(.caption2)
                            .foregroundStyle(Color.abyssFocus)

                        HStack(spacing: 10) {
                            Button("啟用／檢查系統護盾授權") {
                                Task { await viewModel.shieldBridge.requestAuthorizationIfSupported() }
                            }
                            .buttonStyle(.plain)
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.abyssFocus.opacity(0.16))
                            .foregroundStyle(Color.abyssFocus)
                            .clipShape(Capsule())

                            Button("緊急重置所有護盾") {
                                viewModel.shieldBridge.emergencyResetAllShields()
                            }
                            .buttonStyle(.plain)
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.abyssAlert.opacity(0.14))
                            .foregroundStyle(Color.abyssAlert)
                            .clipShape(Capsule())
                        }
                    }
                    .padding(16)
                    .background(cardBackground())

                VStack(alignment: .leading, spacing: 12) {
                    Text("預設監控黑名單 App 清單（Android／參考用）")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)

                    Text(
                        viewModel.shieldBridge.systemShieldEnabled
                            ? "iOS 系統層封鎖需透過下方的 Apple FamilyActivityPicker 選取實機 App Token 才會生效。"
                            : "目前尚未取得實機 FamilyControls 授權／Entitlement；下方清單僅供參考與 Android 同步，系統不會對他廠 App 套用 Screen Time 遮罩。"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                    #if canImport(FamilyControls) && !targetEnvironment(simulator)
                    if viewModel.shieldBridge.systemShieldEnabled {
                        Button("選擇要封鎖的 iOS App (Screen Time)") {
                            showFamilyPicker = true
                        }
                        .buttonStyle(.plain)
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.abyssInk)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .familyActivityPicker(
                            isPresented: $showFamilyPicker,
                            selection: $viewModel.shieldBridge.activitySelection
                        )
                    }
                    #endif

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
                            Text(viewModel.shieldBridge.isOSManagedSettingsEnforced ? "OS 護盾已納管" : "僅端側偵測")
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background((viewModel.shieldBridge.isOSManagedSettingsEnforced ? Color.abyssFocus : Color.secondary).opacity(0.14))
                                .foregroundStyle(viewModel.shieldBridge.isOSManagedSettingsEnforced ? Color.abyssFocus : .secondary)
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
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.abyssBackground)
        .navigationTitle("護盾與防卡死設定")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
                    .fontWeight(.bold)
            }
        }
        }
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
