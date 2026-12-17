import SwiftUI
import UIKit

struct ContentView: View {
    private struct ExportedCapsuleFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    private enum FocusSetupStep {
        case track
        case duration
        case mode
    }

    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = AbyssGazeViewModel()
    @State private var selectedSetupTab: Int = 0
    @State private var homeShowcaseTab: Int = 0
    @State private var focusSetupStep: FocusSetupStep = .track
    @State private var homeBookMode: Bool = false
    @State private var homeEyePoked: Bool = false
    @State private var homeEyePetting: Bool = false
    @State private var homeEyeSpeech: String = ""
    @State private var homeInteractionToken: UUID = UUID()
    @State private var homeTouchStartTime: Date? = nil
    @State private var homeTouchDidDrag: Bool = false
    @State private var showAdvancedSettings = false
    @State private var showSessionHistory = false
    @State private var showShieldSheet = false
    @State private var lifeEraDraft: String = ""
    @State private var showDeveloperDiagnostics = false
    @State private var exportedCapsuleFile: ExportedCapsuleFile? = nil
    @State private var shareImageToPresent: UIImage? = nil
    @State private var showShareSheet = false
    @State private var blinkSlideOffset: CGFloat = 0
    @State private var focusTouchStartTime: Date? = nil
    @State private var focusTouchDidDrag: Bool = false
    @State private var coFocusEntryIsJoin: Bool = false
    @State private var touchGuardUnlockTask: Task<Void, Never>? = nil
    @State private var touchGuardUnlockProgress: Double = 0.0
    @State private var touchGuardHoldCompletedThisDrag: Bool = false
    @State private var touchGuardDragActive: Bool = false
    @State private var restHoldTask: Task<Void, Never>? = nil
    @State private var restHoldProgress: Double = 0.0
    @State private var restHoldCompletedThisDrag: Bool = false

    private let readingAppOptions: [(id: String, name: String)] = [
        ("com.apple.iBooks", "Apple Books"),
        ("com.amazon.Lassen", "Kindle"),
        ("io.readwise.reader", "Readwise"),
        ("notion.id", "Notion"),
    ]

    private var activeMoodTag: String {
        if viewModel.isJoyful { return "[JOYFUL]" }
        if viewModel.isBlinkResting { return "[RESTING]" }
        if viewModel.isForgivenessActive { return "[EXEMPT]" }
        if viewModel.gazeState == .distracted { return "[ANGRY]" }
        if viewModel.isPettingEye { return "[PETTING]" }
        if viewModel.isEyePoked { return "[STARTLED]" }
        switch viewModel.gazeState {
        case .focused: return "[IDLE]"
        case .drifting: return "[CURIOUS]"
        case .distracted: return "[ANGRY]"
        }
    }

    var body: some View {
        Group {
            switch viewModel.phase {
            case .setup:
                setupScreen
            case .calibrating:
                calibratingScreen
            case .focusing:
                fullscreenFocusScreen
            case .victory:
                victoryScreen
            }
        }
        .preferredColorScheme(.light)
        .onChange(of: scenePhase) { _, next in
            viewModel.handleScenePhaseChange(next)
        }
        .onOpenURL { url in
            viewModel.handleDeepLink(url)
        }
        .onChange(of: viewModel.requestedSetupTab) { _, nextTab in
            if let nextTab {
                if nextTab == 1 {
                    focusSetupStep = viewModel.requestedDirectDurationStep ? .duration : .track
                    viewModel.requestedDirectDurationStep = false
                }
                selectedSetupTab = nextTab
                viewModel.requestedSetupTab = nil
            }
        }
        .onChange(of: viewModel.phase) { _, next in
            if next == .setup {
                focusSetupStep = .track
            }
        }
    }

