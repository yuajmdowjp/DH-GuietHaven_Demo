import SwiftUI

struct AbyssEyeView: View {
    let gazeState: GazeState
    let yawDeg: Double
    let pitchDeg: Double
    let size: CGFloat
    var isJoyful: Bool = false
    var paused: Bool = false
    var angerLevel: Int = 1
    var isPetting: Bool = false
    var trembleIntensity: Double = 0.0

    @State private var floatOffset: CGFloat = 0

    private var isAngry: Bool { !isJoyful && gazeState == .distracted }
    private var clampedAnger: Int { min(4, max(1, angerLevel)) }
    private var clampedYaw: Double { yawDeg.clamped(to: -45...45) }
    private var clampedPitch: Double { pitchDeg.clamped(to: -45...45) }
    private var yawNorm: CGFloat { CGFloat(clampedYaw / 45.0) }
    private var pitchNorm: CGFloat { CGFloat(clampedPitch / 45.0) }

    private var sphereShiftX: CGFloat { yawNorm * size * 0.16 }
    private var sphereShiftY: CGFloat { -pitchNorm * size * 0.15 }

    private var foreshortenX: CGFloat {
        max(0.76, CGFloat(cos(clampedYaw * .pi / 180.0)))
    }

    private var foreshortenY: CGFloat {
        max(0.78, CGFloat(cos(clampedPitch * .pi / 180.0)))
    }

    private var scaleX: CGFloat {
        if isJoyful { return 1.16 }
        return isAngry ? 1.04 : 1.0
    }

    private var scaleY: CGFloat {
        if isJoyful { return 0.82 }
        return isAngry ? 0.96 : 1.0
    }

    private var tiltAngle: Angle {
        (!isJoyful && gazeState == .drifting) ? .degrees(-5) : .zero
    }

