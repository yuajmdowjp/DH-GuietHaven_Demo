import SwiftUI

struct WidgetEyeView: View {
    let mood: String
    let size: CGFloat
    var yawDeg: Double = 0
    var pitchDeg: Double = 0
    var angerLevel: Int = 1
    var bounceUp: Bool = false

    private var isAngry: Bool { mood == "ANGRY" }
    private var isJoyful: Bool { mood == "JOYFUL" }
    private var isCurious: Bool { mood == "CURIOUS" }
    private var clampedAnger: Int { min(4, max(1, angerLevel)) }
    private var browAngle: Double { 22.0 + Double(clampedAnger) * 3.8 }
    private var scleraColors: [Color] {
        guard isAngry else {
            return [
                Color.white,
                Color(red: 0.96, green: 0.94, blue: 0.89),
                Color(red: 0.82, green: 0.76, blue: 0.67)
            ]
        }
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

    private var clampedYaw: Double { min(45, max(-45, yawDeg)) }
    private var clampedPitch: Double { min(45, max(-45, pitchDeg)) }
    private var yawNorm: CGFloat { CGFloat(clampedYaw / 45.0) }
    private var pitchNorm: CGFloat { CGFloat(clampedPitch / 45.0) }
    private var sphereShiftX: CGFloat { yawNorm * size * 0.16 }
    private var sphereShiftY: CGFloat { -pitchNorm * size * 0.15 }
    private var foreshortenX: CGFloat { max(0.76, CGFloat(cos(clampedYaw * .pi / 180.0))) }
    private var foreshortenY: CGFloat { max(0.78, CGFloat(cos(clampedPitch * .pi / 180.0))) }

    var body: some View {
        ZStack {
            if isAngry && size >= 40 && clampedAnger >= 2 {
                Circle()
                    .fill(Color.red.opacity(0.16 + Double(clampedAnger) * 0.09))
                    .frame(width: size * (1.06 + CGFloat(clampedAnger) * 0.03), height: size * (1.06 + CGFloat(clampedAnger) * 0.03))
                    .blur(radius: CGFloat(2 + clampedAnger))
            }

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
                            isAngry && clampedAnger >= 3 ? Color(red: 1.0, green: 0.28, blue: 0.28).opacity(0.85) : Color.clear,
                            lineWidth: clampedAnger >= 4 ? 2.5 : 1.5
                        )
                )

            if isJoyful {
                WidgetCrescentShape()
                    .stroke(Color(red: 0.85, green: 0.47, blue: 0.02), style: StrokeStyle(lineWidth: max(2, size * 0.08), lineCap: .round))
                    .frame(width: size * 0.44, height: size * 0.16)
            } else {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: isAngry
                                    ? [
                                        Color(red: 0.10, green: 0.01, blue: 0.01),
                                        Color(red: 0.86, green: 0.10, blue: 0.10),
                                        Color(red: 1.0, green: clampedAnger >= 3 ? 0.30 : 0.45, blue: 0.06)
                                    ]
                                    : [
                                        Color(red: 0.23, green: 0.10, blue: 0.03),
                                        Color(red: 0.85, green: 0.47, blue: 0.02),
                                        Color(red: 0.99, green: 0.75, blue: 0.14)
                                    ],
                                center: .center,
                                startRadius: size * 0.04,
                                endRadius: size * 0.23
                            )
                        )
                        .frame(width: size * 0.46, height: size * 0.46)

                    Circle()
                        .fill(Color(red: 0.09, green: 0.05, blue: 0.02))
                        .frame(
                            width: size * (isAngry ? max(0.12, 0.19 - CGFloat(clampedAnger) * 0.015) : 0.23),
                            height: size * (isAngry ? max(0.14, 0.21 - CGFloat(clampedAnger) * 0.015) : 0.23)
                        )

                    Circle()
                        .fill(Color.white.opacity(0.95))
                        .frame(width: size * 0.10, height: size * 0.10)
                        .offset(x: size * 0.08, y: -size * 0.08)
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
                }

                if isAngry {
                    WidgetAngryMouthShape()
                        .stroke(Color(red: 0.44, green: 0.07, blue: 0.07), style: StrokeStyle(lineWidth: max(1.5, size * (0.028 + CGFloat(clampedAnger) * 0.005)), lineCap: .round, lineJoin: .round))
                        .frame(width: size * (0.19 + CGFloat(clampedAnger) * 0.022), height: size * (0.045 + CGFloat(clampedAnger) * 0.014))
                        .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                } else {
                    WidgetCrescentShape()
                        .stroke(Color(red: 0.34, green: 0.28, blue: 0.25), style: StrokeStyle(lineWidth: max(1.2, size * 0.025), lineCap: .round))
                        .frame(width: size * 0.12, height: size * 0.04)
                        .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                }
            }

            if isAngry && size >= 48 && clampedAnger >= 2 {
                Text(clampedAnger >= 4 ? "💢" : "⚡")
                    .font(.system(size: size * (clampedAnger >= 3 ? 0.22 : 0.17)))
                    .offset(x: -size * 0.40, y: -size * 0.36)
            }

            if isCurious && size >= 32 {
                Image(systemName: "sparkle")
                    .font(.system(size: size * 0.18, weight: .bold))
                    .foregroundStyle(.yellow)
                    .offset(x: -size * 0.42, y: -size * 0.36)
            }
        }
        .rotation3DEffect(.degrees(clampedYaw * 0.52), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .rotation3DEffect(.degrees(-clampedPitch * 0.52), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
        .scaleEffect(
            x: isAngry && bounceUp ? 0.96 : 1.0,
            y: isAngry && bounceUp ? 1.05 : 1.0
        )
        .offset(y: (isAngry && size >= 40) ? (bounceUp ? -CGFloat(3 + clampedAnger) : 2) : 0)
        .animation(.spring(response: 0.26, dampingFraction: 0.45), value: bounceUp)
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: yawDeg)
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: pitchDeg)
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
