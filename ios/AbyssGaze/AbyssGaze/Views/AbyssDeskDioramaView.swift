import SwiftUI

struct AbyssOrbitalBondArc: View {
    let progress: Double
    let size: CGFloat

    private var clampedProgress: Double {
        min(1.0, max(0.06, progress))
    }

    var body: some View {
        // Sweep across top ~238 degrees (151 deg to 29 deg) so both arc ends terminate cleanly above the wooden desk edge
        let startFrac = 0.0
        let spanFrac = 0.66
        let fillEnd = spanFrac * clampedProgress
        let arcRotation = Angle.degrees(151)

        ZStack {
            Circle()
                .trim(from: startFrac, to: spanFrac)
                .stroke(
                    Color(hex: "#D6CBB8").opacity(0.45),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [3, 6])
                )
                .rotationEffect(arcRotation)

            Circle()
                .trim(from: startFrac, to: fillEnd)
                .stroke(
                    LinearGradient(
                        colors: [Color(hex: "#E89B32"), Color(hex: "#F6CB6E")],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                .rotationEffect(arcRotation)

            // Orbiting warm pearl indicator at current progress head
            let angleDeg = 151.0 + 360.0 * fillEnd
            let radius = size * 0.5
            let rad = angleDeg * .pi / 180.0
            Circle()
                .fill(Color(hex: "#FFF9EC"))
                .frame(width: 11, height: 11)
                .overlay(Circle().strokeBorder(Color(hex: "#D97706"), lineWidth: 2))
                .shadow(color: Color(hex: "#F59E0B").opacity(0.45), radius: 5)
                .offset(x: CGFloat(cos(rad)) * radius, y: CGFloat(sin(rad)) * radius)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

struct AbyssMiniArtifactGlyph: View {
    let kind: AbyssDeskArtifactKind
    var size: CGFloat = 42
    var isMysterySilhouette: Bool = false

    var body: some View {
        ZStack {
            glyphContent
                .saturation(isMysterySilhouette ? 0.0 : 1.0)
                .opacity(isMysterySilhouette ? 0.16 : 1.0)

            if isMysterySilhouette {
                Text("?")
                    .font(.system(size: size * 0.48, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: "#9A8E7E"))
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private var glyphContent: some View {
        switch kind {
        case .amberLamp:
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: "#FDE68A").opacity(0.62), Color.clear],
                            center: .center,
                            startRadius: 2,
                            endRadius: size * 0.52
                        )
                    )
                VStack(spacing: 0) {
                    // Lamp dome shade
                    UnevenRoundedRectangle(
                        topLeadingRadius: size * 0.24,
                        bottomLeadingRadius: 3,
                        bottomTrailingRadius: 3,
                        topTrailingRadius: size * 0.24
                    )
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#F59E0B"), Color(hex: "#B45309")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size * 0.56, height: size * 0.34)
                    .overlay(
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: "#FEF3C7"))
                            .frame(width: size * 0.36, height: 3)
                            .offset(y: size * 0.15)
                    )

                    // Warm brass stem
                    Rectangle()
                        .fill(Color(hex: "#78350F"))
                        .frame(width: max(3, size * 0.09), height: size * 0.28)

                    // Oak & brass pedestal base
                    Capsule()
                        .fill(Color(hex: "#92400E"))
                        .frame(width: size * 0.44, height: max(4, size * 0.12))
                }
            }

        case .openFolio:
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(hex: "#7C4A26"))
                    .frame(width: size * 0.78, height: size * 0.56)

                HStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: "#FAF5EB"))
                        .overlay(
                            VStack(spacing: 2) {
                                Capsule().fill(Color(hex: "#C5B8A5")).frame(height: 1.5)
                                Capsule().fill(Color(hex: "#C5B8A5")).frame(height: 1.5)
                                Capsule().fill(Color(hex: "#D97706").opacity(0.65)).frame(height: 1.5)
                            }
                            .padding(3)
                        )
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: "#FFFDF8"))
                        .overlay(
                            VStack(spacing: 2) {
                                Capsule().fill(Color(hex: "#C5B8A5")).frame(height: 1.5)
                                Capsule().fill(Color(hex: "#C5B8A5")).frame(height: 1.5)
                            }
                            .padding(3)
                        )
                }
                .frame(width: size * 0.70, height: size * 0.46)

                // Ribbon bookmark
                Rectangle()
                    .fill(Color(hex: "#DC2626"))
                    .frame(width: max(2.5, size * 0.07), height: size * 0.24)
                    .offset(x: size * 0.14, y: size * 0.16)
            }

        case .matchaCup:
            ZStack {
                VStack(spacing: 1) {
                    // Steam wisps
                    HStack(spacing: 3) {
                        Capsule()
                            .fill(Color(hex: "#A8A29E").opacity(0.65))
                            .frame(width: 2, height: size * 0.14)
                        Capsule()
                            .fill(Color(hex: "#A8A29E").opacity(0.45))
                            .frame(width: 2, height: size * 0.10)
                            .offset(y: 2)
                    }
                    // Ceramic mug body
                    ZStack(alignment: .top) {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 3,
                            bottomLeadingRadius: size * 0.20,
                            bottomTrailingRadius: size * 0.20,
                            topTrailingRadius: 3
                        )
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#A7B89E"), Color(hex: "#6B8364")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: size * 0.48, height: size * 0.38)

                        Ellipse()
                            .fill(Color(hex: "#6D4C2F"))
                            .frame(width: size * 0.40, height: size * 0.11)
                            .offset(y: 2)
                    }
                    // Wooden saucer
                    Capsule()
                        .fill(Color(hex: "#8B5E34"))
                        .frame(width: size * 0.62, height: max(4, size * 0.10))
                }
            }

        case .brassCompass:
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#FBBF24"), Color(hex: "#B45309")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size * 0.68, height: size * 0.68)

                Circle()
                    .fill(Color(hex: "#1E293B"))
                    .frame(width: size * 0.50, height: size * 0.50)

                // Compass diamond needle
                Path { path in
                    let r = size * 0.20
                    path.move(to: CGPoint(x: size * 0.5, y: size * 0.5 - r))
                    path.addLine(to: CGPoint(x: size * 0.5 + r * 0.28, y: size * 0.5))
                    path.addLine(to: CGPoint(x: size * 0.5, y: size * 0.5 + r))
                    path.addLine(to: CGPoint(x: size * 0.5 - r * 0.28, y: size * 0.5))
                    path.closeSubpath()
                }
                .fill(Color(hex: "#F59E0B"))
                .rotationEffect(.degrees(25))

                Circle()
                    .fill(Color(hex: "#FEF3C7"))
                    .frame(width: size * 0.10, height: size * 0.10)
            }

        case .miniAstrolabe:
            ZStack {
                Ellipse()
                    .strokeBorder(Color(hex: "#D97706"), lineWidth: max(2, size * 0.06))
                    .frame(width: size * 0.72, height: size * 0.36)
                    .rotationEffect(.degrees(-24))

                Ellipse()
                    .strokeBorder(Color(hex: "#F59E0B"), lineWidth: max(2, size * 0.06))
                    .frame(width: size * 0.72, height: size * 0.36)
                    .rotationEffect(.degrees(28))

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: "#FFFBEB"), Color(hex: "#F59E0B")],
                            center: .center,
                            startRadius: 1,
                            endRadius: size * 0.18
                        )
                    )
                    .frame(width: size * 0.24, height: size * 0.24)
            }

        case .chronicleKeystone:
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#9A6B42"), Color(hex: "#5C3A1E")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: size * 0.72, height: size * 0.54)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color(hex: "#D97706").opacity(0.65), lineWidth: 1.5)
                    )

                Rectangle()
                    .fill(Color(hex: "#451A03").opacity(0.45))
                    .frame(width: size * 0.72, height: 2)
                    .offset(y: -size * 0.06)

                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: "#FBBF24"))
                    .frame(width: size * 0.16, height: size * 0.14)
                    .offset(y: -size * 0.06)
            }
        }
    }
}

