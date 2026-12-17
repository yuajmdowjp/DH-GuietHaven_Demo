import SwiftUI
import WidgetKit

struct WidgetEyeView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    let mood: String
    let size: CGFloat
    var yawDeg: Double = 0
    var pitchDeg: Double = 0
    var angerLevel: Int = 1
    var bounceUp: Bool = false
    var irisStyleId: String = "classic_amber"
    var pokeDirection: Double = 0.0
    var showBookProp: Bool = false
    var isBlinking: Bool = false
    var warmBookCandlelight: Bool = false

    private var isAngry: Bool { mood == "ANGRY" }
    private var isJoyful: Bool { mood == "JOYFUL" }
    private var isPetting: Bool { mood == "PETTING" }
    private var isStartled: Bool { mood == "STARTLED" }
    private var isResting: Bool { mood == "RESTING" }
    private var isDrowsy: Bool { mood == "DROWSY" }
    private var isCurious: Bool { mood == "CURIOUS" }
    private var isClosedLid: Bool {
        isPetting || isResting || (isBlinking && !isAngry && !isStartled && !isJoyful && !isDrowsy)
    }
    private var isFullColor: Bool { renderingMode == .fullColor }
    private var clampedAnger: Int { min(4, max(1, angerLevel)) }
    private var browAngle: Double { 22.0 + Double(clampedAnger) * 3.8 }

    private var scleraColors: [Color] {
        if !isFullColor {
            return [
                Color.white.opacity(0.22),
                Color.white.opacity(0.10)
            ]
        }
        if isAngry {
            switch clampedAnger {
            case 1:
                return [
                    Color(red: 1.0, green: 0.95, blue: 0.95),
                    Color(red: 0.99, green: 0.76, blue: 0.76),
                    Color(red: 0.93, green: 0.24, blue: 0.24)
                ]
            case 2:
                return [
                    Color(red: 1.0, green: 0.88, blue: 0.88),
                    Color(red: 0.98, green: 0.58, blue: 0.58),
                    Color(red: 0.86, green: 0.14, blue: 0.14)
                ]
            case 3:
                return [
                    Color(red: 1.0, green: 0.76, blue: 0.76),
                    Color(red: 0.96, green: 0.36, blue: 0.36),
                    Color(red: 0.72, green: 0.08, blue: 0.08)
                ]
            default:
                return [
                    Color(red: 1.0, green: 0.64, blue: 0.64),
                    Color(red: 0.92, green: 0.22, blue: 0.22),
                    Color(red: 0.55, green: 0.04, blue: 0.04)
                ]
            }
        }
        if isDrowsy {
            return [
                Color(red: 1.0, green: 0.97, blue: 0.96),
                Color(red: 0.95, green: 0.84, blue: 0.81),
                Color(red: 0.78, green: 0.66, blue: 0.64)
            ]
        }
        return [
            Color.white,
            Color(red: 0.96, green: 0.94, blue: 0.89),
            Color(red: 0.82, green: 0.76, blue: 0.67)
        ]
    }

    private var irisGradientColors: [Color] {
        if isAngry {
            return [
                Color(red: 0.10, green: 0.01, blue: 0.01),
                Color(red: 0.86, green: 0.10, blue: 0.10),
                Color(red: 1.0, green: clampedAnger >= 3 ? 0.30 : 0.45, blue: 0.06)
            ]
        }
        switch irisStyleId {
        case "cosmic_nebula":
            return [
                Color(red: 0.06, green: 0.09, blue: 0.17),
                Color(red: 0.31, green: 0.27, blue: 0.90),
                Color(red: 0.96, green: 0.62, blue: 0.04)
            ]
        case "mecha_gold":
            return [
                Color(red: 0.16, green: 0.14, blue: 0.14),
                Color(red: 0.71, green: 0.43, blue: 0.06),
                Color(red: 0.99, green: 0.90, blue: 0.54)
            ]
        default:
            return [
                Color(red: 0.23, green: 0.10, blue: 0.03),
                Color(red: 0.85, green: 0.47, blue: 0.02),
                Color(red: 0.99, green: 0.75, blue: 0.14)
            ]
        }
    }

    private var accentBookColor: Color {
        switch irisStyleId {
        case "cosmic_nebula": return Color(red: 0.31, green: 0.27, blue: 0.90)
        case "mecha_gold": return Color(red: 0.92, green: 0.70, blue: 0.03)
        default: return Color(red: 0.85, green: 0.47, blue: 0.02)
        }
    }

    private var effectivePitchDeg: Double {
        if showBookProp && !isAngry && !isPetting && !isResting && !isStartled && abs(pitchDeg) < 2 {
            return -22.0
        }
        return isStartled ? pitchDeg + 8.0 : pitchDeg
    }

    private var effectiveYawDeg: Double {
        isStartled ? yawDeg + pokeDirection * 12.0 : yawDeg
    }

    private var clampedYaw: Double { min(45, max(-45, effectiveYawDeg)) }
    private var clampedPitch: Double { min(45, max(-45, effectivePitchDeg)) }
    private var yawNorm: CGFloat { CGFloat(clampedYaw / 45.0) }
    private var pitchNorm: CGFloat { CGFloat(clampedPitch / 45.0) }
    private var sphereShiftX: CGFloat { yawNorm * size * 0.16 }
    private var sphereShiftY: CGFloat { -pitchNorm * size * 0.15 }
    private var foreshortenX: CGFloat { max(0.76, CGFloat(cos(clampedYaw * .pi / 180.0))) }
    private var foreshortenY: CGFloat { max(0.78, CGFloat(cos(clampedPitch * .pi / 180.0))) }

    private var bodyScaleX: CGFloat {
        if isPetting { return 1.13 }
        if isJoyful { return 1.06 }
        if isBlinking && !isAngry && !isStartled { return 1.02 }
        if isStartled { return 0.90 }
        if isResting { return 1.03 }
        if isAngry && bounceUp { return 0.96 }
        return 1.0
    }

    private var bodyScaleY: CGFloat {
        if isPetting { return 0.85 }
        if isJoyful { return 0.94 }
        if isBlinking && !isAngry && !isStartled { return 0.97 }
        if isStartled { return 1.10 }
        if isResting { return 0.96 }
        if isAngry && bounceUp { return 1.05 }
        return 1.0
    }

    private var bodyTiltAngle: Angle {
        if isStartled {
            return .degrees(pokeDirection >= 0 ? -8.0 : 8.0)
        }
        if isCurious {
            return .degrees(-5.0)
        }
        if isJoyful {
            return .degrees(4.0)
        }
        return .zero
    }

    var body: some View {
        ZStack {
            if (isPetting || isJoyful) && size >= 40 {
                Circle()
                    .fill(Color(red: 0.99, green: 0.83, blue: 0.30).opacity(isPetting ? 0.32 : 0.28))
                    .frame(width: size * 1.18, height: size * 1.18)
                    .blur(radius: 4)
                    .widgetAccentable(false)
            } else if isStartled && size >= 40 {
                Circle()
                    .fill(Color(red: 0.98, green: 0.57, blue: 0.24).opacity(0.24))
                    .frame(width: size * 1.14, height: size * 1.14)
                    .blur(radius: 3)
                    .widgetAccentable(false)
            } else if isAngry && size >= 40 && clampedAnger >= 2 {
                Circle()
                    .fill(Color.red.opacity(0.16 + Double(clampedAnger) * 0.09))
                    .frame(width: size * (1.06 + CGFloat(clampedAnger) * 0.03), height: size * (1.06 + CGFloat(clampedAnger) * 0.03))
                    .blur(radius: CGFloat(2 + clampedAnger))
                    .widgetAccentable(false)
            }

            // Sclera sphere
            Circle()
                .fill(
                    RadialGradient(
                        colors: scleraColors,
                        center: UnitPoint(
                            x: 0.35 - Double(yawNorm) * 0.12,
                            y: 0.28 + Double(pitchNorm) * 0.10
                        ),
                        startRadius: size * 0.05,
                        endRadius: size * 0.62
                    )
                )
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .stroke(
                            !isFullColor
                                ? Color.white.opacity(0.85)
                                : (isAngry && clampedAnger >= 3
                                   ? Color(red: 1.0, green: 0.28, blue: 0.28).opacity(0.85)
                                   : Color.clear),
                            lineWidth: !isFullColor ? max(1.5, size * 0.03) : (clampedAnger >= 4 ? 2.5 : 1.5)
                        )
                        .widgetAccentable()
                )

            // Ceramic top-left specular highlight
            if isFullColor && size >= 36 {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.68), Color.clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: size * 0.22
                        )
                    )
                    .frame(width: size * 0.40, height: size * 0.18)
                    .rotationEffect(.degrees(-22))
                    .offset(
                        x: -size * 0.16 - yawNorm * size * 0.07,
                        y: -size * 0.28 + pitchNorm * size * 0.05
                    )
            }

            if isClosedLid {
                if isPetting && size >= 34 {
                    HStack(spacing: size * 0.42) {
                        Ellipse()
                            .fill(Color(red: 0.99, green: 0.65, blue: 0.65).opacity(isFullColor ? 0.65 : 0.45))
                            .frame(width: size * 0.18, height: size * 0.10)
                        Ellipse()
                            .fill(Color(red: 0.99, green: 0.65, blue: 0.65).opacity(isFullColor ? 0.65 : 0.45))
                            .frame(width: size * 0.18, height: size * 0.10)
                    }
                    .offset(x: sphereShiftX * 0.4, y: size * 0.12 + sphereShiftY * 0.4)
                    .widgetAccentable()
                }

                WidgetCrescentShape()
                    .stroke(
                        isPetting
                            ? Color(red: 0.43, green: 0.23, blue: 0.09)
                            : Color(red: 0.34, green: 0.28, blue: 0.25),
                        style: StrokeStyle(
                            lineWidth: max(2, size * (isPetting ? 0.082 : (isResting ? 0.062 : 0.052))),
                            lineCap: .round
                        )
                    )
                    .frame(
                        width: size * (isPetting ? 0.44 : 0.37),
                        height: size * (isPetting ? 0.16 : (isResting ? 0.12 : 0.085))
                    )
                    .offset(x: sphereShiftX * 0.4, y: -size * 0.02 + sphereShiftY * 0.4)
                    .widgetAccentable()

                if isPetting {
                    WidgetCrescentShape()
                        .stroke(
                            Color(red: 0.96, green: 0.62, blue: 0.04),
                            style: StrokeStyle(lineWidth: max(1.4, size * 0.040), lineCap: .round)
                        )
                        .frame(width: size * 0.42, height: size * 0.15)
                        .offset(x: sphereShiftX * 0.4, y: -size * 0.02 + sphereShiftY * 0.4)
                        .widgetAccentable()
                }

                if isResting && size >= 36 {
                    Capsule()
                        .fill(Color(red: 0.47, green: 0.44, blue: 0.42).opacity(0.65))
                        .frame(width: size * 0.12, height: max(1.5, size * 0.025))
                        .offset(y: size * 0.25)
                        .widgetAccentable()
                } else if !isPetting {
                    WidgetCrescentShape()
                        .stroke(Color(red: 0.34, green: 0.28, blue: 0.25), style: StrokeStyle(lineWidth: max(1.2, size * 0.024), lineCap: .round))
                        .frame(width: size * 0.12, height: size * 0.04)
                        .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                        .widgetAccentable()
                }
            } else {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: irisGradientColors,
                                center: .center,
                                startRadius: size * 0.04,
                                endRadius: size * 0.23
                            )
                        )
                        .frame(width: size * 0.46, height: size * 0.46)
                        .widgetAccentable()

                    if !isAngry && size >= 36 && irisStyleId == "cosmic_nebula" {
                        Group {
                            Circle().fill(Color(red: 0.99, green: 0.88, blue: 0.28)).frame(width: 3.5, height: 3.5).offset(x: -size * 0.11, y: -size * 0.08)
                            Circle().fill(Color.white.opacity(0.9)).frame(width: 2.5, height: 2.5).offset(x: size * 0.12, y: size * 0.09)
                        }
                    } else if !isAngry && size >= 36 && irisStyleId == "mecha_gold" {
                        Circle()
                            .stroke(Color(red: 0.99, green: 0.83, blue: 0.30).opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .frame(width: size * 0.38, height: size * 0.38)
                            .widgetAccentable()
                    }

                    Circle()
                        .fill(Color(red: 0.09, green: 0.05, blue: 0.02))
                        .frame(
                            width: size * (isAngry ? max(0.12, 0.19 - CGFloat(clampedAnger) * 0.015) : (isStartled ? 0.13 : (isJoyful ? 0.25 : 0.23))),
                            height: size * (isAngry ? max(0.14, 0.21 - CGFloat(clampedAnger) * 0.015) : (isStartled ? 0.13 : (isJoyful ? 0.25 : 0.23)))
                        )

                    Circle()
                        .fill(Color.white.opacity(0.95))
                        .frame(width: size * (isJoyful ? 0.12 : 0.10), height: size * (isJoyful ? 0.12 : 0.10))
                        .offset(x: size * 0.08, y: -size * 0.08)

                    if isJoyful && size >= 34 {
                        Circle()
                            .fill(Color.white.opacity(0.90))
                            .frame(width: size * 0.05, height: size * 0.05)
                            .offset(x: -size * 0.075, y: size * 0.075)
                    }
                }
                .scaleEffect(x: foreshortenX, y: foreshortenY)
                .offset(x: sphereShiftX, y: sphereShiftY - size * 0.04)

                if isAngry {
                    HStack(spacing: size * 0.03) {
                        Capsule()
                            .fill(Color(red: 0.42, green: 0.06, blue: 0.06))
                            .frame(width: size * (0.23 + CGFloat(clampedAnger) * 0.012), height: max(2, size * (0.05 + CGFloat(clampedAnger) * 0.008)))
                            .rotationEffect(.degrees(browAngle))
                        Capsule()
                            .fill(Color(red: 0.42, green: 0.06, blue: 0.06))
                            .frame(width: size * (0.23 + CGFloat(clampedAnger) * 0.012), height: max(2, size * (0.05 + CGFloat(clampedAnger) * 0.008)))
                            .rotationEffect(.degrees(-browAngle))
                    }
                    .offset(x: sphereShiftX * 0.8, y: -size * 0.20 + sphereShiftY * 0.7)
                    .widgetAccentable()
                } else if isJoyful && size >= 34 {
                    HStack(spacing: size * 0.44) {
                        Ellipse()
                            .fill(Color(red: 0.99, green: 0.65, blue: 0.65).opacity(isFullColor ? 0.62 : 0.42))
                            .frame(width: size * 0.16, height: size * 0.09)
                        Ellipse()
                            .fill(Color(red: 0.99, green: 0.65, blue: 0.65).opacity(isFullColor ? 0.62 : 0.42))
                            .frame(width: size * 0.16, height: size * 0.09)
                    }
                    .offset(x: sphereShiftX * 0.4, y: size * 0.13 + sphereShiftY * 0.4)
                    .widgetAccentable()
                } else if isStartled && size >= 34 {
                    HStack(spacing: size * 0.42) {
                        Ellipse()
                            .fill(Color(red: 0.99, green: 0.64, blue: 0.69).opacity(0.62))
                            .frame(width: size * 0.16, height: size * 0.09)
                        Ellipse()
                            .fill(Color(red: 0.99, green: 0.64, blue: 0.69).opacity(0.62))
                            .frame(width: size * 0.16, height: size * 0.09)
                    }
                    .offset(x: sphereShiftX * 0.45, y: size * 0.14 + sphereShiftY * 0.4)
                    .widgetAccentable()

                    WidgetCrescentShape()
                        .stroke(Color(red: 0.47, green: 0.21, blue: 0.06), style: StrokeStyle(lineWidth: max(1.6, size * 0.034), lineCap: .round))
                        .frame(width: size * 0.28, height: size * 0.07)
                        .scaleEffect(y: -1)
                        .offset(x: sphereShiftX * 0.72, y: -size * 0.29 + sphereShiftY * 0.6)
                        .widgetAccentable()
                } else if isDrowsy {
                    Capsule()
                        .fill(Color(red: 0.54, green: 0.47, blue: 0.39).opacity(0.82))
                        .frame(width: size * 0.48, height: max(2, size * 0.08))
                        .offset(x: sphereShiftX * 0.8, y: -size * 0.13 + sphereShiftY * 0.7)
                        .widgetAccentable()
                }

                if isAngry {
                    WidgetAngryMouthShape()
                        .stroke(Color(red: 0.44, green: 0.07, blue: 0.07), style: StrokeStyle(lineWidth: max(1.5, size * (0.028 + CGFloat(clampedAnger) * 0.005)), lineCap: .round, lineJoin: .round))
                        .frame(width: size * (0.19 + CGFloat(clampedAnger) * 0.022), height: size * (0.045 + CGFloat(clampedAnger) * 0.014))
                        .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                        .widgetAccentable()
                } else if isStartled {
                    Circle()
                        .stroke(Color(red: 0.34, green: 0.28, blue: 0.25), lineWidth: max(1.4, size * 0.028))
                        .frame(width: size * 0.095, height: size * 0.115)
                        .offset(x: sphereShiftX * 0.75, y: size * 0.28 + sphereShiftY * 0.65)
                        .widgetAccentable()
                } else {
                    WidgetCrescentShape()
                        .stroke(
                            Color(red: 0.34, green: 0.28, blue: 0.25),
                            style: StrokeStyle(lineWidth: max(1.2, size * (isJoyful ? 0.032 : 0.025)), lineCap: .round)
                        )
                        .frame(width: size * (isJoyful ? 0.18 : 0.12), height: size * (isJoyful ? 0.065 : 0.04))
                        .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                        .widgetAccentable()
                }
            }

            if showBookProp && !isAngry && !isResting && !isPetting && size >= 46 {
                WidgetMiniOpenBook(
                    width: size * 0.74,
                    accentColor: accentBookColor,
                    warmCandlelight: warmBookCandlelight
                )
                    .offset(y: size * 0.40)
                    .widgetAccentable()
            }

            if isPetting && size >= 36 {
                Image(systemName: "heart.fill")
                    .font(.system(size: size * 0.19, weight: .bold))
                    .foregroundStyle(Color(red: 0.98, green: 0.75, blue: 0.14))
                    .offset(x: -size * 0.40, y: -size * 0.34)
                    .widgetAccentable()
            } else if isStartled && size >= 36 {
                Image(systemName: "exclamationmark")
                    .font(.system(size: size * 0.21, weight: .black))
                    .foregroundStyle(Color(red: 0.92, green: 0.22, blue: 0.22))
                    .offset(x: size * 0.40, y: -size * 0.36)
                    .widgetAccentable()
            } else if isAngry && size >= 48 && clampedAnger >= 2 {
                Image(systemName: clampedAnger >= 4 ? "flame.fill" : "bolt.fill")
                    .font(.system(size: size * (clampedAnger >= 3 ? 0.20 : 0.16), weight: .bold))
                    .foregroundStyle(Color(red: 0.94, green: 0.27, blue: 0.27))
                    .offset(x: -size * 0.39, y: -size * 0.35)
                    .widgetAccentable()
            } else if isDrowsy && size >= 36 {
                Image(systemName: "zzz")
                    .font(.system(size: size * 0.18, weight: .bold))
                    .foregroundStyle(Color(red: 0.56, green: 0.52, blue: 0.48))
                    .offset(x: size * 0.39, y: -size * 0.34)
                    .widgetAccentable()
            } else if (isCurious || isJoyful) && size >= 32 {
                Image(systemName: "sparkle")
                    .font(.system(size: size * 0.18, weight: .bold))
                    .foregroundStyle(.yellow)
                    .offset(x: -size * 0.42, y: -size * 0.36)
                    .widgetAccentable()
            }
        }
        .rotation3DEffect(.degrees(clampedYaw * 0.52), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .rotation3DEffect(.degrees(-clampedPitch * 0.52), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
        .scaleEffect(x: bodyScaleX, y: bodyScaleY)
        .rotationEffect(bodyTiltAngle)
        .offset(y: (isAngry && size >= 40) ? (bounceUp ? -CGFloat(3 + clampedAnger) : 2) : 0)
        .animation(.spring(response: 0.26, dampingFraction: 0.45), value: bounceUp)
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: yawDeg)
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: pitchDeg)
    }
}