    private func formatClock(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private var setupScreen: some View {
        NavigationStack {
            GeometryReader { geo in
                let isLandscape = geo.size.width > geo.size.height
                VStack(spacing: 0) {
                    VStack(spacing: isLandscape ? 8 : 12) {
                        // Clean Direction A Top Bar: Unified Streak+Level+TotalMinutes pill & Calm Utility Controls
                        HStack(spacing: 8) {
                            HStack(spacing: 5) {
                                Text("🔥 \(viewModel.userProfile.streakDays)天")
                                    .font(.caption2.bold())
                                    .foregroundStyle(viewModel.userProfile.streakDays > 0 ? Color(hex: "#B45309") : Color.abyssInk)
                                Text("·")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                Text("Lv.\(viewModel.userProfile.bondLevel)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(Color.abyssInk)
                                Text("·")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                Text("⏱ \(viewModel.userProfile.totalFocusMinutes)m")
                                    .font(.caption2.bold().monospacedDigit())
                                    .foregroundStyle(Color.abyssFocus)
                                    .accessibilityIdentifier("totalMinutesBadge")
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(viewModel.userProfile.streakDays > 0 ? Color(hex: "#FEF3C7") : Color.white)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("streakBadge")

                            Spacer()

                            if !viewModel.userProfile.sessionHistory.isEmpty {
                                Button {
                                    showSessionHistory = true
                                } label: {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.caption.bold())
                                        .padding(7)
                                        .background(Color.white)
                                        .foregroundStyle(Color(hex: "#78716C"))
                                        .clipShape(Circle())
                                        .overlay(Circle().strokeBorder(Color.abyssBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("historySheetButton")
                            }

                            Button {
                                showShieldSheet = true
                            } label: {
                                HStack(spacing: 3) {
                                    Text("🎟️ \(viewModel.userProfile.weeklyForgivenessPasses)")
                                    Image(systemName: "shield.checkered")
                                        .font(.caption2)
                                }
                                .font(.caption2.bold())
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Color.white)
                                .foregroundStyle(viewModel.userProfile.weeklyForgivenessPasses > 0 ? Color.abyssFocus : .secondary)
                                .clipShape(Capsule())
                                .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("forgivenessQuotaBadge")

                            Button {
                                lifeEraDraft = viewModel.userProfile.lifeEraTitle
                                showAdvancedSettings = true
                            } label: {
                                Image(systemName: "person.crop.circle")
                                    .font(.caption.bold())
                                    .padding(7)
                                    .background(Color.white)
                                    .foregroundStyle(Color(hex: "#78716C"))
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(Color.abyssBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("advancedSettingsButton")
                        }

                    if isLandscape {
                        ScrollView(.vertical, showsIndicators: false) {
                            setupSelectedTabBody
                                .padding(.bottom, 8)
                        }
                    } else {
                        setupSelectedTabBody
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, isLandscape ? 6 : 10)
                .padding(.bottom, isLandscape ? 6 : 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                // Bottom 2-Tab Hub: 眼靈（陪伴首頁）｜ 專注（單人＋多人共學統一流程）
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.abyssBorder)
                        .frame(height: 1)

                    HStack(spacing: 10) {
                        setupBottomTabButton(index: 0, icon: "sparkles", title: "眼靈", id: "setupTab_home")
                        setupBottomTabButton(index: 1, icon: "timer", title: "專注", id: "setupTab_focus")
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, isLandscape ? 5 : 8)
                    .padding(.bottom, 2)
                }
                .background(
                    Color.white
                        .ignoresSafeArea(edges: .bottom)
                )
                }
                .onAppear { syncWindowInterfaceOrientation() }
                .onChange(of: geo.size) { _, _ in syncWindowInterfaceOrientation() }
                .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                    syncWindowInterfaceOrientation()
                }
            }
            .background(Color.abyssBackground)
            .navigationBarHidden(true)
            .sheet(isPresented: $showShieldSheet) {
                ShieldConfigView(viewModel: viewModel)
            }
            .sheet(isPresented: $showSessionHistory) {
                sessionHistorySheet
            }
            .sheet(isPresented: $showAdvancedSettings) {
                advancedSettingsSheet
            }
            .sheet(item: $exportedCapsuleFile) { capsule in
                ActivityShareSheet(activityItems: [capsule.url])
            }
        }
    }

    @ViewBuilder
    private var setupSelectedTabBody: some View {
        if selectedSetupTab == 0 {
            homeCompanionTabContent
        } else {
            focusLobbyTabContent
        }
    }

    private func syncWindowInterfaceOrientation() {
        if UIDevice.current.orientation.isLandscape {
            viewModel.arKitTracker.syncWindowSceneGeometryToDeviceOrientationIfNeeded()
        }
        viewModel.arKitTracker.refreshInterfaceOrientationFromScenes()
    }

    private func setupBottomTabButton(index: Int, icon: String, title: String, id: String) -> some View {
        let active = selectedSetupTab == index
        return Button {
            if index == 1 && selectedSetupTab != 1 {
                focusSetupStep = .track
            }
            selectedSetupTab = index
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.caption2.bold())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? Color.abyssInk : Color.clear)
            .foregroundStyle(active ? Color.white : Color(hex: "#78716C"))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var focusLobbyTabContent: some View {
        switch focusSetupStep {
        case .track:
            trackSelectionStepContent
        case .duration:
            focusDurationStepContent
        case .mode:
            focusModeStepContent
        }
    }

    @ViewBuilder
    private var trackSelectionStepContent: some View {
        VStack(spacing: 14) {
            VStack(spacing: 3) {
                Text("選擇專注方式")
                    .font(.title3.bold())
                    .foregroundStyle(Color.abyssInk)
                Text("先選擇「單人專注」或「多人共學」，再設定時間與守護姿勢")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 4)

            if !viewModel.setupStatusBanner.isEmpty {
                Text(viewModel.setupStatusBanner)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.abyssWarn)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.white)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
            }

            // Card 1: 單人專注
            Button {
                viewModel.contractTrack = .solo
                withAnimation(.easeInOut(duration: 0.18)) {
                    focusSetupStep = .duration
                }
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.abyssInk)
                            .frame(width: 52, height: 52)
                        Image(systemName: "person.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("單人專注")
                                .font(.headline)
                                .foregroundStyle(Color.abyssInk)
                            Text("5～120 分鐘")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.abyssBackground)
                                .foregroundStyle(Color(hex: "#78716C"))
                                .clipShape(Capsule())
                        }
                        Text("自訂專注契約時間與任務目標，由眼靈一對一陪伴並守護分心")
                            .font(.caption)
                            .foregroundStyle(Color(hex: "#78716C"))
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color(hex: "#78716C"))
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 24)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.abyssBorder, lineWidth: 1.2))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("selectSoloTrackCard")

            // Card 2: 多人共學
            Button {
                viewModel.contractTrack = .coFocus
                withAnimation(.easeInOut(duration: 0.18)) {
                    focusSetupStep = .duration
                }
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#FEF3C7"))
                            .frame(width: 52, height: 52)
                        Image(systemName: "person.2.fill")
                            .font(.title3)
                            .foregroundStyle(Color(hex: "#B45309"))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("多人共學")
                                .font(.headline)
                                .foregroundStyle(Color.abyssInk)
                            Text(viewModel.coFocusRoom.map { "房間 #\($0.roomCode)" } ?? "2～8 人共學")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(viewModel.coFocusRoom != nil ? Color(hex: "#FEF3C7") : Color.abyssBackground)
                                .foregroundStyle(viewModel.coFocusRoom != nil ? Color(hex: "#B45309") : Color(hex: "#78716C"))
                                .clipShape(Capsule())
                        }
                        Text(
                            viewModel.coFocusRoom != nil
                                ? "已連線「\(viewModel.coFocusRoom!.roomTitle)」，點擊返回房間大廳"
                                : "開立新房或輸入 4 碼房號會合，與夥伴同框互看或安靜陪讀"
                        )
                            .font(.caption)
                            .foregroundStyle(Color(hex: "#78716C"))
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color(hex: "#78716C"))
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 24)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.abyssBorder, lineWidth: 1.2))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("selectCoFocusTrackCard")

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var focusDurationStepContent: some View {
        let isCoFocus = viewModel.contractTrack == .coFocus
        VStack(spacing: isCoFocus ? 8 : 12) {
            // Breadcrumb back to Solo/Co-Focus gate (zero duplicate top toggle)
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        focusSetupStep = .track
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.caption.bold())
                        Text("切換單／多人")
                            .font(.caption.bold())
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.white)
                    .foregroundStyle(Color.abyssInk)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("backToTrackStepButton")

                Spacer()

                Text(isCoFocus ? "👥 多人共學" : "👤 單人專注")
                    .font(.caption.bold())
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(isCoFocus ? Color(hex: "#FEF3C7") : Color.abyssInk.opacity(0.08))
                    .foregroundStyle(isCoFocus ? Color(hex: "#B45309") : Color.abyssInk)
                    .clipShape(Capsule())
            }

            if isCoFocus, let room = viewModel.coFocusRoom {
                coFocusRoomLobbyContent(room: room)
            } else {
                VStack(spacing: 2) {
                    Text(
                        isCoFocus
                            ? "建立或加入多人共學自習室"
                            : (viewModel.isDrowsyNow ? "眼靈待機 3 天了… 轉動輪盤喚醒 💤" : "Step 1 · 設定專注契約時長")
                    )
                        .font(.headline)
                        .foregroundStyle(Color.abyssInk)
                    Text(
                        isCoFocus
                            ? (coFocusEntryIsJoin ? "輸入 4 碼房號加入，將自動同步房主時長" : "設定房間時長並生成 4 碼房號，進入同儕互視大廳")
                            : "一個步驟決定時間，下一步選擇現場守護模式"
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !viewModel.setupStatusBanner.isEmpty {
                    Text(viewModel.setupStatusBanner)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.abyssWarn)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(Color.white)
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }

                if isCoFocus {
                    HStack(spacing: 6) {
                        trackSwitchPill(title: "✨ 建立新房", active: !coFocusEntryIsJoin, id: "coFocusEntryCreateTab") {
                            coFocusEntryIsJoin = false
                        }
                        trackSwitchPill(title: "🔗 輸入4碼加入", active: coFocusEntryIsJoin, id: "coFocusEntryJoinTab") {
                            coFocusEntryIsJoin = true
                        }
                    }
                    .padding(3)
                    .background(Color.white.opacity(0.9))
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }

                if isCoFocus && coFocusEntryIsJoin {
                    coFocusJoinStepCard
                    Spacer(minLength: 0)
                } else {
                    AbyssDurationWheelView(
                        minutes: $viewModel.targetMinutes,
                        irisStyleId: viewModel.userProfile.equippedIrisId,
                        isDrowsy: viewModel.isDrowsyNow,
                        hapticsEnabled: viewModel.hapticsEnabled,
                        compact: isCoFocus
                    )

                    if isCoFocus {
                        HStack(spacing: 8) {
                            TextField("暱稱", text: $viewModel.coFocusDisplayName)
                                .font(.subheadline)
                                .submitLabel(.done)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .frame(width: 96)
                                .background(Color.white)
                                .foregroundStyle(Color.abyssInk)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.abyssBorder, lineWidth: 1))
                                .accessibilityIdentifier("coFocusDisplayNameField")

                            TextField("自習室目標（如：微積分第五章）", text: $viewModel.taskTitle)
                                .font(.subheadline)
                                .submitLabel(.done)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Color.white)
                                .foregroundStyle(Color.abyssInk)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.abyssBorder, lineWidth: 1))
                                .accessibilityIdentifier("taskTitleField")
                        }
                    } else {
                        TextField("本次任務意圖（選填，如：寫作論文第二章）", text: $viewModel.taskTitle)
                            .font(.subheadline)
                            .submitLabel(.done)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.white)
                            .foregroundStyle(Color.abyssInk)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(Color.abyssBorder, lineWidth: 1)
                            )
                            .accessibilityIdentifier("taskTitleField")
                    }

                    Spacer(minLength: 0)

                    if isCoFocus {
                        Button {
                            Task {
                                let cleanTask = viewModel.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                await viewModel.createCoFocusRoom(
                                    roomTitle: cleanTask.isEmpty ? "深夜衝刺自習室" : cleanTask,
                                    targetMin: viewModel.targetMinutes
                                )
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text("建立共學房 · 進入自習室 (\(AbyssDialMath.formattedDurationTitle(viewModel.targetMinutes)))")
                                Image(systemName: "arrow.right")
                            }
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.abyssInk)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("createCoFocusRoomButton")
                    } else {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                focusSetupStep = .mode
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text("下一步 · 選擇守護模式")
                                Image(systemName: "arrow.right")
                            }
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.abyssInk)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nextToModeStepButton")
                    }
                }
            }
        }
    }

    private func trackSwitchPill(title: String, active: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(active ? Color.abyssInk : Color.clear)
                .foregroundStyle(active ? .white : Color(hex: "#78716C"))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var coFocusJoinStepCard: some View {
        VStack(spacing: 12) {
            if let room = viewModel.coFocusRoom {
                VStack(spacing: 6) {
                    Text("已連線自習室 · #\(room.roomCode)")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)
                    Text("\(room.roomTitle) · 目標 \(room.targetMinutes) 分鐘（與房主同步鎖定）")
                        .font(.caption)
                        .foregroundStyle(Color.abyssFocus)
                    Text("席次 \(room.members.count)/8 · \(room.sessionStatus == "ACTIVE" ? "進行中將直接同步計時" : "待發起同步計時")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("退出此房號") {
                        viewModel.leaveCoFocusRoom()
                    }
                    .font(.caption2.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.abyssAlert.opacity(0.12))
                    .foregroundStyle(Color.abyssAlert)
                    .clipShape(Capsule())
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.abyssFocus.opacity(0.45), lineWidth: 1.2))
                )
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("輸入好友分享的 4 位數字房號")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)
                    Text("加入後將自動對齊房主的專注時長與任務目標，並於下一步選擇你的現場守護模式。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("我的暱稱（選填）", text: $viewModel.coFocusDisplayName)
                        .font(.subheadline)
                        .submitLabel(.done)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.abyssBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.abyssBorder, lineWidth: 1))
                        .accessibilityIdentifier("coFocusDisplayNameField")

                    HStack(spacing: 8) {
                        TextField("輸入 4 碼房號 (如 8492)", text: $viewModel.coFocusInputCode)
                            .font(.subheadline.monospacedDigit())
                            .keyboardType(.numberPad)
                            .submitLabel(.done)
                            .onChange(of: viewModel.coFocusInputCode) { _, newValue in
                                let sanitized = AbyssRoomCodePolicy.sanitize(newValue)
                                if sanitized != newValue {
                                    viewModel.coFocusInputCode = sanitized
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(Color.abyssBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.abyssBorder, lineWidth: 1))
                            .accessibilityIdentifier("coFocusRoomCodeField")

                        Button("加入房號") {
                            Task { await viewModel.joinCoFocusRoom(code: viewModel.coFocusInputCode) }
                        }
                        .buttonStyle(.plain)
                        .font(.subheadline.bold())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.abyssFocus)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("joinCoFocusInlineButton")
                    }

                    if !viewModel.coFocusStatusBanner.isEmpty {
                        Text(viewModel.coFocusStatusBanner)
                            .font(.caption.bold())
                            .foregroundStyle(Color.abyssFocus)
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.abyssBorder, lineWidth: 1))
                )
            }
        }
    }

    @ViewBuilder
    private var focusModeStepContent: some View {
        let isCoFocus = viewModel.contractTrack == .coFocus
        VStack(spacing: 12) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        focusSetupStep = .duration
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                        Text("⏱ \(AbyssDialMath.formattedDurationTitle(viewModel.targetMinutes))")
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white)
                    .foregroundStyle(Color.abyssInk)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("backToDurationStepButton")

                if isCoFocus {
                    Text(
                        viewModel.coFocusRoom.map { "👥 #\($0.roomCode)\(viewModel.isRoomHost ? " · 房主" : " · 隊友")" }
                            ?? "👥 新共學契約"
                    )
                    .font(.caption2.bold())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color.abyssFocus.opacity(0.14))
                    .foregroundStyle(Color.abyssFocus)
                    .clipShape(Capsule())
                }

                Spacer()

                let cleanTask = viewModel.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanTask.isEmpty {
                    Text(cleanTask)
                        .font(.caption2.bold())
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(hex: "#FEF3C7"))
                        .foregroundStyle(Color(hex: "#B45309"))
                        .clipShape(Capsule())
                }
            }

            VStack(spacing: 2) {
                Text(isCoFocus ? "Step 2 · 選擇共學現場守護模式" : "Step 2 · 選擇現場守護模式")
                    .font(.headline)
                    .foregroundStyle(Color.abyssInk)
                Text(
                    isCoFocus
                        ? "共學依然會開啟防分心監控；關閉鏡頭則由眼靈替你看書陪讀"
                        : "啟動後即進入無干擾全螢幕或省電黑屏監控"
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(FocusMode.allCases) { mode in
                        let selected = viewModel.selectedMode == mode
                        Button {
                            viewModel.selectedMode = mode
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(mode.title)
                                        .font(.headline)
                                        .foregroundStyle(Color.abyssInk)
                                    Spacer()
                                    Text(mode.badge)
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(selected ? Color.abyssFocus.opacity(0.16) : Color.abyssBackground)
                                        .foregroundStyle(selected ? Color.abyssFocus : Color(hex: "#78716C"))
                                        .clipShape(Capsule())
                                }
                                Text(mode.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Color(hex: "#78716C"))
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 20)
                                    .fill(selected ? Color(hex: "#FFFDF8") : Color.white)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20)
                                            .strokeBorder(selected ? Color.abyssFocus : Color.abyssBorder, lineWidth: 1.5)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("modeCard_\(mode.rawValue)")
                    }

                    if viewModel.selectedMode == .handheld {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("允許使用的閱讀軟體白名單")
                                .font(.caption.bold())
                                .foregroundStyle(Color.abyssInk)
                            HStack(spacing: 6) {
                                ForEach(readingAppOptions, id: \.id) { item in
                                    let picked = viewModel.allowedReadingApps.contains(item.id)
                                    Button(item.name) {
                                        viewModel.toggleReadingApp(item.id)
                                    }
                                    .buttonStyle(.plain)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(picked ? Color.abyssFocus.opacity(0.16) : Color.abyssBackground)
                                    .foregroundStyle(picked ? Color.abyssFocus : .secondary)
                                    .clipShape(Capsule())
                                }
                            }
                            Toggle("允許暫時切換至閱讀軟體（註：未授權 OS Screen Time 時切離不鎖定）", isOn: $viewModel.allowSwitchForReading)
                                .font(.caption)
                                .tint(Color.abyssFocus)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 18)
                                .fill(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.abyssBorder, lineWidth: 1))
                        )
                    }

                    if isCoFocus {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(
                                "開啟我的鏡頭讓盟友透過監控窗互看",
                                isOn: Binding(
                                    get: { viewModel.coFocusCameraEnabled },
                                    set: { viewModel.setCoFocusCameraEnabled($0) }
                                )
                            )
                            .font(.caption.bold())
                            .tint(Color.abyssFocus)
                            .accessibilityIdentifier("coFocusCameraToggle")

                            Text(
                                viewModel.selectedMode == .deskLock
                                    ? "🔒 桌面防拿已省電關閉鏡頭（眼靈看書中）；開啟鏡頭將自動切換為「立架視線陪伴」"
                                    : (viewModel.coFocusCameraEnabled
                                        ? "📷 已開啟：方格內顯示方形實景與左上角守護眼靈"
                                        : (viewModel.selectedMode == .handheld ? "📱 關閉鏡頭：眼靈將抱著平板陪你閱讀" : "📖 關閉鏡頭：眼靈將安心看書陪讀"))
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 18)
                                .fill(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.abyssBorder, lineWidth: 1))
                        )
                    }
                }
                .padding(.bottom, 4)
            }

            Button {
                Task { await viewModel.startFocusFlow() }
            } label: {
                Text(
                    isCoFocus
                        ? "立下共學契約 · 同步開跑 ⚡"
                        : "立下 \(AbyssDialMath.formattedDurationTitle(viewModel.targetMinutes)) 專注契約"
                )
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.abyssInk)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
            }
            .accessibilityIdentifier("sessionToggleButton")
        }
    }

    private var sessionHistorySheet: some View {
        let completedCount = viewModel.userProfile.sessionHistory.filter { $0.completionStatus == "COMPLETED" }.count
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("累計專注時間")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("\(viewModel.userProfile.totalFocusMinutes) 分鐘")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Color.abyssInk)
                        }
                        Spacer()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已完約")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("\(completedCount) 場")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Color.abyssFocus)
                        }
                        Spacer()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("連續守護")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("\(viewModel.userProfile.streakDays) 天")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Color(hex: "#B45309"))
                        }
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.abyssBorder, lineWidth: 1))
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("historySummaryHeader")

                    ForEach(viewModel.userProfile.sessionHistory) { rec in
                        HStack {
                            Text(rec.completionStatus == "COMPLETED" ? "✅" : "⛔️")
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(rec.taskTitle) · \(rec.modeTitle)")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Color.abyssInk)
                                    .lineLimit(1)
                                Text("目標 \(rec.targetMinutes)m · 平均 \(Int(rec.averageFocusScore.rounded())) 分 · 抓包 \(rec.distractionCount) 次")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if rec.xpEarned > 0 {
                                Text("+\(rec.xpEarned) XP")
                                    .font(.caption.bold())
                                    .foregroundStyle(Color.abyssFocus)
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.abyssBorder, lineWidth: 1))
                        )
                    }
                }
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.abyssBackground)
            .navigationTitle("專注足跡紀錄")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showSessionHistory = false }
                        .fontWeight(.bold)
                }
            }
        }
    }

    private var advancedSettingsSheet: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    // 60-Year Companion Era & Local-First Open JSON Vault
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("十年紀元與可攜式備份")
                                .font(.subheadline.bold())
                                .foregroundStyle(Color.abyssInk)
                            Spacer()
                            Text(viewModel.userProfile.companionTenureLabel())
                                .font(.caption2.bold())
                                .foregroundStyle(Color.abyssFocus)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.abyssFocus.opacity(0.12))
                                .clipShape(Capsule())
                        }

                        Text("為這段專注人生命名當前章節；所有足跡與收藏皆採開放式 Local-First JSON 格式，可跨越設備與世代保存。")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            TextField("例如：初啟章 · 求學探索期", text: $lifeEraDraft)
                                .textFieldStyle(.plain)
                                .font(.subheadline)
                                .padding(10)
                                .background(Color.abyssBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .accessibilityIdentifier("lifeEraTextField")

                            Button("更新") {
                                viewModel.updateLifeEraTitle(lifeEraDraft)
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.abyssInk)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("saveLifeEraButton")
                        }

                        Button {
                            if let url = viewModel.exportMemoryCapsuleFileURL() {
                                showAdvancedSettings = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    exportedCapsuleFile = ExportedCapsuleFile(url: url)
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "archivebox.fill")
                                Text("匯出 60 年可攜式記憶膠囊 JSON")
                                    .font(.caption.bold())
                                Spacer()
                                Image(systemName: "square.and.arrow.up")
                                    .font(.caption.bold())
                            }
                            .foregroundStyle(Color.abyssFocus)
                            .padding(12)
                            .background(Color.abyssFocus.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settingsExportCapsuleButton")
                    }
                    .padding(18)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.abyssBorder, lineWidth: 1))
                    )

                    // Developer Diagnostics collapsed gracefully away from daily ritual
                    DisclosureGroup("開發者與感測連線診斷", isExpanded: $showDeveloperDiagnostics) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("靈動島即時動態：\(viewModel.liveActivityManager.liveActivityStatusText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("相機狀態：\(viewModel.arKitTracker.trackingModeLabel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("陀螺儀：\(viewModel.motionTracker.isMotionAvailable ? "就緒" : "無可用硬體")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Divider().background(Color.abyssBorder)
                            Toggle("同步遠端 FastAPI / 共學房伺服器", isOn: $viewModel.useRemoteBackend)
                                .font(.subheadline)
                                .tint(Color.abyssFocus)
                            TextField("https://api.abyssgaze.example", text: $viewModel.backendURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                                .font(.system(size: 13, design: .monospaced))
                                .padding(12)
                                .background(Color.abyssBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            if !viewModel.backendEndpointWarning.isEmpty {
                                Text(viewModel.backendEndpointWarning)
                                    .font(.caption2)
                                    .foregroundStyle(Color.abyssAlert)
                            }
                        }
                        .padding(.top, 10)
                    }
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(18)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.abyssBorder, lineWidth: 1))
                    )
                }
                .padding(20)
            }
            .background(Color.abyssBackground)
            .navigationTitle("長伴設定與記憶保存")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if lifeEraDraft.isEmpty {
                    lifeEraDraft = viewModel.userProfile.lifeEraTitle
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showAdvancedSettings = false }
                        .fontWeight(.bold)
                }
            }
        }
    }

    private var homeDefaultSpeech: String {
        if !homeEyeSpeech.isEmpty {
            return homeEyeSpeech
        }
        if viewModel.isDrowsyNow {
            return "超過 3 天沒看到你啦… 點我喚醒或立即開工 💤"
        }
        if homeBookMode {
            switch viewModel.userProfile.personalityTone {
            case .drillSergeant: return "教官正在預習戰術書，準備好就開始專注 📖"
            case .gentleMentor: return "安靜翻書陪你暖身中… 想開始時點下面就好 📖"
            case .tsundereSupervisor: return "別一直盯著人家看書啦… 要開始契約了沒 📖"
            }
        }
        switch viewModel.userProfile.personalityTone {
        case .drillSergeant: return "眼靈全神待命中！輕觸測試反應，或直接上戰場 ⚡"
        case .gentleMentor: return "歡迎回來 ✨ 點我可以互動，準備好隨時開始專注 💛"
        case .tsundereSupervisor: return "哼… 才不是在等你打開 App 呢，快決定要不要專注 👀"
        }
    }

    private func homeBookAccentColor(_ irisId: String) -> Color {
        switch irisId {
        case "cosmic_nebula": return Color(hex: "#4F46E5")
        case "mecha_gold": return Color(hex: "#D97706")
        default: return Color.abyssFocus
        }
    }

    private func speakTemporaryHomeMessage(_ message: String, duration: TimeInterval = 3.2) {
        let token = UUID()
        homeInteractionToken = token
        homeEyeSpeech = message
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard homeInteractionToken == token else { return }
            homeEyeSpeech = ""
        }
    }

    private func triggerHomeEyeInteraction(isStroke: Bool) {
        let token = UUID()
        homeInteractionToken = token
        if isStroke {
            homeEyePoked = false
            homeEyePetting = true
            homeEyeSpeech = "呼嚕…被溫柔摸摸頭好安心 💛"
            if viewModel.hapticsEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
        } else {
            homeEyePetting = false
            homeEyePoked = true
            homeEyeSpeech = viewModel.isDrowsyNow
                ? "哇！被叫醒了… 我們立下新契約吧 💛"
                : "呀！不要突然戳我啦 ❗"
            AbyssHapticsAndAudioEngine.shared.playTapSquishBoing(enabled: viewModel.hapticsEnabled)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.35) {
            guard homeInteractionToken == token else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) {
                homeEyePetting = false
                homeEyePoked = false
                homeEyeSpeech = ""
            }
        }
    }

    @ViewBuilder
    private var homeCompanionTabContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                // Hero Desk Diorama Stage — first thing user sees upon launch (Direction A)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("眼靈書桌 · \(viewModel.userProfile.lifeEraTitle)")
                                .font(.subheadline.bold())
                                .foregroundStyle(Color.abyssInk)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text("Lv.\(viewModel.userProfile.bondLevel) · \(viewModel.userProfile.xpProgressInLevel)/150 XP")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)

                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                        homeShowcaseTab = 1
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text("🎨 \(viewModel.userProfile.equippedIris.title)")
                                            .font(.system(size: 10, weight: .bold))
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 8, weight: .bold))
                                    }
                                    .foregroundStyle(Color.abyssFocus)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.abyssFocus.opacity(0.10))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("homeQuickIrisChip")
                            }
                        }

                        Spacer()

                        Button {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                                homeBookMode.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: homeBookMode ? "book.fill" : "eye.fill")
                                    .font(.caption2)
                                Text(homeBookMode ? "看書中" : "陪伴看")
                                    .font(.caption2.bold())
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(homeBookMode ? Color(hex: "#FEF3C7") : Color.abyssBackground)
                            .foregroundStyle(homeBookMode ? Color(hex: "#B45309") : Color.abyssInk)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("homeBookModeToggle")
                    }

                    TimelineView(.animation(minimumInterval: 0.055)) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate
                        let blinkWindow = t.truncatingRemainder(dividingBy: 5.4)
                        let naturalBlink = !homeEyePetting && !homeEyePoked && blinkWindow < 0.11

                        let linePhase = (t * 0.45).truncatingRemainder(dividingBy: 1.0)
                        let readYaw = linePhase < 0.80
                            ? (-15.0 + (linePhase / 0.80) * 30.0)
                            : (15.0 - ((linePhase - 0.80) / 0.20) * 30.0)
                        let readPitch = -28.0 + sin(t * 2.0) * 2.0

                        let ambientYaw = sin(t * 0.72) * 14.0
                        let ambientPitch = cos(t * 0.48) * 3.5

                        let cycle = t.truncatingRemainder(dividingBy: 3.2) / 3.2
                        let flipProgress = cycle > 0.45 ? min(1.0, (cycle - 0.45) / 0.55) : 0.0

                        let orbSize: CGFloat = homeBookMode ? 108 : 126

                        ZStack(alignment: .bottom) {
                            // Ambient warm sanctuary lantern radiance
                            RadialGradient(
                                colors: [Color(hex: "#FEF3C7").opacity(0.65), Color.clear],
                                center: .center,
                                startRadius: 10,
                                endRadius: 108
                            )
                            .frame(height: 164)
                            .allowsHitTesting(false)

                            // Upper Eyeball + Orbital Bond Progress Arc hitbox
                            ZStack {
                                AbyssOrbitalBondArc(
                                    progress: viewModel.userProfile.xpLevelFraction,
                                    size: orbSize + 34
                                )

                                AbyssEyeView(
                                    gazeState: .focused,
                                    yawDeg: homeBookMode ? readYaw : ambientYaw,
                                    pitchDeg: homeBookMode ? readPitch : ambientPitch,
                                    size: orbSize,
                                    isJoyful: false,
                                    isResting: false,
                                    isBlinking: naturalBlink,
                                    isDrowsy: viewModel.isDrowsyNow && !homeEyePoked && !homeEyePetting,
                                    irisStyleId: viewModel.userProfile.equippedIrisId,
                                    isPetting: homeEyePetting,
                                    isPoked: homeEyePoked,
                                    pokeDirection: 1.0,
                                    showGroundShadow: false,
                                    interactiveSquish: false
                                )
                                .offset(y: homeBookMode ? -14 : -4)
                                .accessibilityIdentifier("sanctuaryHeroOrb")
                            }
                            .frame(height: 150)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        if homeTouchStartTime == nil {
                                            homeTouchStartTime = Date()
                                            homeTouchDidDrag = false
                                        }
                                        let dist = hypot(value.translation.width, value.translation.height)
                                        if dist >= 12 {
                                            homeTouchDidDrag = true
                                            if !homeEyePetting {
                                                triggerHomeEyeInteraction(isStroke: true)
                                            }
                                        }
                                    }
                                    .onEnded { _ in
                                        if !homeTouchDidDrag {
                                            triggerHomeEyeInteraction(isStroke: false)
                                        }
                                        homeTouchStartTime = nil
                                        homeTouchDidDrag = false
                                    }
                            )
                            .padding(.bottom, 22)

                            // Tactile Wooden Desk Plank with interactive unlocked miniature collectibles
                            AbyssWoodenDeskMat(
                                equippedArtifacts: viewModel.userProfile.equippedDeskArtifacts,
                                compact: true,
                                onTapArtifact: { artifact in
                                    let memory = viewModel.deskArtifactMemorySpeech(for: artifact)
                                    speakTemporaryHomeMessage(memory, duration: 3.6)
                                },
                                onTapEmptyCoaster: {
                                    homeShowcaseTab = 0
                                    speakTemporaryHomeMessage("點擊下方「書桌物件」裡已解鎖的收藏，就能擺到右邊空席 📖", duration: 3.4)
                                }
                            )

                            if homeBookMode && !homeEyePetting && !homeEyePoked {
                                AbyssMiniOpenBook(
                                    width: orbSize * 0.94,
                                    accentColor: homeBookAccentColor(viewModel.userProfile.equippedIrisId),
                                    flipProgress: flipProgress
                                )
                                .offset(y: -12)
                                .allowsHitTesting(false)
                                .transition(.scale(scale: 0.75).combined(with: .opacity))
                            }
                        }
                        .frame(height: 172)
                        .frame(maxWidth: .infinity)
                    }

                    Text(homeDefaultSpeech)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(hex: "#57534E"))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Color.abyssBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .transaction { $0.animation = nil }
                        .accessibilityIdentifier("homeSpeechBubbleText")
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 24)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.abyssBorder, lineWidth: 1))
                )

                // Single crisp Action CTA leading into Track Choice (單人 / 多人)
                VStack(spacing: 8) {
                    Button {
                        focusSetupStep = .track
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedSetupTab = 1
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "timer")
                                .font(.headline)
                            Text(
                                viewModel.coFocusRoom.map { "開始專注 · 單人／共學 #\($0.roomCode)" }
                                    ?? "開始專注（選擇單人 / 多人）"
                            )
                                .font(.headline)
                            Spacer()
                            Image(systemName: "arrow.right")
                                .font(.subheadline.bold())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Color.abyssInk)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeStartFocusButton")
                }

                // Above-the-fold Dual Showcase Switcher: Desk Collectibles vs Iris Skins & Voice
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            homeShowcaseTab = 0
                        }
                    } label: {
                        Text("🪑 書桌物件 (\(viewModel.userProfile.unlockedArtifacts.count)/\(AbyssDeskArtifactKind.allCases.count))")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(homeShowcaseTab == 0 ? Color.abyssInk : Color.white)
                            .foregroundStyle(homeShowcaseTab == 0 ? .white : Color.abyssInk)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(homeShowcaseTab == 0 ? Color.abyssInk : Color.abyssBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeShowcaseTab_desk")

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            homeShowcaseTab = 1
                        }
                    } label: {
                        Text("👁️ 虹膜造型與性格")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(homeShowcaseTab == 1 ? Color.abyssInk : Color.white)
                            .foregroundStyle(homeShowcaseTab == 1 ? .white : Color.abyssInk)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(homeShowcaseTab == 1 ? Color.abyssInk : Color.abyssBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeShowcaseTab_iris")
                }

                if homeShowcaseTab == 0 {
                    // Direction A Collectible Desk Artifacts Cabinet with ? Mystery Discovery & Live Minute Progress
                    AbyssCollectiblesCabinetSection(
                        unlockedArtifacts: viewModel.userProfile.unlockedArtifacts,
                        equippedIds: viewModel.userProfile.equippedDeskArtifactIds,
                        totalFocusMinutes: viewModel.userProfile.totalFocusMinutes,
                        onTapUnlocked: { kind, record in
                            let status = viewModel.toggleDeskArtifactPlacement(kind)
                            let memory = viewModel.deskArtifactMemorySpeech(for: record)
                            speakTemporaryHomeMessage("\(status) — \(memory)", duration: 3.8)
                        },
                        onTapLocked: { kind in
                            let hint = viewModel.deskArtifactDiscoveryHint(for: kind)
                            speakTemporaryHomeMessage(hint, duration: 3.6)
                        }
                    )
                } else {
                    // Live Eye Skin & Personality Sanctuary — Now 1-Tap Accessible Above the Fold
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("進化虹膜圖鑑")
                                .font(.subheadline.bold())
                                .foregroundStyle(Color.abyssInk)
                            Spacer()
                            Text("目前累計 \(viewModel.userProfile.totalFocusMinutes)m")
                                .font(.caption2.bold().monospacedDigit())
                                .foregroundStyle(Color.abyssFocus)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.abyssFocus.opacity(0.12))
                                .clipShape(Capsule())
                        }

                        ForEach(AbyssIrisSkin.allCases) { skin in
                            let unlocked = viewModel.userProfile.unlockedIrisIds.contains(skin.rawValue)
                            let equipped = viewModel.userProfile.equippedIrisId == skin.rawValue
                            let ratio = skin.unlockProgressRatio(
                                totalFocusMinutes: viewModel.userProfile.totalFocusMinutes,
                                streakDays: viewModel.userProfile.streakDays
                            )
                            Button {
                                viewModel.selectIrisSkin(skin)
                            } label: {
                                HStack(spacing: 10) {
                                    AbyssEyeView(
                                        gazeState: .focused,
                                        yawDeg: 0,
                                        pitchDeg: 0,
                                        size: 36,
                                        irisStyleId: skin.rawValue,
                                        paused: true
                                    )
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(skin.title)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(Color.abyssInk)
                                        Text(unlocked ? "已解鎖" : skin.unlockProgressLabel(
                                            totalFocusMinutes: viewModel.userProfile.totalFocusMinutes,
                                            streakDays: viewModel.userProfile.streakDays
                                        ))
                                        .font(.caption2)
                                        .foregroundStyle(unlocked ? Color.abyssFocus : .secondary)
                                        if !unlocked {
                                            ProgressView(value: ratio, total: 1.0)
                                                .tint(Color.abyssFocus)
                                                .frame(height: 4)
                                        }
                                    }
                                    Spacer()
                                    Text(equipped ? "裝備中 ✓" : (unlocked ? "換裝" : "🔒 未解鎖"))
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(equipped ? Color.abyssInk : (unlocked ? Color.abyssFocus.opacity(0.15) : Color.abyssBackground))
                                        .foregroundStyle(equipped ? .white : (unlocked ? Color.abyssFocus : .secondary))
                                        .clipShape(Capsule())
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(equipped ? Color(hex: "#FFFDF8") : Color.white)
                                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(equipped ? Color.abyssFocus : Color.abyssBorder, lineWidth: 1.2))
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("irisCard_\(skin.rawValue)")
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("眼靈性格聲線")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.abyssInk)

                        HStack(spacing: 8) {
                            ForEach(AbyssPersonalityTone.allCases) { tone in
                                let selected = viewModel.userProfile.personalityId == tone.rawValue
                                Button {
                                    viewModel.selectPersonalityTone(tone)
                                } label: {
                                    Text(tone.title)
                                        .font(.caption.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(selected ? Color.abyssInk : Color.white)
                                        .foregroundStyle(selected ? .white : Color.abyssInk)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().strokeBorder(selected ? Color.abyssInk : Color.abyssBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("personalityBtn_\(tone.rawValue)")
                            }
                        }

                        let previewSpeech = AbyssDynamicCopy.speechBubble(
                            trigger: .appSwitch,
                            angerLevel: 2,
                            distractionCount: 1,
                            hourOfDay: 22,
                            personality: viewModel.userProfile.personalityTone
                        )
                        Text("語氣預覽：「\(previewSpeech)」")
                            .font(.caption)
                            .foregroundStyle(Color(hex: "#78716C"))
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.abyssBorder, lineWidth: 1))
                    }
                }

                // 60-Year Companion Local-First Memory Capsule Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("60 年長伴記憶膠囊 · \(viewModel.userProfile.companionTenureLabel())")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.abyssInk)
                        Spacer()
                        Button("編輯紀元") {
                            lifeEraDraft = viewModel.userProfile.lifeEraTitle
                            showAdvancedSettings = true
                        }
                        .font(.caption2.bold())
                        .foregroundStyle(Color.abyssFocus)
                        .buttonStyle(.plain)
                    }

                    Text("當前章節：【\(viewModel.userProfile.lifeEraTitle)】 · 累積 \(viewModel.userProfile.totalFocusMinutes) 分鐘 · \(viewModel.userProfile.unlockedArtifacts.count) 件桌面收藏")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        if let url = viewModel.exportMemoryCapsuleFileURL() {
                            exportedCapsuleFile = ExportedCapsuleFile(url: url)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "externaldrive.badge.timemachine")
                            Text("匯出開放式 JSON 記憶膠囊（Local-First）")
                                .font(.caption.bold())
                            Spacer()
                            Image(systemName: "square.and.arrow.up")
                                .font(.caption.bold())
                        }
                        .foregroundStyle(Color.abyssInk)
                        .padding(11)
                        .background(Color.abyssBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.abyssBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("exportMemoryCapsuleButton")
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.abyssBorder, lineWidth: 1))
                )
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func coFocusRoomLobbyContent(room: CoFocusRoomResponse) -> some View {
        let isMultiMemberGrid = room.members.count > 2
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(room.roomTitle) · #\(room.roomCode)")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)
                        .lineLimit(1)
                    Text(
                        "\(room.sessionStatus == "ACTIVE" ? "⚡ 同步進行中" : "⏳ 等待開跑") · 目標 \(room.targetMinutes)m · 席次 \(room.members.count)/8"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                if room.members.count < 8 {
                    Button("載入8人班底") {
                        viewModel.expandToEightPeerSquad()
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.abyssFocus.opacity(0.12))
                    .foregroundStyle(Color.abyssFocus)
                    .clipShape(Capsule())
                    .accessibilityIdentifier("expandEightSquadButton")
                }
                Text("🤝 \(room.allianceStreakDays) 天")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(hex: "#FEF3C7"))
                    .foregroundStyle(Color(hex: "#B45309"))
                    .clipShape(Capsule())
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.abyssBorder, lineWidth: 1))
            )

            if !viewModel.coFocusStatusBanner.isEmpty {
                Text(viewModel.coFocusStatusBanner)
                    .font(.caption2.bold())
                    .foregroundStyle(Color.abyssFocus)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color.white)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
            }

            if let invite = viewModel.pendingCoFocusSyncInvite {
                VStack(alignment: .leading, spacing: 8) {
                    Text("⚡ 房主 \(invite.hostDisplayName) 已啟動共學專注（\(invite.targetMinutes) 分鐘）")
                        .font(.caption.bold())
                        .foregroundStyle(Color.abyssInk)
                    Text("進入專注後將鎖定畫面與待機休眠；請確認是否加入本場同步契約。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("接受並開始專注") {
                            Task { await viewModel.acceptPendingCoFocusSyncInvite() }
                        }
                        .buttonStyle(.plain)
                        .font(.caption2.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.abyssInk)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .accessibilityIdentifier("acceptCoFocusSyncInviteButton")

                        Button("略過並離開") {
                            viewModel.declinePendingCoFocusSyncInvite()
                        }
                        .buttonStyle(.plain)
                        .font(.caption2.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.abyssAlert.opacity(0.12))
                        .foregroundStyle(Color.abyssAlert)
                        .clipShape(Capsule())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(hex: "#FEF3C7"))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.abyssFocus.opacity(0.45), lineWidth: 1))
                )
            }

            coFocusMembersStage(room: room, minGridHeight: 280)

            if !isMultiMemberGrid {
                Spacer(minLength: 0)
            }

            // Inline Mandatory FocusMode selector before syncing start
            HStack(spacing: 6) {
                Text("守護模式")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                ForEach(FocusMode.allCases) { mode in
                    let selected = viewModel.selectedMode == mode
                    Button(modeShortTitle(mode)) {
                        viewModel.selectedMode = mode
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.bold())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(selected ? Color.abyssInk : Color.abyssBackground)
                    .foregroundStyle(selected ? .white : Color.abyssInk)
                    .clipShape(Capsule())
                    .accessibilityIdentifier("coFocusQuickMode_\(mode.rawValue)")
                }
                Spacer()
                Button("進階") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        focusSetupStep = .mode
                    }
                }
                .buttonStyle(.plain)
                .font(.caption2.bold())
                .foregroundStyle(Color.abyssFocus)
                .accessibilityIdentifier("coFocusDetailedModeButton")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.abyssBorder, lineWidth: 1))
            )

            // Opt-in Camera Toggle ("預設關閉，自行開啟讓隊友透過方形視窗互看")
            Toggle(
                "開啟我的鏡頭讓盟友透過監控窗互看",
                isOn: Binding(
                    get: { viewModel.coFocusCameraEnabled },
                    set: { viewModel.setCoFocusCameraEnabled($0) }
                )
            )
            .font(.caption.bold())
            .tint(Color.abyssFocus)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.abyssBorder, lineWidth: 1))
            )
            .accessibilityIdentifier("coFocusCameraToggle")

            Toggle(
                "🌙 低壓無聲共學（StandBy 微光陪伴模式）",
                isOn: Binding(
                    get: { viewModel.silentCoFocusEnabled },
                    set: { next in
                        if next != viewModel.silentCoFocusEnabled {
                            viewModel.toggleSilentCoFocus()
                        }
                    }
                )
            )
            .font(.caption.bold())
            .tint(Color.abyssFocus)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.abyssBorder, lineWidth: 1))
            )
            .accessibilityIdentifier("coFocusSilentModeToggle")

            Button {
                Task { await viewModel.launchCoFocusContractSynced() }
            } label: {
                Text("🚀 立下契約 · 同步開始專注 (\(AbyssDialMath.formattedDurationTitle(room.targetMinutes)))")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.abyssInk)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("startCoFocusContractButton")

            HStack(spacing: 8) {
                Button(viewModel.coFocusSimulatedPeerDistracted ? "恢復隊友專注態" : "模擬隊友分心預覽") {
                    viewModel.toggleSimulatedPeerDistraction()
                }
                .buttonStyle(.plain)
                .font(.caption2.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.white)
                .foregroundStyle(Color.abyssInk)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))

                Button("離開自習室") {
                    viewModel.leaveCoFocusRoom()
                }
                .buttonStyle(.plain)
                .font(.caption2.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.abyssAlert.opacity(0.12))
                .foregroundStyle(Color.abyssAlert)
                .clipShape(Capsule())
            }
        }
    }

    private func modeShortTitle(_ mode: FocusMode) -> String {
        switch mode {
        case .deskLock: return "🔒 桌鎖"
        case .standGaze: return "📱 立架"
        case .handheld: return "📖 手持"
        }
    }

    @ViewBuilder
    private func coFocusMembersStage(room: CoFocusRoomResponse, minGridHeight: CGFloat) -> some View {
        let myMember = room.members.first(where: { $0.memberId == viewModel.myRoomMemberId }) ?? room.members.first
        let otherPeers = room.members.filter { $0.memberId != viewModel.myRoomMemberId }
        let orderedGridMembers: [PeerMemberState] = otherPeers + (myMember.map { [$0] } ?? [])

        if orderedGridMembers.count > 2 {
            // 3-Column Centered Grid (3 + 3 + 2): fills available height with large clear portals for all 8 members
            GeometryReader { gridGeo in
                let gridWidth = max(280, gridGeo.size.width)
                let gridHeight = max(minGridHeight, gridGeo.size.height)
                let colSpacing: CGFloat = 8
                let rowSpacing: CGFloat = 8
                let cardWidth = floor((gridWidth - colSpacing * 2) / 3.0)
                let rowHeight = floor((gridHeight - rowSpacing * 2) / 3.0)
                let portalSize = min(cardWidth * 0.68, max(54, rowHeight - 64))
                let rows: [[(offset: Int, member: PeerMemberState)]] = stride(from: 0, to: orderedGridMembers.count, by: 3).map { start in
                    let end = min(start + 3, orderedGridMembers.count)
                    return (start..<end).map { ($0, orderedGridMembers[$0]) }
                }

                VStack(spacing: rowSpacing) {
                    ForEach(0..<rows.count, id: \.self) { rowIdx in
                        HStack(spacing: colSpacing) {
                            ForEach(rows[rowIdx], id: \.member.memberId) { item in
                                coFocusGridMemberCard(
                                    member: item.member,
                                    index: item.offset,
                                    isFirstPeer: item.offset == 0 && item.member.memberId != viewModel.myRoomMemberId,
                                    cardWidth: cardWidth,
                                    cardHeight: rowHeight,
                                    portalSize: portalSize
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .frame(minHeight: minGridHeight, maxHeight: .infinity)
        } else {
            let peerMember = otherPeers.first
            HStack(alignment: .top, spacing: 12) {
                if let peer = peerMember {
                    let peerDistracted = peer.mood == "ANGRY"
                    VStack(spacing: 6) {
                        AbyssPupilPortalView(
                            size: 150,
                            cameraEnabled: peer.cameraEnabled,
                            remoteFrameBase64: peer.cameraFrameBase64,
                            irisStyleId: peer.equippedIrisId,
                            isDistracted: peerDistracted,
                            angerLevel: max(1, peer.angerLevel),
                            focusMode: peer.focusMode,
                            phaseOffset: 0.0,
                            cadence: 1.0,
                            hapticsEnabled: viewModel.hapticsEnabled
                        )

                        VStack(spacing: 2) {
                            Text(peer.displayName)
                                .font(.caption.bold())
                                .foregroundStyle(Color.abyssInk)
                                .lineLimit(1)
                            Text(
                                peerDistracted
                                    ? "💢 偷滑 \(peer.distractedSec)s · Lv.\(peer.angerLevel)"
                                    : (peer.cameraEnabled
                                        ? "👁️ 監視讀書 \(peer.focusScore)%"
                                        : (peer.focusMode == .handheld ? "📱 平板 \(peer.focusScore)%" : "📖 專注 \(peer.focusScore)%"))
                            )
                            .font(.caption2)
                            .foregroundStyle(peerDistracted ? Color.abyssAlert : .secondary)
                            .lineLimit(1)
                        }

                        HStack(spacing: 5) {
                            Button("隔空催促 ⚡") {
                                Task { await viewModel.nudgeTeammate(memberId: peer.memberId) }
                            }
                            .buttonStyle(.plain)
                            .font(.caption2.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(peerDistracted ? Color.abyssAlert : Color.abyssInk)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .accessibilityIdentifier("nudgePeerButton")

                            Button(peer.cheersCount > 0 ? "❤️\(peer.cheersCount)" : "+❤️") {
                                Task { await viewModel.cheerTeammate(memberId: peer.memberId) }
                            }
                            .buttonStyle(.plain)
                            .font(.caption2.bold())
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color(hex: "#FFF1F2"))
                            .foregroundStyle(Color(hex: "#BE123C"))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(Color(hex: "#FECDD3"), lineWidth: 1))
                            .accessibilityIdentifier("cheerPeerButton")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                    .padding(.horizontal, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20)
                                    .strokeBorder(peerDistracted ? Color.abyssAlert.opacity(0.45) : Color.abyssBorder, lineWidth: 1)
                            )
                    )
                }

                if let me = myMember {
                    VStack(spacing: 6) {
                        AbyssPupilPortalView(
                            size: 112,
                            cameraEnabled: viewModel.coFocusCameraEnabled,
                            localLiveImage: viewModel.arKitTracker.latestCoFocusThumbnailImage,
                            remoteFrameBase64: me.cameraFrameBase64,
                            irisStyleId: me.equippedIrisId,
                            isDistracted: me.mood == "ANGRY",
                            angerLevel: max(1, me.angerLevel),
                            focusMode: viewModel.selectedMode,
                            phaseOffset: 2.63,
                            cadence: 1.17,
                            hapticsEnabled: viewModel.hapticsEnabled,
                            headResonanceTiltDeg: viewModel.headResonanceTiltDeg
                        )
                        VStack(spacing: 2) {
                            Text("我 (自己)")
                                .font(.caption.bold())
                                .foregroundStyle(Color.abyssInk)
                                .lineLimit(1)
                            Text(
                                viewModel.coFocusCameraEnabled
                                    ? "📷 鏡頭互看中"
                                    : (viewModel.selectedMode == .handheld ? "📱 眼靈看平板中" : "📖 眼靈自己看書中")
                            )
                                .font(.caption2)
                                .foregroundStyle(viewModel.coFocusCameraEnabled ? Color.abyssFocus : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        if me.cheersCount > 0 {
                            Text("❤️ 獲讚 \(me.cheersCount)")
                                .font(.caption2.bold())
                                .foregroundStyle(Color(hex: "#BE123C"))
                        }
                    }
                    .frame(width: 136)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                    .padding(.horizontal, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.abyssBorder, lineWidth: 1))
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func coFocusGridMemberCard(
        member: PeerMemberState,
        index: Int,
        isFirstPeer: Bool,
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        portalSize: CGFloat
    ) -> some View {
        let isMe = member.memberId == viewModel.myRoomMemberId
        let effectiveCamera = isMe ? viewModel.coFocusCameraEnabled : member.cameraEnabled
        let memberDistracted = member.mood == "ANGRY"
        let resolvedMode = isMe ? viewModel.selectedMode : member.focusMode

        VStack(spacing: 4) {
            AbyssPupilPortalView(
                size: portalSize,
                cameraEnabled: effectiveCamera,
                localLiveImage: isMe ? viewModel.arKitTracker.latestCoFocusThumbnailImage : nil,
                remoteFrameBase64: member.cameraFrameBase64,
                irisStyleId: member.equippedIrisId,
                isDistracted: memberDistracted,
                angerLevel: max(1, member.angerLevel),
                focusMode: resolvedMode,
                phaseOffset: Double(index) * 0.95,
                cadence: 0.96 + Double(index) * 0.05,
                hapticsEnabled: viewModel.hapticsEnabled,
                headResonanceTiltDeg: isMe ? viewModel.headResonanceTiltDeg : 0.0
            )

            Text(isMe ? "我 (自己)" : member.displayName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.abyssInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(
                isMe
                    ? (effectiveCamera
                        ? "📷 鏡頭互看中"
                        : (resolvedMode == .handheld ? "📱 眼靈看平板中" : "📖 眼靈自己看書中"))
                    : (memberDistracted
                        ? "💢 \(member.distractedSec)s · Lv.\(member.angerLevel)"
                        : (effectiveCamera
                            ? "👁️ 監視 \(member.focusScore)%"
                            : (resolvedMode == .handheld ? "📱 平板 \(member.focusScore)%" : "📖 專注 \(member.focusScore)%")))
            )
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(
                memberDistracted
                    ? Color.abyssAlert
                    : (isMe && effectiveCamera ? Color.abyssFocus : .secondary)
            )
            .lineLimit(1)
            .minimumScaleFactor(0.65)

            if isMe {
                Text(member.cheersCount > 0 ? "❤️ 獲讚 \(member.cheersCount)" : "👁️ 守護中")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(member.cheersCount > 0 ? Color(hex: "#BE123C") : Color.abyssFocus)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.abyssBackground)
                    .clipShape(Capsule())
            } else {
                HStack(spacing: 5) {
                    Button("催促⚡") {
                        Task { await viewModel.nudgeTeammate(memberId: member.memberId) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(memberDistracted ? Color.abyssAlert : Color.abyssInk)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .accessibilityIdentifier(isFirstPeer ? "nudgePeerButton" : "nudgePeerButton_\(member.memberId)")

                    Button("❤️\(member.cheersCount)") {
                        Task { await viewModel.cheerTeammate(memberId: member.memberId) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: "#FFF1F2"))
                    .foregroundStyle(Color(hex: "#BE123C"))
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color(hex: "#FECDD3"), lineWidth: 1))
                    .accessibilityIdentifier(isFirstPeer ? "cheerPeerButton" : "cheerPeerButton_\(member.memberId)")
                }
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(
                            memberDistracted ? Color.abyssAlert.opacity(0.60) : Color.abyssBorder,
                            lineWidth: memberDistracted ? 1.5 : 1
                        )
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coFocusMemberCard_\(member.memberId)")
    }

    private var calibratingScreen: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            ZStack {
                Color.abyssBackground.ignoresSafeArea()
                VStack(spacing: 12) {
                    AbyssEyeView(
                        gazeState: .focused,
                        yawDeg: 0,
                        pitchDeg: 0,
                        size: isLandscape ? 164 : 210,
                        irisStyleId: viewModel.userProfile.equippedIrisId,
                        paused: true
                    )
                    Text("瞬間校正完成...")
                        .font(.headline)
                        .foregroundStyle(Color.abyssInk)
                }
            }
            .onAppear { syncWindowInterfaceOrientation() }
            .onChange(of: geo.size) { _, _ in syncWindowInterfaceOrientation() }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                syncWindowInterfaceOrientation()
            }
        }
        .statusBarHidden(true)
    }

    private var fullscreenFocusScreen: some View {
        let requiredSec = viewModel.activeRequiredUnlockSeconds
        let progress = requiredSec > 0
            ? min(1.0, viewModel.sustainedUnlockSeconds / requiredSec)
            : 0.0
        let ringColor: Color = viewModel.coolingAngerLevel >= 3
            ? Color.abyssAlert
            : (viewModel.coolingAngerLevel == 2 ? Color.orange : Color.abyssFocus)
        let trembleIntensity: Double = viewModel.isShieldLocked
            ? max(0.18, Double(viewModel.coolingAngerLevel) / 4.0 * (1.0 - progress * 0.65))
            : 0.0
        let cleanTask = viewModel.taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let contractLabel = cleanTask.isEmpty ? "\(viewModel.targetMinutes)m 深淵契約" : cleanTask

        return GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let showingCoFocusGrid = viewModel.isCoFocusActiveSession
                && !viewModel.isShieldLocked
                && viewModel.coFocusActiveDisplay == .grid
            let useOledStandByDock = isLandscape && !showingCoFocusGrid
            let calmRingSize: CGFloat = isLandscape
                ? min(252, max(186, geo.size.height * 0.66))
                : 266
            let lockRingSize: CGFloat = isLandscape
                ? min(266, max(196, geo.size.height * 0.70))
                : 280
            let eyeSize: CGFloat = isLandscape ? (calmRingSize * 0.80).rounded() : 224

            ZStack {
                if viewModel.isOledSleep && !viewModel.isShieldLocked && !viewModel.isForgivenessActive {
                    Color.black.ignoresSafeArea()
                    if viewModel.isHoldingToExit && viewModel.holdToExitProgress >= 0.12 {
                        exitProgressOverlay(isDark: true, isLandscape: isLandscape)
                    }
                } else {
                    (useOledStandByDock
                     ? Color(hex: "#050505")
                     : (viewModel.isShieldLocked
                        ? Color(hex: "#FEE2E2")
                        : (viewModel.isForgivenessActive ? Color(hex: "#FEF3C7").opacity(0.65) : Color.abyssBackground)))
                        .ignoresSafeArea()

                    if showingCoFocusGrid, let room = viewModel.coFocusRoom {
                        activeCoFocusGridScreen(
                            room: room,
                            contractLabel: contractLabel,
                            isLandscape: isLandscape
                        )
                    } else if isLandscape {
                        contextualStandByDockCockpit(
                            geoSize: geo.size,
                            contractLabel: contractLabel,
                            requiredSec: requiredSec,
                            progress: progress,
                            trembleIntensity: trembleIntensity
                        )
                    } else {
                        VStack(spacing: 14) {
                            focusTimerBadgeIfCalm(contractLabel: contractLabel, isLandscape: false)
                                .padding(.top, 12)

                            Spacer()

                            focusOrbStage(
                                lockRingSize: lockRingSize,
                                calmRingSize: calmRingSize,
                                eyeSize: eyeSize,
                                progress: progress,
                                ringColor: ringColor,
                                trembleIntensity: trembleIntensity
                            )

                            focusMoodAndStatusSection(
                                requiredSec: requiredSec,
                                isLandscape: false
                            )

                            Spacer()

                            focusInteractiveControlsSection(isLandscape: false)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onAppear { syncWindowInterfaceOrientation() }
            .onChange(of: geo.size) { _, _ in syncWindowInterfaceOrientation() }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                syncWindowInterfaceOrientation()
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if focusTouchStartTime == nil {
                            focusTouchStartTime = Date()
                            focusTouchDidDrag = false
                        }
                        let dragFromStart = hypot(value.translation.width, value.translation.height)
                        if viewModel.isShieldLocked {
                            if dragFromStart >= 12 {
                                focusTouchDidDrag = true
                            }
                            if viewModel.processPetTouchSample(location: value.location) {
                                focusTouchDidDrag = true
                                viewModel.cancelExitHold()
                            } else if !viewModel.isPettingWithinGrace() {
                                if dragFromStart >= 10 {
                                    viewModel.markStationaryPressWarning()
                                } else {
                                    viewModel.beginExitHold()
                                }
                            }
                        } else {
                            if dragFromStart >= 12 {
                                focusTouchDidDrag = true
                                viewModel.cancelExitHold()
                                viewModel.processPetTouchSample(location: value.location)
                            } else {
                                viewModel.beginExitHold()
                            }
                        }
                    }
                    .onEnded { value in
                        let elapsed = focusTouchStartTime.map { Date().timeIntervalSince($0) } ?? 1.0
                        let dragFromStart = hypot(value.translation.width, value.translation.height)
                        let isQuickPoke = !focusTouchDidDrag && dragFromStart < 12 && elapsed < 0.38
                        focusTouchStartTime = nil
                        focusTouchDidDrag = false
                        viewModel.cancelExitHold()
                        viewModel.endEyeballPet()
                        if isQuickPoke {
                            viewModel.triggerEyePoke(at: value.location, stageSize: geo.size)
                        }
                    },
                including: (showingCoFocusGrid || isLandscape) ? .none : .all
            )
        }
        .statusBarHidden(true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fullscreenFocusStage")
    }

    @ViewBuilder
    private func activeCoFocusGridScreen(
        room: CoFocusRoomResponse,
        contractLabel: String,
        isLandscape: Bool
    ) -> some View {
        VStack(spacing: isLandscape ? 6 : 8) {
            // Top synced countdown & grid/eye view switcher
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(contractLabel) · 剩餘 \(formatClock(viewModel.contractRemainingSeconds))")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.abyssInk)
                        .lineLimit(1)
                        .accessibilityIdentifier("contractTimerPill")
                    Text("#\(room.roomCode) · \(viewModel.selectedMode.title) · \(room.members.count)/8 人共學中")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                coFocusDisplaySwitcherPill
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.95))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.abyssBorder, lineWidth: 1))
            )

            if viewModel.isBlinkResting {
                HStack(spacing: 8) {
                    Text("合眼護眼歇息中 · \(viewModel.blinkRestRemainingSec)s")
                        .font(.caption2.bold())
                    Button("提前睜眼回歸") { viewModel.endBlinkBreak() }
                        .font(.caption2.bold())
                        .foregroundStyle(Color.abyssFocus)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.white)
                .clipShape(Capsule())
            } else if viewModel.isForgivenessActive {
                HStack(spacing: 8) {
                    Text("🎟️ 豁免暫離中 · \(viewModel.forgivenessRemainingSec)s")
                        .font(.caption2.bold())
                        .foregroundStyle(Color(hex: "#B45309"))
                    Button("恢復守護") { viewModel.endForgivenessPass() }
                        .font(.caption2.bold())
                        .foregroundStyle(Color.abyssInk)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color(hex: "#FEF3C7"))
                .clipShape(Capsule())
            } else if !viewModel.coFocusStatusBanner.isEmpty {
                Text(viewModel.coFocusStatusBanner)
                    .font(.caption2.bold())
                    .foregroundStyle(Color.abyssFocus)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color.white)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
            }

            coFocusMembersStage(room: room, minGridHeight: isLandscape ? 190 : 320)

            if room.members.count <= 2 {
                Spacer(minLength: 0)
            }

            Toggle(
                "開啟我的鏡頭讓盟友透過監控窗互看",
                isOn: Binding(
                    get: { viewModel.coFocusCameraEnabled },
                    set: { viewModel.setCoFocusCameraEnabled($0) }
                )
            )
            .font(.caption2.bold())
            .tint(Color.abyssFocus)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white.opacity(0.95))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.abyssBorder, lineWidth: 1))
            )
            .accessibilityIdentifier("coFocusCameraToggle")

            HStack(spacing: 8) {
                if viewModel.canUseBlinkBreak {
                    Button("👁️ 合眼歇 60s") {
                        viewModel.startBlinkBreak()
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.bold())
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.white)
                    .foregroundStyle(Color.abyssFocus)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                } else if viewModel.canUseForgivenessPass {
                    Button("🎟️ 豁免暫離 (剩\(viewModel.userProfile.weeklyForgivenessPasses))") {
                        viewModel.activateForgivenessPass()
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.bold())
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.white)
                    .foregroundStyle(Color.abyssInk)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }

                Spacer(minLength: 4)

                Text(
                    viewModel.isHoldingToExit
                        ? "繼續按住退出中 \(Int((viewModel.holdToExitProgress * 100).rounded()))%"
                        : "按住 2.5s 退出共學"
                )
                .font(.caption2.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(viewModel.isHoldingToExit ? Color.abyssAlert : Color.white.opacity(0.92))
                .foregroundStyle(viewModel.isHoldingToExit ? .white : Color.abyssAlert)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(Color.abyssAlert.opacity(0.35), lineWidth: 1))
                .accessibilityIdentifier("coFocusExitHoldPill")
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in viewModel.beginExitHold() }
                        .onEnded { _ in viewModel.cancelExitHold() }
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isLandscape ? 8 : 10)
    }

    @ViewBuilder
    private var coFocusDisplaySwitcherPill: some View {
        let memberCount = viewModel.coFocusRoom?.members.count ?? 2
        HStack(spacing: 3) {
            Button("👥 \(memberCount)人") {
                viewModel.coFocusActiveDisplay = .grid
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(viewModel.coFocusActiveDisplay == .grid ? Color.abyssInk : Color.clear)
            .foregroundStyle(viewModel.coFocusActiveDisplay == .grid ? .white : Color(hex: "#78716C"))
            .clipShape(Capsule())
            .accessibilityIdentifier("coFocusDisplayMode_grid")

            Button("👁️ 眼靈") {
                viewModel.coFocusActiveDisplay = .eye
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(viewModel.coFocusActiveDisplay == .eye ? Color.abyssInk : Color.clear)
            .foregroundStyle(viewModel.coFocusActiveDisplay == .eye ? .white : Color(hex: "#78716C"))
            .clipShape(Capsule())
            .accessibilityIdentifier("coFocusDisplayMode_eye")
        }
        .padding(2)
        .background(Color.abyssBackground)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
    }

    private var cockpitMoodTitle: String {
        if viewModel.isJoyful { return "達成歡呼" }
        if viewModel.isBlinkResting { return "合眼歇息" }
        if viewModel.isForgivenessActive { return "暫離保護" }
        if viewModel.gazeState == .distracted || viewModel.isShieldLocked { return "輕撫歸位" }
        if viewModel.isPettingEye { return "溫柔安撫中" }
        if viewModel.isEyePoked { return "嚇一跳" }
        return "專注中"
    }

    @ViewBuilder
    private func contextualStandByDockCockpit(
        geoSize: CGSize,
        contractLabel: String,
        requiredSec: Double,
        progress: Double,
        trembleIntensity: Double
    ) -> some View {
        let horizontalPad: CGFloat = 16
        let verticalPad: CGFloat = 10
        let availW = max(500, geoSize.width - horizontalPad * 2)
        let availH = max(280, geoSize.height - verticalPad * 2)
        let leftCardW = min(availH * 0.98, availW * 0.44)

        HStack(spacing: 14) {
            standByLeftPureEyeCard(
                cardSize: CGSize(width: leftCardW, height: availH),
                progress: progress,
                trembleIntensity: trembleIntensity
            )

            standByRightTelemetryDockCard(
                contractLabel: contractLabel,
                requiredSec: requiredSec
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, horizontalPad)
        .padding(.vertical, verticalPad)
    }

    @ViewBuilder
    private func standByLeftPureEyeCard(
        cardSize: CGSize,
        progress: Double,
        trembleIntensity: Double
    ) -> some View {
        let minDim = min(cardSize.width, cardSize.height)
        let showBookInDock = !viewModel.isShieldLocked
            && !viewModel.isBlinkResting
            && !viewModel.isEyePoked
            && !viewModel.isPettingEye
            && !viewModel.isJoyful
        let eyeSize = (minDim * (showBookInDock ? 0.54 : 0.62)).rounded()
        let ringSize = eyeSize + 36
        let bookAmber = Color(hex: "#F59E0B")
        let cardBorderColor: Color = viewModel.isShieldLocked
            ? Color.abyssAlert.opacity(0.45)
            : (viewModel.isStandByTouchGuardLocked ? bookAmber.opacity(0.28) : Color.white.opacity(0.10))

        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(viewModel.isShieldLocked ? Color(hex: "#160909") : Color(hex: "#0A0A09"))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(cardBorderColor, lineWidth: 1.2)
                )

            if showBookInDock {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                bookAmber.opacity(0.24),
                                Color(hex: "#D97706").opacity(0.08),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: minDim * 0.52
                        )
                    )
                    .frame(width: minDim * 0.94, height: minDim * 0.94)
                    .offset(y: minDim * 0.10)
            } else if viewModel.isShieldLocked {
                Circle()
                    .stroke(Color.abyssAlert.opacity(0.22), lineWidth: 5)
                    .frame(width: ringSize, height: ringSize)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color(hex: "#F59E0B"), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: ringSize, height: ringSize)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: progress)
            }

            AbyssEyeView(
                gazeState: viewModel.gazeState,
                yawDeg: viewModel.yawDeg,
                pitchDeg: showBookInDock && abs(viewModel.pitchDeg) < 2 ? -14.0 : viewModel.pitchDeg,
                size: eyeSize,
                isJoyful: viewModel.isJoyful,
                isResting: viewModel.isBlinkResting,
                isBlinking: viewModel.isNaturalBlinking,
                irisStyleId: viewModel.userProfile.equippedIrisId,
                angerLevel: viewModel.coolingAngerLevel,
                isPetting: viewModel.isPettingEye,
                isPoked: viewModel.isEyePoked,
                pokeDirection: viewModel.eyePokeDirection,
                headResonanceTiltDeg: viewModel.headResonanceTiltDeg,
                trembleIntensity: trembleIntensity,
                showGroundShadow: false
            )
            .offset(y: showBookInDock ? -minDim * 0.11 : 0)

            if showBookInDock {
                ZStack {
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: "#FDE68A").opacity(0.48), bookAmber.opacity(0.16), Color.clear],
                                center: .center,
                                startRadius: 4,
                                endRadius: eyeSize * 0.68
                            )
                        )
                        .frame(width: eyeSize * 1.18, height: eyeSize * 0.56)
                        .offset(y: -eyeSize * 0.08)

                    AbyssMiniOpenBook(
                        width: eyeSize * 0.78,
                        accentColor: bookAmber,
                        flipProgress: 0.18
                    )
                }
                .offset(y: eyeSize * 0.56)
                .allowsHitTesting(false)
            }

            if viewModel.isShieldLocked && !viewModel.isPettingEye {
                let guideScale = max(0.68, eyeSize / 224.0)
                PettingGuideDemoView(emphasized: viewModel.requiresPettingToUnlock)
                    .scaleEffect(guideScale)
                    .offset(x: -22 * guideScale, y: -74 * guideScale)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("StandBy 純淨眼靈互動區")
        .accessibilityIdentifier("standByLeftEyeCard")
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if focusTouchStartTime == nil {
                        focusTouchStartTime = Date()
                        focusTouchDidDrag = false
                    }
                    let dragFromStart = hypot(value.translation.width, value.translation.height)
                    if dragFromStart >= 12 {
                        focusTouchDidDrag = true
                        viewModel.processPetTouchSample(location: value.location)
                    } else if viewModel.isShieldLocked {
                        if viewModel.processPetTouchSample(location: value.location) {
                            focusTouchDidDrag = true
                        } else if !viewModel.isPettingWithinGrace() && dragFromStart >= 10 {
                            viewModel.markStationaryPressWarning()
                        }
                    }
                }
                .onEnded { value in
                    let elapsed = focusTouchStartTime.map { Date().timeIntervalSince($0) } ?? 1.0
                    let dragFromStart = hypot(value.translation.width, value.translation.height)
                    let isQuickPoke = !focusTouchDidDrag && dragFromStart < 12 && elapsed < 0.38
                    focusTouchStartTime = nil
                    focusTouchDidDrag = false
                    viewModel.endEyeballPet()
                    if isQuickPoke {
                        viewModel.triggerEyePoke(at: value.location, stageSize: cardSize)
                    }
                }
        )
    }

    @ViewBuilder
    private func standByRightTelemetryDockCard(
        contractLabel: String,
        requiredSec: Double
    ) -> some View {
        let amber = Color(hex: "#F59E0B")
        let dotColor: Color = viewModel.isShieldLocked
            ? Color.abyssAlert
            : (viewModel.isBlinkResting ? Color(hex: "#94A3B8") : amber)

        VStack(alignment: .leading, spacing: 0) {
            // Row 1: Calm status + Silent Co-Focus Ambient Badge + Anti-Mistouch Moisture Lock
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: dotColor.opacity(0.65), radius: 4)
                    Text(cockpitMoodTitle)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(Color(hex: "#F5F2EB"))
                        .accessibilityIdentifier("fullscreenMoodTag")
                }

                Spacer(minLength: 4)

                Button {
                    if viewModel.effectiveSilentPeerCount > 0 {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            viewModel.isSilentCoFocusPeekExpanded.toggle()
                        }
                    } else {
                        viewModel.toggleSilentCoFocus()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("••")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(amber.opacity(viewModel.effectiveSilentPeerCount > 0 ? 0.95 : 0.45))
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(
                            viewModel.effectiveSilentPeerCount > 0
                                ? "\(viewModel.effectiveSilentPeerCount)人靜音共學"
                                : "靜音共學"
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(viewModel.effectiveSilentPeerCount > 0 ? Color(hex: "#E7E2D8") : Color.white.opacity(0.55))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(viewModel.effectiveSilentPeerCount > 0 ? 0.08 : 0.04))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("standBySilentCoFocusPill")

                if viewModel.isCoFocusActiveSession, let room = viewModel.coFocusRoom {
                    Button {
                        viewModel.coFocusActiveDisplay = .grid
                    } label: {
                        Text("👥 \(room.members.count)人")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.82))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("coFocusDisplayMode_grid")
                }

                standByTouchGuardShieldPill
            }

            if viewModel.isSilentCoFocusPeekExpanded && viewModel.effectiveSilentPeerCount > 0 {
                Text(viewModel.silentCoFocusMemberSummary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: "#FCD34D").opacity(0.88))
                    .lineLimit(1)
                    .padding(.top, 6)
                    .accessibilityIdentifier("standBySilentCoFocusWhisper")
            }

            Spacer(minLength: 6)

            // Row 2: Hero Giant Countdown + Warm Amber Progress Bar + Contextual Whisper
            Text(formatClock(viewModel.contractRemainingSeconds))
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(hex: "#F7F4EE"))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .accessibilityIdentifier("contractTimerPill")

            GeometryReader { barGeo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(viewModel.isShieldLocked ? Color.abyssAlert : amber)
                        .frame(width: max(8, barGeo.size.width * CGFloat(viewModel.contractProgress)))
                        .animation(.linear(duration: 0.35), value: viewModel.contractProgress)
                }
            }
            .frame(height: 6)
            .padding(.top, 6)

            standByContextualSubtitleRow(contractLabel: contractLabel, requiredSec: requiredSec)
                .padding(.top, 10)

            Spacer(minLength: 8)

            // Row 3: Bottom Dual Safety Controls (歇 60s + 長按結束)
            standByBottomControlDock
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(viewModel.isShieldLocked ? Color(hex: "#150909") : Color(hex: "#0A0A09"))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            viewModel.isShieldLocked
                                ? Color.abyssAlert.opacity(0.35)
                                : Color.white.opacity(0.10),
                            lineWidth: 1.2
                        )
                )
        )
    }

    @ViewBuilder
    private func standByContextualSubtitleRow(contractLabel: String, requiredSec: Double) -> some View {
        if viewModel.isShieldLocked {
            HStack(spacing: 8) {
                Text(
                    viewModel.isPettingWithinGrace()
                        ? String(format: "安撫消氣中 %.1f / %.0f 秒 💛", viewModel.sustainedUnlockSeconds, requiredSec)
                        : String(format: "左右輕撫左側眼靈 %.0f 秒歸位 💛", requiredSec)
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(hex: "#FCA5A5"))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                if viewModel.canUseForgivenessPass {
                    Button {
                        viewModel.activateForgivenessPass()
                    } label: {
                        Text("豁免 90s")
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.12))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("useForgivenessPassButton")
                }
            }
        } else if !viewModel.calmInteractionMessage.isEmpty {
            Text(viewModel.calmInteractionMessage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(hex: "#FDE68A"))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("calmInteractionBubble")
        } else if viewModel.isBlinkResting {
            Text("合眼護眼歇息中 · \(viewModel.blinkRestRemainingSec)s（視線暫停監控）")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.75))
                .lineLimit(1)
        } else if viewModel.isForgivenessActive {
            Text("🎟️ 豁免暫離保護中 · 剩 \(viewModel.forgivenessRemainingSec)s")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: "#FCD34D"))
                .lineLimit(1)
        } else {
            Text("\(contractLabel) · 安心翻書中 📖")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Color(hex: "#E7E2D8").opacity(0.82))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var standByTouchGuardShieldPill: some View {
        let locked = viewModel.isStandByTouchGuardLocked
        let amber = Color(hex: "#F59E0B")
        ZStack {
            Capsule()
                .fill(locked ? amber.opacity(0.20) : Color.white.opacity(0.08))
                .overlay(
                    GeometryReader { g in
                        if touchGuardUnlockProgress > 0.02 {
                            Capsule()
                                .fill(amber.opacity(0.45))
                                .frame(width: g.size.width * touchGuardUnlockProgress)
                        }
                    }
                )
                .overlay(
                    Capsule()
                        .strokeBorder(locked ? amber.opacity(0.75) : Color.white.opacity(0.14), lineWidth: 1)
                )

            HStack(spacing: 3) {
                if locked {
                    Image(systemName: "drop.halffull")
                        .font(.system(size: 10.5, weight: .bold))
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                } else {
                    Image(systemName: "shield")
                        .font(.system(size: 11.5, weight: .semibold))
                }
            }
            .foregroundStyle(locked ? Color(hex: "#FBBF24") : Color.white.opacity(0.75))
            .padding(.horizontal, locked ? 9 : 8)
            .padding(.vertical, 5)
        }
        .fixedSize()
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(locked ? "防誤觸鎖定中，長按解除" : "開啟防誤觸／防潮鎖定")
        .accessibilityIdentifier("standByTouchGuardButton")
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !touchGuardDragActive {
                        touchGuardDragActive = true
                        touchGuardHoldCompletedThisDrag = false
                    }
                    guard locked, !touchGuardHoldCompletedThisDrag, touchGuardUnlockTask == nil else { return }
                    touchGuardUnlockProgress = 0.05
                    touchGuardUnlockTask = Task { @MainActor in
                        let start = Date()
                        while !Task.isCancelled {
                            let pct = min(1.0, Date().timeIntervalSince(start) / 0.7)
                            touchGuardUnlockProgress = pct
                            if pct >= 1.0 {
                                touchGuardHoldCompletedThisDrag = true
                                touchGuardUnlockProgress = 0.0
                                touchGuardUnlockTask = nil
                                viewModel.toggleStandByTouchGuard(unlockHoldCompleted: true)
                                break
                            }
                            try? await Task.sleep(nanoseconds: 35_000_000)
                        }
                    }
                }
                .onEnded { _ in
                    let completedUnlock = touchGuardHoldCompletedThisDrag
                    let unfinished = touchGuardUnlockProgress < 1.0
                    touchGuardDragActive = false
                    touchGuardHoldCompletedThisDrag = false
                    touchGuardUnlockTask?.cancel()
                    touchGuardUnlockTask = nil
                    touchGuardUnlockProgress = 0.0
                    if completedUnlock {
                        return
                    }
                    if !viewModel.isStandByTouchGuardLocked {
                        viewModel.toggleStandByTouchGuard(unlockHoldCompleted: false)
                    } else if unfinished {
                        viewModel.toggleStandByTouchGuard(unlockHoldCompleted: false)
                    }
                }
        )
    }

    @ViewBuilder
    private var standByBottomControlDock: some View {
        let amber = Color(hex: "#F59E0B")
        let restLocked = viewModel.isStandByTouchGuardLocked && !viewModel.isBlinkResting
        let holdEndPct = viewModel.holdToExitProgress

        HStack(spacing: 10) {
            // Left: Rest 60s / Resume (guarded by 0.7s hold when Touch Guard Lock is ON)
            ZStack {
                Capsule()
                    .fill(viewModel.isBlinkResting ? Color.white.opacity(0.18) : Color.white.opacity(0.09))
                    .overlay(
                        GeometryReader { g in
                            if restHoldProgress > 0.02 {
                                Capsule()
                                    .fill(Color.white.opacity(0.22))
                                    .frame(width: g.size.width * restHoldProgress)
                            }
                        }
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    )

                Text(
                    viewModel.isBlinkResting
                        ? "回歸 \(viewModel.blinkRestRemainingSec)s"
                        : (restHoldProgress > 0.05 ? "按住歇息..." : "歇 60s")
                )
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(Color(hex: "#F5F2EB"))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(viewModel.isBlinkResting ? "提前回歸專注" : "合眼歇息 60 秒")
            .accessibilityIdentifier("standByRestButton")
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard restLocked, !restHoldCompletedThisDrag, restHoldTask == nil else { return }
                        restHoldProgress = 0.05
                        restHoldTask = Task { @MainActor in
                            let start = Date()
                            while !Task.isCancelled {
                                let pct = min(1.0, Date().timeIntervalSince(start) / 0.7)
                                restHoldProgress = pct
                                if pct >= 1.0 {
                                    restHoldCompletedThisDrag = true
                                    restHoldProgress = 0.0
                                    restHoldTask = nil
                                    if viewModel.canUseBlinkBreak {
                                        viewModel.startBlinkBreak()
                                    }
                                    break
                                }
                                try? await Task.sleep(nanoseconds: 35_000_000)
                            }
                        }
                    }
                    .onEnded { _ in
                        let alreadyStartedThisDrag = restHoldCompletedThisDrag
                        let hadHold = restHoldTask != nil
                        restHoldCompletedThisDrag = false
                        restHoldTask?.cancel()
                        restHoldTask = nil
                        restHoldProgress = 0.0
                        if alreadyStartedThisDrag {
                            return
                        }
                        if viewModel.isBlinkResting {
                            viewModel.endBlinkBreak()
                        } else if !restLocked {
                            if viewModel.canUseBlinkBreak {
                                viewModel.startBlinkBreak()
                            } else if viewModel.canUseForgivenessPass {
                                viewModel.activateForgivenessPass()
                            }
                        } else if hadHold {
                            viewModel.setCalmInteractionMessage("💧 防誤觸保護中 · 按住「歇 60s」0.7 秒啟動", duration: 2.0)
                        }
                    }
            )

            // Right: Moisture-Safe & Mistouch-Safe Continuous 2.5s Long-Press End
            ZStack {
                Capsule()
                    .fill(Color(hex: "#24190B"))
                    .overlay(
                        GeometryReader { g in
                            if holdEndPct > 0.02 {
                                Capsule()
                                    .fill(amber.opacity(0.45))
                                    .frame(width: g.size.width * holdEndPct)
                            }
                        }
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(amber.opacity(viewModel.isHoldingToExit ? 0.95 : 0.45), lineWidth: 1.1)
                    )

                Text(
                    viewModel.isHoldingToExit && holdEndPct >= 0.08
                        ? "按住結束 \(Int((holdEndPct * 100).rounded()))%"
                        : "長按結束"
                )
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(Color(hex: "#FBBF24"))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("長按 2.5 秒結束專注契約")
            .accessibilityIdentifier("standByLongPressEndButton")
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !viewModel.isHoldingToExit {
                            viewModel.beginExitHold()
                        }
                    }
                    .onEnded { _ in
                        let releasedEarly = viewModel.isHoldingToExit && viewModel.holdToExitProgress < 0.98
                        viewModel.cancelExitHold()
                        if releasedEarly {
                            viewModel.setCalmInteractionMessage("需長按「長按結束」2.5 秒才會中斷，防止誤觸", duration: 2.0)
                        }
                    }
            )
        }
    }

    @ViewBuilder
    private func focusTimerBadgeIfCalm(contractLabel: String, isLandscape: Bool) -> some View {
        if !viewModel.isShieldLocked {
            HStack(spacing: 8) {
                Text("\(contractLabel) · 剩餘 \(formatClock(viewModel.contractRemainingSeconds))")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.85))
                    .foregroundStyle(Color.abyssInk)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                    .accessibilityIdentifier("contractTimerPill")

                if viewModel.isCoFocusActiveSession {
                    coFocusDisplaySwitcherPill
                }
            }
        }
    }

    @ViewBuilder
    private func focusOrbStage(
        lockRingSize: CGFloat,
        calmRingSize: CGFloat,
        eyeSize: CGFloat,
        progress: Double,
        ringColor: Color,
        trembleIntensity: Double
    ) -> some View {
        ZStack {
            if viewModel.isShieldLocked {
                Circle()
                    .stroke(Color.abyssAlert.opacity(0.20), lineWidth: 7)
                    .frame(width: lockRingSize, height: lockRingSize)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .frame(width: lockRingSize, height: lockRingSize)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: progress)
            } else {
                Circle()
                    .stroke(Color.abyssBorder.opacity(0.7), lineWidth: 4)
                    .frame(width: calmRingSize, height: calmRingSize)

                Circle()
                    .trim(from: 0, to: viewModel.contractProgress)
                    .stroke(
                        viewModel.isBlinkResting ? Color.secondary.opacity(0.5) : Color.abyssFocus,
                        style: StrokeStyle(lineWidth: 4, lineCap: .round)
                    )
                    .frame(width: calmRingSize, height: calmRingSize)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.35), value: viewModel.contractProgress)
            }

            AbyssEyeView(
                gazeState: viewModel.gazeState,
                yawDeg: viewModel.yawDeg,
                pitchDeg: viewModel.pitchDeg,
                size: eyeSize,
                isJoyful: viewModel.isJoyful,
                isResting: viewModel.isBlinkResting,
                isBlinking: viewModel.isNaturalBlinking,
                irisStyleId: viewModel.userProfile.equippedIrisId,
                angerLevel: viewModel.coolingAngerLevel,
                isPetting: viewModel.isPettingEye,
                isPoked: viewModel.isEyePoked,
                pokeDirection: viewModel.eyePokeDirection,
                headResonanceTiltDeg: viewModel.headResonanceTiltDeg,
                trembleIntensity: trembleIntensity
            )

            if viewModel.isShieldLocked && !viewModel.isPettingEye {
                let guideScale = max(0.72, eyeSize / 224.0)
                PettingGuideDemoView(emphasized: viewModel.requiresPettingToUnlock)
                    .scaleEffect(guideScale)
                    .offset(x: -26 * guideScale, y: -88 * guideScale)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func focusMoodAndStatusSection(requiredSec: Double, isLandscape: Bool) -> some View {
        VStack(spacing: isLandscape ? 8 : 10) {
            Text(activeMoodTag)
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .foregroundStyle(
                    viewModel.isShieldLocked
                        ? Color(hex: "#991B1B")
                        : (viewModel.isEyePoked ? Color(hex: "#C2410C") : (viewModel.isPettingEye ? Color(hex: "#B45309") : Color.abyssInk))
                )
                .accessibilityIdentifier("fullscreenMoodTag")

            if viewModel.isShieldLocked {
                let needsPet = viewModel.requiresPettingToUnlock
                VStack(spacing: 6) {
                    Text(
                        needsPet
                            ? "懲罰 Lv.\(viewModel.peakAngerLevel) · 氣度 Lv.\(viewModel.coolingAngerLevel)（必須撫摸 \(Int(requiredSec)) 秒）"
                            : "懲罰 Lv.\(viewModel.peakAngerLevel) · 氣度 Lv.\(viewModel.coolingAngerLevel)（解鎖需 \(Int(requiredSec)) 秒）"
                    )
                        .font(.caption2.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Color.abyssAlert.opacity(0.14))
                        .foregroundStyle(Color(hex: "#991B1B"))
                        .clipShape(Capsule())

                    Text(!viewModel.calmInteractionMessage.isEmpty ? viewModel.calmInteractionMessage : viewModel.dynamicIslandSpeech)
                        .font(.caption.bold())
                        .foregroundStyle(Color.abyssAlert)
                        .multilineTextAlignment(.center)
                    Text(
                        viewModel.isStationaryPressDuringPet
                            ? "不能只按著不動！請照上方示範左右來回滑動撫摸眼球"
                            : viewModel.isPettingWithinGrace()
                            ? String(format: "滑動撫摸消氣中... %.1f / %.0f 秒", viewModel.sustainedUnlockSeconds, requiredSec)
                            : needsPet
                            ? String(format: "氣度達 Lv.3 以上緊盯無效！請照示範左右滑動 %.0f 秒消氣", requiredSec)
                            : viewModel.sustainedUnlockSeconds > 0
                            ? String(format: "正在消氣 %.1f / %.0f 秒（緊盯或左右滑動摸摸眼球）", viewModel.sustainedUnlockSeconds, requiredSec)
                            : String(format: "請緊盯螢幕或照示範左右滑動撫摸滿 %.0f 秒消氣", requiredSec)
                    )
                    .font(.caption2)
                    .foregroundStyle(viewModel.isStationaryPressDuringPet ? AnyShapeStyle(Color.abyssAlert) : AnyShapeStyle(.secondary))
                    .multilineTextAlignment(.center)

                    if viewModel.canUseForgivenessPass {
                        Button {
                            viewModel.activateForgivenessPass()
                        } label: {
                            Text("有急事？用 1 張豁免券暫離 90s（本週剩 \(viewModel.userProfile.weeklyForgivenessPasses)）")
                                .font(.caption2.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.9))
                                .foregroundStyle(Color.abyssInk)
                                .clipShape(Capsule())
                                .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                        }
                        .padding(.top, 4)
                        .accessibilityIdentifier("useForgivenessPassButton")
                    }
                }
                .padding(.horizontal, isLandscape ? 8 : 28)
            } else if viewModel.isBlinkResting {
                VStack(spacing: 8) {
                    Text("合眼護眼歇息中 · \(viewModel.blinkRestRemainingSec)s（視線暫停監控）")
                        .font(.caption.bold())
                        .foregroundStyle(Color.abyssInk)
                    Button("提前睜眼回歸專注") {
                        viewModel.endBlinkBreak()
                    }
                    .font(.caption2.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.white)
                    .foregroundStyle(Color.abyssFocus)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }
            } else if viewModel.isForgivenessActive {
                VStack(spacing: 8) {
                    Text("🎟️ 豁免緊急暫離中 · 剩 \(viewModel.forgivenessRemainingSec)s（連勝受保護）")
                        .font(.caption.bold())
                        .foregroundStyle(Color(hex: "#B45309"))
                    Button("已處理完畢，恢復守護") {
                        viewModel.endForgivenessPass()
                    }
                    .font(.caption2.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.white)
                    .foregroundStyle(Color.abyssInk)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }
            } else if !viewModel.calmInteractionMessage.isEmpty {
                Text(viewModel.calmInteractionMessage)
                    .font(.caption.bold())
                    .foregroundStyle(viewModel.isEyePoked ? Color(hex: "#C2410C") : Color(hex: "#B45309"))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background((viewModel.isEyePoked ? Color(hex: "#FFEDD5") : Color(hex: "#FEF3C7")).opacity(0.92))
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                    .accessibilityIdentifier("calmInteractionBubble")
            } else if !viewModel.lastInterventionReason.isEmpty {
                Text(viewModel.lastInterventionReason)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.abyssWarn)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, isLandscape ? 8 : 28)
            }
        }
    }

    @ViewBuilder
    private func focusInteractiveControlsSection(isLandscape: Bool) -> some View {
        VStack(spacing: isLandscape ? 8 : 12) {
            if viewModel.canUseBlinkBreak {
                blinkSlideControl
            } else if viewModel.canUseForgivenessPass && !viewModel.isShieldLocked {
                Button {
                    viewModel.activateForgivenessPass()
                } label: {
                    Text("🎟️ 緊急暫離 90s（剩 \(viewModel.userProfile.weeklyForgivenessPasses) 張豁免券）")
                        .font(.caption2.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.85))
                        .foregroundStyle(Color.abyssInk.opacity(0.75))
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                }
                .accessibilityIdentifier("useForgivenessPassButton")
            }

            exitProgressOverlay(isDark: false, isLandscape: isLandscape)
        }
    }

    private var blinkSlideControl: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white)
                .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                .frame(width: 230, height: 42)

            Text("右滑合眼歇息 60s ›")
                .font(.caption.bold())
                .foregroundStyle(Color.abyssInk.opacity(0.75))
                .frame(width: 230, alignment: .center)

            Circle()
                .fill(Color.abyssFocus)
                .frame(width: 34, height: 34)
                .overlay(
                    Image(systemName: "eye.slash.fill")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                )
                .padding(.leading, 4)
                .offset(x: min(188, max(0, blinkSlideOffset)))
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            viewModel.cancelExitHold()
                            blinkSlideOffset = max(0, min(188, value.translation.width))
                        }
                        .onEnded { value in
                            if value.translation.width >= 56 {
                                viewModel.startBlinkBreak()
                            }
                            withAnimation(.spring(response: 0.25)) {
                                blinkSlideOffset = 0
                            }
                        }
                )
        }
        .accessibilityIdentifier("blinkBreakSlider")
    }

    private var victoryScreen: some View {
        let rec = viewModel.victoryRecord
        let avgInt = Int((rec?.averageFocusScore ?? viewModel.averageFocusScore).rounded())
        let distCount = rec?.distractionCount ?? viewModel.distractionCount
        let totalXp = (rec?.xpEarned ?? 0) + viewModel.victoryBonusXp
        let titleText = rec?.taskTitle ?? "深淵專注契約"
        let targetMins = rec?.targetMinutes ?? viewModel.targetMinutes

        return GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let victoryBody = VStack(spacing: 18) {
                Text("契約達成 · 完美守護 \(targetMins) 分鐘")
                    .font(.caption.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color(hex: "#FEF3C7"))
                    .foregroundStyle(Color(hex: "#B45309"))
                    .clipShape(Capsule())
                    .padding(.top, 20)
                    .accessibilityIdentifier("victoryBadge")

                if !isLandscape { Spacer() }

                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: "#FDE68A").opacity(0.45), Color.clear],
                                center: .center,
                                startRadius: 20,
                                endRadius: 155
                            )
                        )
                        .frame(width: isLandscape ? 230 : 300, height: isLandscape ? 230 : 300)

                    AbyssEyeView(
                        gazeState: .focused,
                        yawDeg: 0,
                        pitchDeg: 0,
                        size: isLandscape ? 168 : 206,
                        isJoyful: viewModel.victoryIsPetting,
                        irisStyleId: viewModel.userProfile.equippedIrisId,
                        isPetting: viewModel.victoryIsPetting,
                        interactiveSquish: true
                    )

                    PettingGuideDemoView(emphasized: false)
                        .offset(x: -26, y: isLandscape ? -68 : -86)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            viewModel.processVictoryPetTouchSample(location: value.location)
                        }
                        .onEnded { _ in
                            viewModel.endVictoryPet()
                        }
                )

                Text(viewModel.victoryPetBonusCount > 0
                     ? "摸頭嘉獎成功！親密獎勵 +\(viewModel.victoryBonusXp) XP (\(viewModel.victoryPetBonusCount)/5)"
                     : "左右滑動摸摸眼靈頭頂，給它滿滿嘉獎（最高 +25 XP）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(viewModel.victoryPetBonusCount > 0 ? Color(hex: "#B45309") : .secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                HStack(spacing: 8) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(Color.abyssFocus)
                    Text(viewModel.victoryReflectiveMemoryBanner())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.abyssInk)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.abyssFocus.opacity(0.28), lineWidth: 1))
                )
                .padding(.horizontal, 20)
                .accessibilityIdentifier("victoryReflectiveMemoryBanner")

                VStack(spacing: 12) {
                    HStack {
                        victoryMetricColumn(value: "\(avgInt)%", label: "專注度", accent: Color.abyssFocus)
                        Divider().frame(height: 36)
                        victoryMetricColumn(value: "\(distCount) 次", label: "破戒抓包", accent: Color.abyssInk)
                        Divider().frame(height: 36)
                        victoryMetricColumn(value: "+\(totalXp)", label: "眼靈 XP", accent: Color.abyssFocus)
                    }
                    Divider().background(Color.abyssBorder)
                    Text("\(titleText) · 連勝延續 \(viewModel.userProfile.streakDays) 天 🔥")
                        .font(.caption.bold())
                        .foregroundStyle(Color.abyssInk)
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 22)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.abyssBorder, lineWidth: 1))
                )
                .padding(.horizontal, 20)

                if !isLandscape { Spacer() }

                VStack(spacing: 10) {
                    Button {
                        shareVictoryCard(
                            title: titleText,
                            targetMinutes: targetMins,
                            avgFocusScore: avgInt,
                            distractionCount: distCount,
                            totalXp: totalXp
                        )
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text("分享深淵戰績圖卡")
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.abyssBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("shareVictoryCardButton")

                    Button {
                        viewModel.finishVictoryToSetup()
                    } label: {
                        Text("收下獎勵，回到契約大廳")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.abyssInk)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                    .accessibilityIdentifier("victoryDoneButton")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
            }

            ZStack {
                Color.abyssBackground.ignoresSafeArea()
                if isLandscape {
                    ScrollView(.vertical, showsIndicators: false) {
                        victoryBody
                    }
                } else {
                    victoryBody
                }
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let img = shareImageToPresent {
                ActivityShareSheet(activityItems: [img])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("victoryScreen")
    }

    @MainActor
    private func shareVictoryCard(
        title: String,
        targetMinutes: Int,
        avgFocusScore: Int,
        distractionCount: Int,
        totalXp: Int
    ) {
        let card = VStack(spacing: 14) {
            HStack {
                Text("ABYSSGAZE · CONTRACT SEALED")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.abyssFocus)
                Spacer()
                Text("🔥 \(viewModel.userProfile.streakDays) 天連勝")
                    .font(.caption2.bold())
                    .foregroundStyle(Color(hex: "#B45309"))
            }
            AbyssEyeView(
                gazeState: .focused,
                yawDeg: 0,
                pitchDeg: 0,
                size: 120,
                isJoyful: true,
                irisStyleId: viewModel.userProfile.equippedIrisId,
                paused: true
            )
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(Color.abyssInk)
            Text("\(targetMinutes) 分鐘守護成功 · 平均專注 \(avgFocusScore)% · 抓包 \(distractionCount) 次 · +\(totalXp) XP")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(width: 340)
        .background(Color.abyssBackground)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.abyssBorder, lineWidth: 2))

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        if let image = renderer.uiImage {
            shareImageToPresent = image
            showShareSheet = true
        }
    }

    private func victoryMetricColumn(value: String, label: String, accent: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .heavy, design: .monospaced))
                .foregroundStyle(accent)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func exitProgressOverlay(isDark: Bool, isLandscape: Bool = false) -> some View {
        let showHoldBar = viewModel.isHoldingToExit && viewModel.holdToExitProgress >= 0.12
        return VStack(spacing: 6) {
            if showHoldBar {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill((isDark ? Color.white : Color.abyssInk).opacity(0.18))
                        Capsule()
                            .fill(isDark ? Color.white : Color.abyssInk)
                            .frame(width: geo.size.width * viewModel.holdToExitProgress)
                    }
                }
                .frame(width: 180, height: 5)
            }

            Text(
                showHoldBar
                    ? String(format: "繼續按住以中斷契約 (%.1fs)", 2.5 * (1.0 - viewModel.holdToExitProgress))
                    : "長按螢幕任一處 2.5 秒中斷契約 · 輕戳/滑動摸摸眼靈"
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle((isDark ? Color.white : Color.abyssInk).opacity(0.45))
        }
        .padding(.bottom, isLandscape ? 6 : 26)
    }
}