    var body: some View {
        let shouldTremble = isAngry && !paused && trembleIntensity > 0.01
        TimelineView(.animation(minimumInterval: 0.035, paused: !shouldTremble)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let effectiveAmp = shouldTremble ? (1.2 + trembleIntensity * 6.0) * (isPetting ? 0.55 : 1.0) : 0.0
            let trembleX = shouldTremble ? CGFloat(sin(t * 48.0) * effectiveAmp + cos(t * 73.0) * effectiveAmp * 0.4) : 0
            let trembleY = shouldTremble ? CGFloat(cos(t * 53.0) * effectiveAmp * 0.72) : 0
            let trembleDeg = shouldTremble ? (sin(t * 41.0) * effectiveAmp * 0.65) : 0

            VStack(spacing: 0) {
                ZStack {
                    if isPetting {
                        Circle()
                            .fill(Color(hex: "#FCD34D").opacity(0.32))
                            .frame(width: size * 1.18, height: size * 1.18)
                            .blur(radius: 14)
                    } else if isAngry && clampedAnger >= 2 {
                        Circle()
                            .fill(Color.red.opacity(0.14 + Double(clampedAnger) * 0.07))
                            .frame(width: size * (1.06 + CGFloat(clampedAnger) * 0.03), height: size * (1.06 + CGFloat(clampedAnger) * 0.03))
                            .blur(radius: CGFloat(6 + clampedAnger * 2))
                    }

                    // 3D Rotating Porcelain Ceramic Sclera Orb
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: isAngry
                                    ? angryScleraColors
                                    : [
                                        Color.white,
                                        Color(hex: "#FCF9F2"),
                                        Color(hex: "#EFE7D8"),
                                        Color(hex: "#DDD0BC"),
                                        Color(hex: "#CBBBA3")
                                    ],
                                center: UnitPoint(
                                    x: 0.35 - Double(yawNorm) * 0.12,
                                    y: 0.26 + Double(pitchNorm) * 0.10
                                ),
                                startRadius: size * 0.04,
                                endRadius: size * 0.64
                            )
                        )
                        .frame(width: size, height: size)
                    .overlay(
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [Color.clear, Color.white.opacity(0.45)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 2
                            )
                    )
                    .shadow(
                        color: (isAngry ? Color.abyssAlert : Color(hex: "#8C7E6A")).opacity(0.24),
                        radius: 16,
                        y: 9
                    )

                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.70), Color.clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: size * 0.22
                        )
                    )
                    .frame(width: size * 0.42, height: size * 0.20)
                    .rotationEffect(.degrees(-22))
                    .offset(
                        x: -size * 0.16 - yawNorm * size * 0.08,
                        y: -size * 0.28 + pitchNorm * size * 0.06
                    )

                if isJoyful {
                    HStack(spacing: size * 0.42) {
                        Ellipse()
                            .fill(Color(hex: "#FCA5A5").opacity(0.62))
                            .frame(width: size * 0.18, height: size * 0.10)
                        Ellipse()
                            .fill(Color(hex: "#FCA5A5").opacity(0.62))
                            .frame(width: size * 0.18, height: size * 0.10)
                    }
                    .offset(x: sphereShiftX * 0.4, y: size * 0.12 + sphereShiftY * 0.4)

                    CrescentEyeShape()
                        .stroke(Color(hex: "#6E3B16"), style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                        .frame(width: size * 0.42, height: size * 0.16)
                        .offset(y: -size * 0.02)

                    CrescentEyeShape()
                        .stroke(Color(hex: "#F59E0B"), style: StrokeStyle(lineWidth: size * 0.036, lineCap: .round))
                        .frame(width: size * 0.40, height: size * 0.15)
                        .offset(y: -size * 0.02)
                } else {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.clear, Color(hex: "#8A7963").opacity(0.42)],
                                center: .center,
                                startRadius: size * 0.18,
                                endRadius: size * 0.26
                            )
                        )
                        .frame(width: size * 0.50, height: size * 0.50)
                        .scaleEffect(x: foreshortenX, y: foreshortenY)
                        .offset(x: sphereShiftX, y: sphereShiftY - size * 0.04)

                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: isAngry
                                        ? [
                                            Color(hex: "#1F0404"),
                                            Color(hex: "#7F1D1D"),
                                            Color(hex: "#DC2626"),
                                            Color(hex: "#F97316"),
                                            Color(hex: "#450A0A")
                                        ]
                                        : [
                                            Color(hex: "#3B1A08"),
                                            Color(hex: "#92400E"),
                                            Color(hex: "#D97706"),
                                            Color(hex: "#FBBF24"),
                                            Color(hex: "#431407")
                                        ],
                                    center: .center,
                                    startRadius: size * 0.04,
                                    endRadius: size * 0.225
                                )
                            )
                            .frame(width: size * 0.44, height: size * 0.44)

                        Circle()
                            .stroke((isAngry ? Color(hex: "#FCA5A5") : Color(hex: "#FDE68A")).opacity(0.32), lineWidth: 1.5)
                            .frame(width: size * 0.34, height: size * 0.34)

                        Circle()
                            .fill(Color(hex: "#180D06"))
                            .frame(width: size * (isAngry ? 0.17 : 0.22), height: size * (isAngry ? 0.19 : 0.22))

                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.50),
                                        Color.white.opacity(0.05),
                                        Color(hex: "#FDE68A").opacity(0.18)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: size * 0.44, height: size * 0.44)

                        Ellipse()
                            .fill(Color.white.opacity(0.96))
                            .frame(width: size * 0.105, height: size * 0.078)
                            .rotationEffect(.degrees(-28))
                            .offset(x: size * 0.08, y: -size * 0.085)

                        Circle()
                            .fill(Color.white.opacity(0.78))
                            .frame(width: size * 0.038, height: size * 0.038)
                            .offset(x: -size * 0.07, y: size * 0.07)
                    }
                    .scaleEffect(x: foreshortenX, y: foreshortenY)
                    .offset(x: sphereShiftX, y: sphereShiftY - size * 0.04)

                    // Furrowed Angry Brows
                    if isAngry {
                        let browDeg = 22.0 + Double(clampedAnger) * 3.5 - (isPetting ? 4.0 : 0.0)
                        HStack(spacing: size * 0.04) {
                            Capsule()
                                .fill(Color(hex: "#7F1D1D"))
                                .frame(width: size * 0.22, height: size * (0.042 + CGFloat(clampedAnger) * 0.006))
                                .rotationEffect(.degrees(browDeg))
                            Capsule()
                                .fill(Color(hex: "#7F1D1D"))
                                .frame(width: size * 0.22, height: size * (0.042 + CGFloat(clampedAnger) * 0.006))
                                .rotationEffect(.degrees(-browDeg))
                        }
                        .offset(x: sphereShiftX * 0.8, y: -size * 0.19 + sphereShiftY * 0.7)
                    }

                    // Mouth Expression
                    if isAngry {
                        AngryMouthShape()
                            .stroke(Color(hex: "#7F1D1D"), style: StrokeStyle(lineWidth: size * (0.024 + CGFloat(clampedAnger) * 0.003), lineCap: .round, lineJoin: .round))
                            .frame(width: size * (0.18 + CGFloat(clampedAnger) * 0.015), height: size * (0.04 + CGFloat(clampedAnger) * 0.008))
                            .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                    } else {
                        CrescentEyeShape()
                            .stroke(Color(hex: "#57483F"), style: StrokeStyle(lineWidth: size * 0.02, lineCap: .round))
                            .frame(width: size * 0.11, height: size * 0.04)
                            .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                    }
                }

                if isPetting && isAngry {
                    Text("✨")
                        .font(.system(size: size * 0.17))
                        .offset(x: -size * 0.42, y: -size * 0.34)
                } else if !isJoyful && gazeState == .drifting {
                    Image(systemName: "sparkle")
                        .font(.system(size: size * 0.14, weight: .bold))
                        .foregroundStyle(Color(hex: "#FACC15"))
                        .offset(x: -size * 0.44, y: -size * 0.36)
                }

                if isAngry {
                    Text(clampedAnger >= 3 ? "💢💢" : "💢")
                        .font(.system(size: size * 0.16))
                        .offset(x: size * 0.42, y: -size * 0.36)
                }
            }
            .rotation3DEffect(.degrees(clampedYaw * 0.58), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .rotation3DEffect(.degrees(-clampedPitch * 0.58), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
            .scaleEffect(x: scaleX, y: scaleY)
            .rotationEffect(tiltAngle + .degrees(trembleDeg))
            .offset(x: trembleX, y: (paused ? 0 : floatOffset) + trembleY)
            .animation(.spring(response: 0.25, dampingFraction: 0.78), value: yawDeg)
            .animation(.spring(response: 0.25, dampingFraction: 0.78), value: pitchDeg)

            Ellipse()
                .fill(Color(hex: "#786C5C").opacity(0.18))
                .frame(width: size * 0.62, height: 12)
                .scaleEffect(x: (!paused && floatOffset < -4) ? 0.88 : 1.0)
                .padding(.top, 4)
        }
        }
        .onAppear {
            guard !paused else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                floatOffset = -10
            }
        }
        .accessibilityIdentifier("abyssEyeView")
    }

    private var angryScleraColors: [Color] {
        switch clampedAnger {
        case 1:
            return [Color(hex: "#FFF5F5"), Color(hex: "#FEE2E2"), Color(hex: "#FECACA"), Color(hex: "#FCA5A5"), Color(hex: "#EF4444")]
        case 2:
            return [Color(hex: "#FFE8E8"), Color(hex: "#FECACA"), Color(hex: "#FCA5A5"), Color(hex: "#F87171"), Color(hex: "#DC2626")]
        case 3:
            return [Color(hex: "#FFD8D8"), Color(hex: "#FCA5A5"), Color(hex: "#F87171"), Color(hex: "#EF4444"), Color(hex: "#B91C1C")]
        default:
            return [Color(hex: "#FFC4C4"), Color(hex: "#F87171"), Color(hex: "#EF4444"), Color(hex: "#DC2626"), Color(hex: "#991B1B")]
        }
    }
}

private struct CrescentEyeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return path
    }
}

private struct AngryMouthShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.25, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.75, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