private struct WidgetMiniOpenBook: View {
    let width: CGFloat
    let accentColor: Color
    var warmCandlelight: Bool = false

    private func pageSheet(width: CGFloat, height: CGFloat, shadeEnd: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.99, blue: 0.96), shadeEnd],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(Color(red: 0.81, green: 0.77, blue: 0.71), lineWidth: 1)
                )

            VStack(spacing: max(2, height * 0.14)) {
                ForEach(0..<3, id: \.self) { idx in
                    Capsule()
                        .fill(Color(red: 0.64, green: 0.58, blue: 0.50).opacity(0.45))
                        .frame(width: width * (idx == 2 ? 0.45 : 0.65), height: max(1.0, height * 0.055))
                }
            }
            .padding(.bottom, height * 0.18)
        }
        .frame(width: width, height: height)
    }

    var body: some View {
        let h = (width * 0.44).rounded()
        let halfW = (width - 2) * 0.5

        ZStack {
            if warmCandlelight {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.98, green: 0.72, blue: 0.24).opacity(0.42),
                                Color(red: 0.96, green: 0.56, blue: 0.06).opacity(0.16),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: width * 0.68
                        )
                    )
                    .frame(width: width * 1.28, height: h * 1.45)
                    .offset(y: -h * 0.22)
            }

            Ellipse()
                .fill(Color(red: 0.47, green: 0.42, blue: 0.36).opacity(0.20))
                .frame(width: width * 0.90, height: max(5, h * 0.24))
                .offset(y: h * 0.40)

            HStack(spacing: 1.5) {
                pageSheet(width: halfW, height: h * 0.82, shadeEnd: Color(red: 0.95, green: 0.92, blue: 0.86))
                    .rotation3DEffect(.degrees(-14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
                pageSheet(width: halfW, height: h * 0.82, shadeEnd: Color(red: 0.93, green: 0.89, blue: 0.82))
                    .rotation3DEffect(.degrees(14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
            }
            .offset(y: -h * 0.14)

            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.54, green: 0.38, blue: 0.28), Color(red: 0.36, green: 0.25, blue: 0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(Color(red: 0.27, green: 0.17, blue: 0.11), lineWidth: 0.8)
                    )
                    .frame(width: halfW, height: h * 0.74)
                    .rotation3DEffect(.degrees(-14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.54, green: 0.38, blue: 0.28), Color(red: 0.36, green: 0.25, blue: 0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(Color(red: 0.27, green: 0.17, blue: 0.11), lineWidth: 0.8)
                    )
                    .frame(width: halfW, height: h * 0.74)
                    .rotation3DEffect(.degrees(14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
            }
            .offset(y: h * 0.10)

            Capsule()
                .fill(accentColor)
                .frame(width: 2.2, height: h * 0.28)
                .offset(y: h * 0.28)
        }
        .frame(width: width, height: h + 4)
    }
}

private struct WidgetCrescentShape: Shape {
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

private struct WidgetAngryMouthShape: Shape {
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