private struct PettingGuideDemoView: View {
    let emphasized: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.03)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let u = 0.5 + 0.36 * sin(t * 3.2) // Smooth oscillation along Bezier curve [0.14 .. 0.86]
            let oneMinusU = 1.0 - u
            let bx = (oneMinusU * oneMinusU * 36.0) + (2.0 * oneMinusU * u * 100.0) + (u * u * 164.0) - 100.0
            let by = (oneMinusU * oneMinusU * 28.0) + (2.0 * oneMinusU * u * 72.0) + (u * u * 28.0) - 42.0
            // Rotate CCW 225 degrees (-225° in screen coordinates) around the graphic center
            let rad = -225.0 * .pi / 180.0
            let fingerX = bx * cos(rad) - by * sin(rad)
            let fingerY = bx * sin(rad) + by * cos(rad)

            ZStack {
                CurvedDoubleArrowGraphic()
                    .frame(width: 200, height: 84)
                    .rotationEffect(.degrees(-225))
                    .compositingGroup()
                    .opacity(emphasized ? 0.58 : 0.46)

                ZStack {
                    Circle()
                        .fill(Color.yellow.opacity(0.45))
                        .frame(width: 24, height: 24)
                        .offset(y: -6)
                    Image(systemName: "hand.point.up.left.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.40), radius: 4, y: 2)
                }
                .offset(x: CGFloat(fingerX), y: CGFloat(fingerY) + 8)
            }
            .frame(width: 200, height: 200)
        }
    }
}