struct AbyssWoodenDeskMat: View {
    let equippedArtifacts: [AbyssUnlockedArtifact]
    let compact: Bool
    var onTapArtifact: (AbyssUnlockedArtifact) -> Void
    var onTapEmptyCoaster: () -> Void

    @State private var bouncingId: String? = nil

    var body: some View {
        let shelfHeight: CGFloat = compact ? 38 : 48
        let propSize: CGFloat = compact ? 36 : 44

        ZStack(alignment: .bottom) {
            // Soft tabletop drop shadow
            Ellipse()
                .fill(Color(hex: "#6B5742").opacity(0.18))
                .frame(maxWidth: .infinity)
                .frame(height: 16)
                .padding(.horizontal, 18)
                .offset(y: 7)

            // Warm oak wooden desk surface with bevel lip
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#E6C79C"), Color(hex: "#CFA26E")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: shelfHeight - 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color(hex: "#B58550").opacity(0.55), lineWidth: 1)
                    )

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(hex: "#A87948"))
                    .frame(height: 7)
                    .padding(.horizontal, 10)
            }

            // Left & Right decorative props sitting naturally on top edge of wooden plank
            HStack(alignment: .bottom) {
                propSlotView(at: 0, propSize: propSize)
                Spacer(minLength: compact ? 84 : 112)
                propSlotView(at: 1, propSize: propSize)
            }
            .padding(.horizontal, compact ? 18 : 26)
            .padding(.bottom, shelfHeight * 0.36)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("deskDioramaMat")
    }

    @ViewBuilder
    private func propSlotView(at index: Int, propSize: CGFloat) -> some View {
        if index < equippedArtifacts.count {
            let artifact = equippedArtifacts[index]
            let kind = artifact.kind ?? .amberLamp
            Button {
                bouncingId = artifact.id
                onTapArtifact(artifact)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    if bouncingId == artifact.id {
                        bouncingId = nil
                    }
                }
            } label: {
                VStack(spacing: 2) {
                    AbyssMiniArtifactGlyph(kind: kind, size: propSize)
                        .scaleEffect(bouncingId == artifact.id ? 1.18 : 1.0)
                        .animation(.spring(response: 0.26, dampingFraction: 0.55), value: bouncingId)
                    Text(kind.shortLabel)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color(hex: "#5C3D21"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color(hex: "#FFF9EE").opacity(0.88))
                        .clipShape(Capsule())
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("deskEquippedProp_\(kind.rawValue)")
        } else {
            Button(action: onTapEmptyCoaster) {
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color(hex: "#8F653B").opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                        .frame(width: propSize * 0.92, height: propSize * 0.72)
                        .overlay(
                            Image(systemName: "plus")
                                .font(.caption2.bold())
                                .foregroundStyle(Color(hex: "#7A5430").opacity(0.65))
                        )
                    Text("空席")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color(hex: "#7A5430").opacity(0.75))
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("deskEmptySlotHint")
        }
    }
}

