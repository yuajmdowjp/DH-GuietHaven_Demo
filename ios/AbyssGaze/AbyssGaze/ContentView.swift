import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = AbyssGazeViewModel()
    @State private var showAdvancedSettings = false

    private let readingAppOptions: [(id: String, name: String)] = [
        ("com.apple.iBooks", "Apple Books"),
        ("com.amazon.Lassen", "Kindle"),
        ("io.readwise.reader", "Readwise"),
        ("notion.id", "Notion"),
    ]

    private var activeMoodTag: String {
        if viewModel.isJoyful { return "[JOYFUL]" }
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
            }
        }
        .preferredColorScheme(.light)
        .onChange(of: scenePhase) { _, next in
            viewModel.handleScenePhaseChange(next)
        }
    }

    private var setupScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 6) {
                        AbyssEyeView(
                            gazeState: .focused,
                            yawDeg: 0,
                            pitchDeg: 0,
                            size: 128
                        )
                        Text("AbyssGaze")
                            .font(.title2.bold())
                            .foregroundStyle(Color.abyssInk)
                        Text("選擇專注模式，啟動後進入無按鍵全螢幕／極致省電監控")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if viewModel.totalFrames > 0 {
                        Text(String(format: "上次專注：平均 %.1f 分 · 生氣抓包 %d 次", viewModel.averageFocusScore, viewModel.distractionCount))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.abyssInk)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.white)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(Color.abyssBorder, lineWidth: 1))
                    }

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
                                            .foregroundStyle(selected ? Color.abyssFocus : .secondary)
                                            .clipShape(Capsule())
                                    }
                                    Text(mode.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(15)
                                .background(
                                    RoundedRectangle(cornerRadius: 20)
                                        .fill(selected ? Color(hex: "#FFFDF8") : Color.white)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 20)
                                                .strokeBorder(selected ? Color.abyssFocus : Color.abyssBorder, lineWidth: 1.5)
                                        )
                                )
                            }
                            .accessibilityIdentifier("modeCard_\(mode.rawValue)")
                        }
                    }

                    if viewModel.selectedMode == .handheld {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("允許使用的閱讀軟體白名單")
                                .font(.caption.bold())
                                .foregroundStyle(Color.abyssInk)
                            HStack(spacing: 8) {
                                ForEach(readingAppOptions, id: \.id) { item in
                                    let picked = viewModel.allowedReadingApps.contains(item.id)
                                    Button(item.name) {
                                        viewModel.toggleReadingApp(item.id)
                                    }
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(picked ? Color.abyssFocus.opacity(0.16) : Color.abyssBackground)
                                    .foregroundStyle(picked ? Color.abyssFocus : .secondary)
                                    .clipShape(Capsule())
                                }
                            }
                            Toggle("允許切換至閱讀軟體（YOLO 持續監控眼球）", isOn: $viewModel.allowSwitchForReading)
                                .font(.caption)
                                .tint(Color.abyssFocus)
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 18)
                                .fill(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.abyssBorder, lineWidth: 1))
                        )
                    }

                    Button {
                        Task { await viewModel.startFocusFlow() }
                    } label: {
                        Text("開始全螢幕專注模式")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.abyssInk)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                    .accessibilityIdentifier("sessionToggleButton")

                    Button {
                        showAdvancedSettings.toggle()
                    } label: {
                        Text(showAdvancedSettings ? "收起 YOLO 後端與感測狀態 ▲" : "YOLO 後端與感測設定 ▼")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    if showAdvancedSettings {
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
                            TextField("http://127.0.0.1:8000", text: $viewModel.backendURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(size: 12, design: .monospaced))
                                .padding(10)
                                .background(Color.abyssBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 18)
                                .fill(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.abyssBorder, lineWidth: 1))
                        )
                    }
                }
                .padding(20)
            }
            .background(Color.abyssBackground)
            .navigationBarHidden(true)
        }
    }

    private var calibratingScreen: some View {
        ZStack {
            Color.abyssBackground.ignoresSafeArea()
            VStack(spacing: 12) {
                AbyssEyeView(gazeState: .focused, yawDeg: 0, pitchDeg: 0, size: 210, paused: true)
                Text("瞬間校正完成...")
                    .font(.headline)
                    .foregroundStyle(Color.abyssInk)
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

        return ZStack {
            if viewModel.isOledSleep && !viewModel.isShieldLocked {
                Color.black.ignoresSafeArea()
                if viewModel.isHoldingToExit {
                    exitProgressOverlay(isDark: true)
                }
            } else {
                (viewModel.isShieldLocked ? Color(hex: "#FEE2E2") : Color.abyssBackground)
                    .ignoresSafeArea()

                VStack(spacing: 14) {
                    Spacer()

                    ZStack {
                        if viewModel.isShieldLocked {
                            Circle()
                                .stroke(Color.abyssAlert.opacity(0.20), lineWidth: 7)
                                .frame(width: 280, height: 280)

                            Circle()
                                .trim(from: 0, to: progress)
                                .stroke(ringColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .frame(width: 280, height: 280)
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 0.1), value: progress)
                        }

                        AbyssEyeView(
                            gazeState: viewModel.gazeState,
                            yawDeg: viewModel.yawDeg,
                            pitchDeg: viewModel.pitchDeg,
                            size: 224,
                            isJoyful: viewModel.isJoyful,
                            angerLevel: viewModel.coolingAngerLevel,
                            isPetting: viewModel.isPettingEye,
                            trembleIntensity: trembleIntensity
                        )

                        if viewModel.isShieldLocked && !viewModel.isPettingEye {
                            PettingGuideDemoView(emphasized: viewModel.requiresPettingToUnlock)
                                .offset(x: -26, y: -88)
                                .allowsHitTesting(false)
                        }
                    }

                    Text(activeMoodTag)
                        .font(.system(size: 15, weight: .heavy, design: .monospaced))
                        .foregroundStyle(viewModel.isShieldLocked ? Color(hex: "#991B1B") : Color.abyssInk)
                        .accessibilityIdentifier("fullscreenMoodTag")

                    if viewModel.isShieldLocked {
                        let needsPet = viewModel.requiresPettingToUnlock
                        VStack(spacing: 5) {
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

                            Text(viewModel.lastInterventionReason)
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
                        }
                        .padding(.horizontal, 28)
                    } else if !viewModel.lastInterventionReason.isEmpty {
                        Text(viewModel.lastInterventionReason)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.abyssWarn)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }

                    Spacer()
                    exitProgressOverlay(isDark: false)
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if viewModel.isShieldLocked {
                        if viewModel.processPetTouchSample(location: value.location) {
                            viewModel.cancelExitHold()
                        } else if !viewModel.isPettingWithinGrace() {
                            let dragFromStart = hypot(value.translation.width, value.translation.height)
                            if dragFromStart >= 10 {
                                viewModel.markStationaryPressWarning()
                            } else {
                                viewModel.beginExitHold()
                            }
                        }
                    } else {
                        viewModel.beginExitHold()
                    }
                }
                .onEnded { _ in
                    viewModel.cancelExitHold()
                    viewModel.endEyeballPet()
                }
        )
        .statusBarHidden(true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fullscreenFocusStage")
    }

    private func exitProgressOverlay(isDark: Bool) -> some View {
        VStack(spacing: 6) {
            if viewModel.isHoldingToExit {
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
                viewModel.isHoldingToExit
                    ? String(format: "繼續按住以結束專注 (%.1fs)", 2.5 * (1.0 - viewModel.holdToExitProgress))
                    : "長按螢幕任一處 2.5 秒結束專注"
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle((isDark ? Color.white : Color.abyssInk).opacity(0.45))
        }
        .padding(.bottom, 26)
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