private struct CurvedDoubleArrowGraphic: View {
    var body: some View {
        let tint = Color(hex: "#DC2626")
        ZStack {
            // Downward-curving thick arc
            Path { path in
                path.move(to: CGPoint(x: 36, y: 28))
                path.addQuadCurve(to: CGPoint(x: 164, y: 28), control: CGPoint(x: 100, y: 72))
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 12, lineCap: .butt))

            // Left-upward arrowhead
            Path { path in
                path.move(to: CGPoint(x: 19.5, y: 16.7))
                path.addLine(to: CGPoint(x: 46.1, y: 16.7))
                path.addLine(to: CGPoint(x: 29.1, y: 41.5))
                path.closeSubpath()
            }
            .fill(tint)

            // Right-upward arrowhead
            Path { path in
                path.move(to: CGPoint(x: 180.5, y: 16.7))
                path.addLine(to: CGPoint(x: 153.9, y: 16.7))
                path.addLine(to: CGPoint(x: 170.9, y: 41.5))
                path.closeSubpath()
            }
            .fill(tint)
        }
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct AbyssDurationWheelView: View {
    @Binding var minutes: Int
    let irisStyleId: String
    let isDrowsy: Bool
    let hapticsEnabled: Bool
    var compact: Bool = false

    @State private var isDragging: Bool = false
    @State private var dragPrevMinutes: Int? = nil
    @State private var dragEyeYaw: Double = 0
    @State private var dragEyePitch: Double = 0
    @State private var centerEyeSquished: Bool = false
    @State private var centerSquishToken: UUID = UUID()

    private var dialSize: CGFloat { compact ? 194 : 232 }
    private var ringDiameter: CGFloat { compact ? 166 : 200 }
    private var trackWidth: CGFloat { compact ? 25 : 30 }
    private var arcWidth: CGFloat { compact ? 20 : 24 }
    private var innerDiscDiameter: CGFloat { compact ? 146 : 174 }
    private var tickOffsetY: CGFloat { compact ? -66 : -78 }
    private var numberOffset: CGFloat { compact ? 54 : 61 }
    private var centerCoord: CGFloat { dialSize / 2 }
    private var ringRadius: CGFloat { ringDiameter / 2 }

    private var clockFormatter: DateFormatter {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = timeline.date
            let end = now.addingTimeInterval(TimeInterval(minutes * 60))
            let sameDay = Calendar.current.isDate(end, inSameDayAs: now)
            let progress = CGFloat(min(120, max(5, minutes))) / 120.0
            let knobAngleDeg = AbyssDialMath.angleDegrees(forMinutes: minutes)
            let knobRad = knobAngleDeg * .pi / 180.0
            let knobX = centerCoord + ringRadius * CGFloat(sin(knobRad))
            let knobY = centerCoord - ringRadius * CGFloat(cos(knobRad))

            VStack(spacing: compact ? 8 : 12) {
                // Start -> Target End clock columns (matching Apple Bedtime / Wake Up header)
                HStack(spacing: 12) {
                    VStack(spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "play.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.abyssFocus)
                            Text("開始")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                        }
                        Text(clockFormatter.string(from: now))
                            .font(.system(size: compact ? 19 : 21, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.abyssInk)
                        Text("現在")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "flag.checkered.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.abyssWarn)
                            Text("預計完成")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                        }
                        Text(clockFormatter.string(from: end))
                            .font(.system(size: compact ? 19 : 21, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.abyssInk)
                        Text(sameDay ? "今天" : "明天")
                            .font(.caption2)
                            .foregroundStyle(sameDay ? Color.secondary : Color.abyssFocus)
                    }
                    .frame(maxWidth: .infinity)
                }

                // Circular Apple-style Radial Dial + Center Living Eye
                ZStack {
                    // Warm clock face inner disc
                    Circle()
                        .fill(Color(hex: "#FAF7F2"))
                        .frame(width: innerDiscDiameter, height: innerDiscDiameter)

                    // 48 perimeter dial tick marks
                    ForEach(0..<48, id: \.self) { idx in
                        let isQuarter = idx % 12 == 0
                        let isFiveMin = idx % 2 == 0
                        Rectangle()
                            .fill(isQuarter ? Color.abyssInk.opacity(0.65) : Color.abyssInk.opacity(isFiveMin ? 0.28 : 0.14))
                            .frame(width: isQuarter ? 2.2 : 1.2, height: isQuarter ? 7 : 4)
                            .offset(y: tickOffsetY)
                            .rotationEffect(.degrees(Double(idx) * 7.5))
                    }

                    // Quarter numbers inside dial face (30 / 60 / 90 / 120)
                    dialNumberLabel("120", xOffset: 0, yOffset: -numberOffset)
                    dialNumberLabel("30", xOffset: numberOffset, yOffset: 0)
                    dialNumberLabel("60", xOffset: 0, yOffset: numberOffset)
                    dialNumberLabel("90", xOffset: -numberOffset, yOffset: 0)

                    // Outer dark ink track ring
                    Circle()
                        .stroke(Color(hex: "#231F1D"), lineWidth: trackWidth)
                        .frame(width: ringDiameter, height: ringDiameter)

                    // Active thick amber progress arc
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            AngularGradient(
                                colors: [Color(hex: "#D97706"), Color(hex: "#F59E0B"), Color(hex: "#EA580C")],
                                center: .center,
                                startAngle: .degrees(0),
                                endAngle: .degrees(max(10, knobAngleDeg))
                            ),
                            style: StrokeStyle(lineWidth: arcWidth, lineCap: .round)
                        )
                        .frame(width: ringDiameter, height: ringDiameter)
                        .rotationEffect(.degrees(-90))

                    // Tactile ridges etched along active amber arc
                    ForEach(0..<48, id: \.self) { idx in
                        let frac = CGFloat(idx) / 48.0
                        if frac > 0.02 && frac < progress - 0.02 {
                            Capsule()
                                .fill(Color(hex: "#78350F").opacity(0.28))
                                .frame(width: 2.0, height: compact ? 9 : 11)
                                .offset(y: -ringRadius)
                                .rotationEffect(.degrees(Double(idx) * 7.5))
                        }
                    }

                    // Live Living Eye peeking cleanly inside dial center
                    AbyssEyeView(
                        gazeState: .focused,
                        yawDeg: isDragging ? dragEyeYaw : 0,
                        pitchDeg: isDragging ? dragEyePitch : 0,
                        size: compact ? 50 : 72,
                        isJoyful: centerEyeSquished,
                        isDrowsy: isDrowsy,
                        irisStyleId: irisStyleId,
                        paused: isDragging
                    )

                    // Fixed 12 o'clock start marker
                    Image(systemName: "eye.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: "#231F1D"))
                        .frame(width: 22, height: 22)
                        .background(Color(hex: "#FEF3C7").opacity(0.95))
                        .clipShape(Circle())
                        .position(x: centerCoord, y: centerCoord - ringRadius)

                    // Interactive trailing handle thumb
                    ZStack {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 26, height: 26)
                            .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)
                        Image(systemName: "timer")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(Color(hex: "#B45309"))
                    }
                    .scaleEffect(isDragging ? 1.12 : 1.0)
                    .animation(.easeOut(duration: 0.12), value: isDragging)
                    .position(x: knobX, y: knobY)
                }
                .frame(width: dialSize, height: dialSize)
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let dx = value.location.x - centerCoord
                            let dy = value.location.y - centerCoord
                            let dist = hypot(dx, dy)
                            if dist < 38 && !isDragging {
                                if !centerEyeSquished {
                                    let token = UUID()
                                    centerSquishToken = token
                                    AbyssHapticsAndAudioEngine.shared.playTapSquishBoing(enabled: hapticsEnabled)
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.50)) {
                                        centerEyeSquished = true
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) {
                                        guard centerSquishToken == token else { return }
                                        withAnimation(.spring(response: 0.34, dampingFraction: 0.56)) {
                                            centerEyeSquished = false
                                        }
                                    }
                                }
                                return
                            }
                            guard dist >= 26 else { return }

                            isDragging = true
                            let deg = AbyssDialMath.clockwiseDegrees(dx: dx, dy: dy)
                            let rad = deg * .pi / 180.0
                            dragEyeYaw = sin(rad) * 18.0
                            dragEyePitch = -cos(rad) * 14.0

                            let nextMins = AbyssDialMath.snappedMinutes(
                                forClockwiseDegrees: deg,
                                previousMinutes: dragPrevMinutes ?? minutes,
                                clampCrossingBoundary: dragPrevMinutes != nil
                            )
                            dragPrevMinutes = nextMins
                            if nextMins != minutes {
                                minutes = nextMins
                                if hapticsEnabled {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                }
                            }
                        }
                        .onEnded { _ in
                            isDragging = false
                            dragPrevMinutes = nil
                            dragEyeYaw = 0
                            dragEyePitch = 0
                        }
                )
                .accessibilityIdentifier("durationWheelDial")

                VStack(spacing: 2) {
                    Text(AbyssDialMath.formattedDurationTitle(minutes))
                        .font(.system(size: compact ? 20 : 24, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.abyssInk)
                        .accessibilityIdentifier("selectedDurationReadout")
                    Text("拖曳橘色滑環調整專注時長（5～120 分鐘）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, compact ? 10 : 16)
            .background(
                RoundedRectangle(cornerRadius: 26)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Color.abyssBorder, lineWidth: 1))
            )
        }
    }

    private func dialNumberLabel(_ label: String, xOffset: CGFloat, yOffset: CGFloat) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(Color(hex: "#78716C"))
            .offset(x: xOffset, y: yOffset)
    }
}