struct AbyssCollectiblesCabinetSection: View {
    let unlockedArtifacts: [AbyssUnlockedArtifact]
    let equippedIds: [String]
    let totalFocusMinutes: Int
    var onTapUnlocked: (AbyssDeskArtifactKind, AbyssUnlockedArtifact) -> Void
    var onTapLocked: (AbyssDeskArtifactKind) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        let unlockedMap = Dictionary(uniqueKeysWithValues: unlockedArtifacts.map { ($0.id, $0) })

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("微型物件櫃")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.abyssInk)
                    Text("點擊已解鎖小物可擺放上桌・問號藏有未竟靈感")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(unlockedArtifacts.count)/\(AbyssDeskArtifactKind.allCases.count)")
                    .font(.caption2.bold().monospacedDigit())
                    .foregroundStyle(Color.abyssFocus)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.abyssFocus.opacity(0.12))
                    .clipShape(Capsule())
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(AbyssDeskArtifactKind.allCases) { kind in
                    if let record = unlockedMap[kind.rawValue] {
                        let isEquipped = equippedIds.contains(kind.rawValue)
                        Button {
                            onTapUnlocked(kind, record)
                        } label: {
                            VStack(spacing: 3) {
                                HStack {
                                    Spacer()
                                    Text(isEquipped ? "放置中" : "可擺放")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(isEquipped ? Color.white : Color.abyssFocus)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(isEquipped ? Color.abyssFocus : Color.abyssFocus.opacity(0.10))
                                        .clipShape(Capsule())
                                }
                                AbyssMiniArtifactGlyph(kind: kind, size: 26)
                                Text(kind.title)
                                    .font(.caption2.bold())
                                    .foregroundStyle(Color.abyssInk)
                                    .lineLimit(1)
                                Text(record.unlockedByTaskTitle)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isEquipped ? Color(hex: "#FFF7EB") : Color.abyssBackground.opacity(0.65))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(isEquipped ? Color.abyssFocus : Color.abyssBorder, lineWidth: isEquipped ? 1.5 : 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("deskArtifactCard_\(kind.rawValue)")
                    } else {
                        Button {
                            onTapLocked(kind)
                        } label: {
                            VStack(spacing: 3) {
                                HStack {
                                    Spacer()
                                    Text(kind.progressBadgeText(totalFocusMinutes: totalFocusMinutes))
                                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                                        .foregroundStyle(Color(hex: "#8A7E6E"))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color(hex: "#EFEAE0"))
                                        .clipShape(Capsule())
                                }
                                AbyssMiniArtifactGlyph(kind: kind, size: 26, isMysterySilhouette: true)
                                Text("???")
                                    .font(.caption2.bold())
                                    .foregroundStyle(Color(hex: "#6B6257"))
                                Text(kind.mysteryTeaser)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color(hex: "#FAF6EE").opacity(0.75))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color(hex: "#CBBFA9"), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("deskArtifactCard_\(kind.rawValue)")
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.abyssBorder, lineWidth: 1)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("deskCollectiblesCabinet")
    }
}
