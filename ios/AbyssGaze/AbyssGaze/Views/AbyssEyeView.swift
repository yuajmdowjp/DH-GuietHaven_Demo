import CryptoKit
import ImageIO
import SwiftUI
import UIKit

/// Decodes peer-supplied remote JPEG base64 thumbnails with strict size, container, and pixel bounds.
enum AbyssRemoteFrameDecoder {
    static let maxBase64Length = 200_000
    static let maxDecodedBytes = 140_000
    static let maxPixelDimension = 512
    static let thumbnailMaxPixelSize: CGFloat = 384

    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 16
        return c
    }()

    static func decodeCached(base64: String?) -> UIImage? {
        guard let rawInput = base64 else { return nil }
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxBase64Length else { return nil }

        let payload: String
        if let commaIdx = trimmed.firstIndex(of: ","), trimmed[..<commaIdx].lowercased().hasPrefix("data:image/jpeg;base64") {
            payload = String(trimmed[trimmed.index(after: commaIdx)...])
        } else {
            payload = trimmed
        }
        guard !payload.isEmpty, payload.count <= maxBase64Length else { return nil }

        let digest = SHA256.hash(data: Data(payload.utf8))
        let cacheKey = digest.map { String(format: "%02x", $0) }.joined() as NSString
        if let hit = cache.object(forKey: cacheKey) {
            return hit
        }

        guard let data = Data(base64Encoded: payload),
              !data.isEmpty,
              data.count <= maxDecodedBytes else {
            return nil
        }

        // Verify JPEG magic header bytes (FF D8 FF) prior to invoking ImageIO
        let header = [UInt8](data.prefix(3))
        guard header == [0xFF, 0xD8, 0xFF] else { return nil }

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, sourceOptions as CFDictionary) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0,
              width <= maxPixelDimension, height <= maxPixelDimension else {
            return nil
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        let uiImage = UIImage(cgImage: cgImage)
        cache.setObject(uiImage, forKey: cacheKey)
        return uiImage
    }
}

struct AbyssEyeView: View {
    let gazeState: GazeState
    let yawDeg: Double
    let pitchDeg: Double
    let size: CGFloat
    var isJoyful: Bool = false
    var isResting: Bool = false
    var isBlinking: Bool = false
    var isDrowsy: Bool = false
    var irisStyleId: String = "classic_amber"
    var paused: Bool = false
    var angerLevel: Int = 1
    var isPetting: Bool = false
    var isPoked: Bool = false
    var pokeDirection: Double = 0.0
    var headResonanceTiltDeg: Double = 0.0
    var trembleIntensity: Double = 0.0
    var showGroundShadow: Bool = true
    var interactiveSquish: Bool = false

    @State private var floatOffset: CGFloat = 0
    @State private var isUserSquished: Bool = false
    @State private var squishReleaseToken: UUID = UUID()

    private var isAngry: Bool { !isJoyful && !isUserSquished && !isResting && gazeState == .distracted }
    private var isCalmPetting: Bool { isPetting && !isAngry && !isResting }
    private var effectiveJoyful: Bool { isJoyful || isUserSquished || isCalmPetting }
    private var effectivePoked: Bool { isPoked && !effectiveJoyful && !isResting && !isAngry }
    private var irisStops: [Color] {
        if isAngry {
            return [
                Color(hex: "#1F0404"),
                Color(hex: "#7F1D1D"),
                Color(hex: "#DC2626"),
                Color(hex: "#F97316"),
                Color(hex: "#450A0A"),
            ]
        }
        switch irisStyleId {
        case "cosmic_nebula":
            return [
                Color(hex: "#0F172A"),
                Color(hex: "#312E81"),
                Color(hex: "#4F46E5"),
                Color(hex: "#F59E0B"),
                Color(hex: "#1E1B4B"),
            ]
        case "mecha_gold":
            return [
                Color(hex: "#292524"),
                Color(hex: "#78350F"),
                Color(hex: "#D97706"),
                Color(hex: "#FDE68A"),
                Color(hex: "#451A03"),
            ]
        default:
            return [
                Color(hex: "#3B1A08"),
                Color(hex: "#92400E"),
                Color(hex: "#D97706"),
                Color(hex: "#FBBF24"),
                Color(hex: "#431407"),
            ]
        }
    }
    private var clampedAnger: Int { min(4, max(1, angerLevel)) }
    private var clampedYaw: Double {
        let base = effectivePoked ? yawDeg + pokeDirection * 14.0 : yawDeg
        return base.clamped(to: -45...45)
    }
    private var clampedPitch: Double {
        let base = effectivePoked ? pitchDeg + 8.0 : pitchDeg
        return base.clamped(to: -45...45)
    }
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
        if effectiveJoyful { return isUserSquished ? 1.20 : 1.15 }
        if effectivePoked { return 0.89 }
        if isResting { return 1.03 }
        return isAngry ? 1.04 : 1.0
    }

    private var scaleY: CGFloat {
        if effectiveJoyful { return isUserSquished ? 0.76 : 0.84 }
        if effectivePoked { return 1.11 }
        if isResting { return 0.96 }
        return isAngry ? 0.96 : 1.0
    }

    private var tiltAngle: Angle {
        if effectivePoked {
            return .degrees(pokeDirection >= 0 ? -9.0 : 9.0)
        }
        if !effectiveJoyful && !isResting && abs(headResonanceTiltDeg) > 0.1 {
            return .degrees(headResonanceTiltDeg)
        }
        return (!effectiveJoyful && !isResting && gazeState == .drifting) ? .degrees(-5) : .zero
    }

    private var squishPressOffsetY: CGFloat {
        if effectivePoked { return -size * 0.04 }
        return isUserSquished ? size * 0.045 : 0
    }

    private func triggerTapSquish() {
        let token = UUID()
        squishReleaseToken = token
        AbyssHapticsAndAudioEngine.shared.playTapSquishBoing(enabled: true)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.50)) {
            isUserSquished = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) {
            guard squishReleaseToken == token else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.56)) {
                isUserSquished = false
            }
        }
    }

    var body: some View {
        if interactiveSquish {
            eyeTimelineContent
                .contentShape(Circle())
                .onTapGesture {
                    guard !isAngry && !isResting else { return }
                    triggerTapSquish()
                }
        } else {
            eyeTimelineContent
        }
    }

    @ViewBuilder
    private var eyeTimelineContent: some View {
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
                            .fill(Color(hex: "#FCD34D").opacity(0.34))
                            .frame(width: size * 1.18, height: size * 1.18)
                            .blur(radius: 14)
                    } else if effectivePoked {
                        Circle()
                            .fill(Color(hex: "#FB923C").opacity(0.26))
                            .frame(width: size * 1.14, height: size * 1.14)
                            .blur(radius: 10)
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
                                    : (isDrowsy ? drowsyScleraColors : [
                                        Color.white,
                                        Color(hex: "#FCF9F2"),
                                        Color(hex: "#EFE7D8"),
                                        Color(hex: "#DDD0BC"),
                                        Color(hex: "#CBBBA3")
                                    ]),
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

                if effectiveJoyful {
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
                } else if isResting || (isBlinking && !isAngry && !effectivePoked) {
                    CrescentEyeShape()
                        .stroke(Color(hex: "#57483F"), style: StrokeStyle(lineWidth: size * 0.055, lineCap: .round))
                        .frame(width: size * 0.36, height: size * (isBlinking ? 0.08 : 0.12))
                        .offset(y: -size * 0.02)

                    if isResting {
                        Capsule()
                            .fill(Color(hex: "#78716C").opacity(0.65))
                            .frame(width: size * 0.10, height: size * 0.02)
                            .offset(y: size * 0.24)
                    } else {
                        CrescentEyeShape()
                            .stroke(Color(hex: "#57483F"), style: StrokeStyle(lineWidth: size * 0.02, lineCap: .round))
                            .frame(width: size * 0.11, height: size * 0.04)
                            .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                    }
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
                                    colors: irisStops,
                                    center: .center,
                                    startRadius: size * 0.04,
                                    endRadius: size * 0.225
                                )
                            )
                            .frame(width: size * 0.44, height: size * 0.44)

                        if !isAngry && irisStyleId == "cosmic_nebula" {
                            Group {
                                Circle().fill(Color(hex: "#FDE047")).frame(width: 4, height: 4).offset(x: -size * 0.11, y: -size * 0.08)
                                Circle().fill(Color.white.opacity(0.9)).frame(width: 3, height: 3).offset(x: size * 0.12, y: size * 0.09)
                                Circle().fill(Color(hex: "#93C5FD")).frame(width: 3, height: 3).offset(x: -size * 0.06, y: size * 0.13)
                            }
                        } else if !isAngry && irisStyleId == "mecha_gold" {
                            Circle()
                                .stroke(Color(hex: "#FCD34D").opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                .frame(width: size * 0.37, height: size * 0.37)
                        }

                        Circle()
                            .stroke((isAngry ? Color(hex: "#FCA5A5") : (irisStyleId == "cosmic_nebula" ? Color(hex: "#A5B4FC") : Color(hex: "#FDE68A"))).opacity(0.38), lineWidth: 1.5)
                            .frame(width: size * 0.34, height: size * 0.34)

                        Circle()
                            .fill(Color(hex: "#180D06"))
                            .frame(
                                width: size * (isAngry ? 0.17 : (effectivePoked ? 0.125 : 0.22)),
                                height: size * (isAngry ? 0.19 : (effectivePoked ? 0.125 : 0.22))
                            )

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

                    // Furrowed Angry Brows / Startled Raised Brows / Heavy Drowsy Lid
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
                    } else if effectivePoked {
                        HStack(spacing: size * 0.44) {
                            Ellipse()
                                .fill(Color(hex: "#FDA4AF").opacity(0.62))
                                .frame(width: size * 0.16, height: size * 0.09)
                            Ellipse()
                                .fill(Color(hex: "#FDA4AF").opacity(0.62))
                                .frame(width: size * 0.16, height: size * 0.09)
                        }
                        .offset(x: sphereShiftX * 0.45, y: size * 0.14 + sphereShiftY * 0.4)

                        // Raised surprised brow arc
                        CrescentEyeShape()
                            .stroke(Color(hex: "#78350F"), style: StrokeStyle(lineWidth: size * 0.032, lineCap: .round))
                            .frame(width: size * 0.28, height: size * 0.07)
                            .scaleEffect(y: -1)
                            .offset(x: sphereShiftX * 0.72, y: -size * 0.30 + sphereShiftY * 0.6)
                    } else if isDrowsy {
                        Capsule()
                            .fill(Color(hex: "#8A7963").opacity(0.75))
                            .frame(width: size * 0.48, height: size * 0.08)
                            .offset(x: sphereShiftX * 0.8, y: -size * 0.13 + sphereShiftY * 0.7)
                    }

                    // Mouth Expression
                    if isAngry {
                        AngryMouthShape()
                            .stroke(Color(hex: "#7F1D1D"), style: StrokeStyle(lineWidth: size * (0.024 + CGFloat(clampedAnger) * 0.003), lineCap: .round, lineJoin: .round))
                            .frame(width: size * (0.18 + CGFloat(clampedAnger) * 0.015), height: size * (0.04 + CGFloat(clampedAnger) * 0.008))
                            .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                    } else if effectivePoked {
                        Circle()
                            .stroke(Color(hex: "#57483F"), lineWidth: size * 0.025)
                            .frame(width: size * 0.085, height: size * 0.105)
                            .offset(x: sphereShiftX * 0.75, y: size * 0.28 + sphereShiftY * 0.65)
                    } else {
                        CrescentEyeShape()
                            .stroke(Color(hex: "#57483F"), style: StrokeStyle(lineWidth: size * 0.02, lineCap: .round))
                            .frame(width: size * 0.11, height: size * 0.04)
                            .offset(x: sphereShiftX * 0.72, y: size * 0.27 + sphereShiftY * 0.65)
                    }
                }

                if isPetting && (isAngry || effectiveJoyful) {
                    Text(effectiveJoyful ? "💛" : "✨")
                        .font(.system(size: size * 0.17))
                        .offset(x: -size * 0.42, y: -size * 0.34)
                } else if effectivePoked {
                    Text("❗")
                        .font(.system(size: size * 0.17))
                        .offset(x: size * 0.44, y: -size * 0.38)
                } else if !effectiveJoyful && !isResting && gazeState == .drifting {
                    Image(systemName: "sparkle")
                        .font(.system(size: size * 0.14, weight: .bold))
                        .foregroundStyle(Color(hex: "#FACC15"))
                        .offset(x: -size * 0.44, y: -size * 0.36)
                }

                if isAngry {
                    Text(clampedAnger >= 3 ? "💢💢" : "💢")
                        .font(.system(size: size * 0.16))
                        .offset(x: size * 0.42, y: -size * 0.36)
                } else if isDrowsy && !effectiveJoyful && !isResting {
                    Text("💤")
                        .font(.system(size: size * 0.15))
                        .offset(x: size * 0.40, y: -size * 0.34)
                }
            }
            .rotation3DEffect(.degrees(clampedYaw * 0.58), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .rotation3DEffect(.degrees(-clampedPitch * 0.58), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
            .scaleEffect(x: scaleX, y: scaleY)
            .rotationEffect(tiltAngle + .degrees(trembleDeg))
            .offset(x: trembleX, y: (paused ? 0 : floatOffset) + trembleY + squishPressOffsetY)
            .animation(.spring(response: 0.25, dampingFraction: 0.78), value: yawDeg)
            .animation(.spring(response: 0.25, dampingFraction: 0.78), value: pitchDeg)
            .animation(.spring(response: 0.26, dampingFraction: 0.50), value: effectiveJoyful)
            .animation(.spring(response: 0.20, dampingFraction: 0.44), value: effectivePoked)

            if showGroundShadow {
                Ellipse()
                    .fill(Color(hex: "#786C5C").opacity(0.18))
                    .frame(width: size * 0.62, height: 12)
                    .scaleEffect(x: isUserSquished ? 1.15 : ((!paused && floatOffset < -4) ? 0.88 : 1.0))
                    .padding(.top, 4)
            }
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

    private var drowsyScleraColors: [Color] {
        [
            Color(hex: "#FFF8F6"),
            Color(hex: "#FCEAE6"),
            Color(hex: "#F2D5CF"),
            Color(hex: "#DEC1BB"),
            Color(hex: "#C5A8A2"),
        ]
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

/// Rectangular co-focus monitor portal when camera is enabled (clear center + shallow rim blur +
/// animated AbyssGaze sentry eyeball in top-left scanning left/right or glaring angrily).
/// When camera is off, removes the rectangular frame completely and hops the eyeball down
/// to the center to read a book.
struct AbyssPupilPortalView: View {
    let size: CGFloat
    let cameraEnabled: Bool
    var localLiveImage: UIImage? = nil
    var remoteFrameBase64: String? = nil
    var irisStyleId: String = "classic_amber"
    var isDistracted: Bool = false
    var angerLevel: Int = 1
    var focusMode: FocusMode = .deskLock
    var phaseOffset: Double = 0.0
    var cadence: Double = 1.0
    var hapticsEnabled: Bool = true
    var headResonanceTiltDeg: Double = 0.0

    @State private var hopArcOffset: CGFloat = 0
    @State private var portalTapSquished: Bool = false
    @State private var portalSquishToken: UUID = UUID()

    private var portalWidth: CGFloat { size }
    private var portalHeight: CGFloat { (size * 0.88).rounded() }
    private var cornerRadius: CGFloat { max(10, min(20, (size * 0.12).rounded())) }
    private var sentinelEyeSize: CGFloat { max(16, min(42, (size * 0.27).rounded())) }
    private var readingEyeSize: CGFloat { max(34, min(114, (portalHeight * 0.66).rounded())) }

    private var resolvedUIImage: UIImage? {
        if let localLiveImage { return localLiveImage }
        return AbyssRemoteFrameDecoder.decodeCached(base64: remoteFrameBase64)
    }

    private var irisRingColor: Color {
        if isDistracted { return Color(hex: "#DC2626") }
        switch irisStyleId {
        case "cosmic_nebula": return Color(hex: "#4F46E5")
        case "mecha_gold": return Color(hex: "#EAB308")
        default: return Color(hex: "#D97706")
        }
    }

    private var outerIrisRimColor: Color {
        if isDistracted { return Color(hex: "#7F1D1D") }
        switch irisStyleId {
        case "cosmic_nebula": return Color(hex: "#1E1B4B")
        case "mecha_gold": return Color(hex: "#854D0E")
        default: return Color(hex: "#7C2D12")
        }
    }

    var body: some View {
        let boxShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let shallowBlurRadius = max(3.2, min(5.5, size * 0.036))

        let cachedImage = resolvedUIImage
        ZStack {
            // Rectangular monitor box appears only while camera is ON (removed completely when OFF)
            if cameraEnabled {
                ZStack {
                    // 1. Mostly-clear rectangular viewport (real camera / peer frame / ambient preview)
                    portalFeedContent(image: cachedImage)
                        .frame(width: portalWidth, height: portalHeight)

                    // 2. Subtle, shallow optical blur strictly along the outermost perimeter
                    portalFeedContent(image: cachedImage)
                        .frame(width: portalWidth, height: portalHeight)
                        .blur(radius: shallowBlurRadius)
                        .mask(
                            RadialGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .clear, location: 0.62),
                                    .init(color: .black.opacity(0.45), location: 0.80),
                                    .init(color: .black.opacity(0.88), location: 0.96),
                                    .init(color: .black, location: 1.0),
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: portalWidth * 0.68
                            )
                        )

                    // 3. Light peripheral iris tint / alert edge flush (leaves center crisp)
                    RadialGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .clear, location: 0.66),
                            .init(color: irisRingColor.opacity(isDistracted ? 0.24 : 0.12), location: 0.86),
                            .init(color: outerIrisRimColor.opacity(isDistracted ? 0.42 : 0.24), location: 1.0),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: portalWidth * 0.68
                    )
                    .frame(width: portalWidth, height: portalHeight)

                    // 4. Subtle top-left glass corner sheen
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .center
                    )
                    .frame(width: portalWidth, height: portalHeight)

                    // 5. Crisp monitor frame border
                    boxShape
                        .strokeBorder(
                            isDistracted ? Color.abyssAlert.opacity(0.75) : irisRingColor.opacity(0.42),
                            lineWidth: 1.5
                        )
                }
                .clipShape(boxShape)
                .transition(.scale(scale: 0.84).combined(with: .opacity))
            }

            // Unified timeline drives both independent eye motion/blinks and book page-flipping
            TimelineView(.animation(minimumInterval: 0.055)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let motion = eyeMotion(at: t)
                let eyeScale = cameraEnabled ? (sentinelEyeSize / readingEyeSize) : 1.0
                let bookFlip = pageFlipProgress(at: t)

                ZStack {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#181512").opacity(cameraEnabled ? 0.68 : 0.0))
                            .frame(width: readingEyeSize + 10, height: readingEyeSize + 10)

                        AbyssEyeView(
                            gazeState: motion.gazeState,
                            yawDeg: motion.yaw,
                            pitchDeg: motion.pitch,
                            size: readingEyeSize,
                            isJoyful: portalTapSquished,
                            isResting: false,
                            isBlinking: motion.isBlinking,
                            irisStyleId: irisStyleId,
                            paused: false,
                            angerLevel: isDistracted ? max(2, angerLevel) : max(1, angerLevel),
                            trembleIntensity: isDistracted ? 0.72 : 0.0,
                            showGroundShadow: false,
                            interactiveSquish: false
                        )
                    }
                    .frame(width: readingEyeSize, height: readingEyeSize)
                    .scaleEffect(
                        x: eyeScale * (portalTapSquished ? 1.18 : 1.0),
                        y: eyeScale * (portalTapSquished ? 0.78 : 1.0),
                        anchor: .center
                    )
                    .shadow(
                        color: Color.black.opacity(cameraEnabled ? 0.24 : 0.08),
                        radius: cameraEnabled ? 5 : 7,
                        y: 2
                    )
                    .position(
                        x: cameraEnabled ? (sentinelEyeSize * 0.5 - 4) : (portalWidth * 0.5),
                        y: (cameraEnabled ? (sentinelEyeSize * 0.5 - 4) : (portalHeight * 0.36)) + hopArcOffset + (portalTapSquished ? 3 : 0)
                    )
                    .animation(.spring(response: 0.24, dampingFraction: 0.50), value: portalTapSquished)

                    // Raised Open Book (with page flip) or Tablet positioned IN FRONT of lower eyeball
                    if !cameraEnabled {
                        Group {
                            if focusMode == .handheld {
                                AbyssMiniTablet(
                                    width: readingEyeSize * 0.96,
                                    accentColor: irisRingColor,
                                    scrollPhase: (t + phaseOffset) * 0.55
                                )
                            } else {
                                AbyssMiniOpenBook(
                                    width: readingEyeSize * 1.02,
                                    accentColor: irisRingColor,
                                    flipProgress: bookFlip
                                )
                            }
                        }
                        .position(x: portalWidth * 0.5, y: portalHeight * 0.67)
                        .transition(.scale(scale: 0.65).combined(with: .opacity))
                    }
                }
            }
        }
        .frame(width: portalWidth, height: portalHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isDistracted else { return }
            let token = UUID()
            portalSquishToken = token
            AbyssHapticsAndAudioEngine.shared.playTapSquishBoing(enabled: hapticsEnabled)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.50)) {
                portalTapSquished = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) {
                guard portalSquishToken == token else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.56)) {
                    portalTapSquished = false
                }
            }
        }
        .animation(.spring(response: 0.50, dampingFraction: 0.60), value: cameraEnabled)
        .onChange(of: cameraEnabled) { _ in
            withAnimation(.easeOut(duration: 0.16)) {
                hopArcOffset = -22
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.52)) {
                    hopArcOffset = 0
                }
            }
        }
    }

    private func pageFlipProgress(at t: TimeInterval) -> Double {
        let cycle = 3.0 / max(0.75, cadence)
        let norm = ((t + phaseOffset).truncatingRemainder(dividingBy: cycle)) / cycle
        guard norm > 0.45 else { return 0.0 }
        return min(1.0, (norm - 0.45) / 0.55)
    }

    private func eyeMotion(at t: TimeInterval) -> (yaw: Double, pitch: Double, gazeState: GazeState, isJoyful: Bool, isBlinking: Bool) {
        if isDistracted {
            return (
                yaw: 8.0 + sin(t * 5.0) * 16.0,
                pitch: -3.0 + cos(t * 3.8) * 6.0,
                gazeState: .distracted,
                isJoyful: false,
                isBlinking: false
            )
        }

        // Subtle, brief micro-blinks staggered per eyeball (never constantly closed)
        let blinkInterval = 6.2 + abs(phaseOffset).truncatingRemainder(dividingBy: 1.7)
        let blinkWindow = (t + phaseOffset * 1.9).truncatingRemainder(dividingBy: blinkInterval)
        let blinking = blinkWindow < 0.09

        let lt = (t + phaseOffset) * max(0.75, cadence)

        if cameraEnabled {
            // Top-left sentry: periodically peeks sharply down-right at the user in the monitor box
            let peekCycle = lt.truncatingRemainder(dividingBy: 6.8)
            if peekCycle < 1.35 {
                // Deliberate down-right glance to check whether the user is actually focusing
                return (
                    yaw: 29.0,
                    pitch: -25.0,
                    gazeState: .drifting,
                    isJoyful: false,
                    isBlinking: blinking
                )
            } else if peekCycle >= 3.7 && peekCycle < 4.75 {
                return (
                    yaw: 24.0,
                    pitch: -21.0,
                    gazeState: .focused,
                    isJoyful: false,
                    isBlinking: blinking
                )
            }
            let yaw = 2.0 + sin(lt * 1.5) * 19.0
            let pitch = -9.5 + cos(lt * 2.1) * 4.5
            return (
                yaw: yaw,
                pitch: pitch,
                gazeState: .focused,
                isJoyful: false,
                isBlinking: blinking
            )
        } else {
            // Camera OFF: keeps eyes open peering downward (-34 deg) across the book or tablet
            let linePhase = (lt * 0.58).truncatingRemainder(dividingBy: 1.0)
            let readingYaw = linePhase < 0.80
                ? (-19.0 + (linePhase / 0.80) * 38.0)
                : (19.0 - ((linePhase - 0.80) / 0.20) * 38.0)
            let readingPitch = -34.0 + sin(lt * 2.2) * 2.5
            return (
                yaw: readingYaw,
                pitch: readingPitch,
                gazeState: .focused,
                isJoyful: false,
                isBlinking: blinking
            )
        }
    }

    @ViewBuilder
    private func portalFeedContent(image: UIImage?) -> some View {
        if let img = image {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
        } else {
            // Live simulated ambient desk-study silhouette for Simulator / offline preview
            TimelineView(.animation(minimumInterval: 0.08)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let sway = CGFloat(sin(t * 1.1) * 3.5)

                ZStack {
                    // Warm late-night study room background
                    LinearGradient(
                        colors: isDistracted
                            ? [Color(hex: "#2D1215"), Color(hex: "#451A22"), Color(hex: "#180A0D")]
                            : [Color(hex: "#3E3228"), Color(hex: "#5A4738"), Color(hex: "#1E1916")],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    // Warm desk lamp bokeh behind student
                    Circle()
                        .fill(Color(hex: "#FDE68A").opacity(isDistracted ? 0.35 : 0.72))
                        .frame(width: size * 0.44, height: size * 0.44)
                        .blur(radius: size * 0.09)
                        .offset(x: -size * 0.16, y: -size * 0.15)

                    // Glowing open book / monitor reflection below
                    RoundedRectangle(cornerRadius: size * 0.06)
                        .fill(Color(hex: isDistracted ? "#EF4444" : "#FEF3C7").opacity(0.65))
                        .frame(width: size * 0.48, height: size * 0.16)
                        .offset(y: size * 0.28)
                        .blur(radius: 2)

                    // Focused student silhouette (head + shoulders + tiny phone glow if distracted)
                    VStack(spacing: size * 0.025) {
                        Circle()
                            .fill(Color(hex: "#231B16"))
                            .frame(width: size * 0.20, height: size * 0.20)
                            .offset(x: isDistracted ? 6 : sway * 0.4, y: isDistracted ? 5 : 0)

                        Capsule()
                            .fill(Color(hex: "#231B16"))
                            .frame(width: size * 0.38, height: size * 0.18)
                    }
                    .offset(y: size * 0.07)

                    if isDistracted {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(hex: "#60A5FA").opacity(0.85))
                            .frame(width: size * 0.09, height: size * 0.15)
                            .rotationEffect(.degrees(12))
                            .offset(x: size * 0.12, y: size * 0.08)
                    }
                }
            }
        }
    }
}

/// Open-book prop facing TOWARD the reading eyeball: viewer sees the angled outer covers & thick fanned
/// cream pages along the top opening, with a 3D page sweeping inward toward the eyeball (`+14° -> +166°`).
struct AbyssMiniOpenBook: View {
    let width: CGFloat
    let accentColor: Color
    var flipProgress: Double = 0.0

    var body: some View {
        let h = (width * 0.46).rounded()
        let coverH = (h * 0.78).rounded()
        let halfW = (width - 2.0) * 0.5

        ZStack(alignment: .center) {
            // Subtle warm tabletop shadow under held book
            Ellipse()
                .fill(Color(hex: "#786C5C").opacity(0.22))
                .frame(width: width * 0.92, height: max(6, h * 0.28))
                .offset(y: h * 0.42)

            // 1. Open white fanned pages peeking above cover edge & opening inward (-z) toward eyeball
            HStack(spacing: 1.5) {
                fannedPageBlock(width: halfW, height: coverH, gradientColors: [Color(hex: "#FFFDF7"), Color(hex: "#F1EAE0")], borderHex: "#CFC6B6")
                    .rotation3DEffect(.degrees(-14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)

                fannedPageBlock(width: halfW, height: coverH, gradientColors: [Color(hex: "#FFFDF7"), Color(hex: "#EDE4D4")], borderHex: "#CFC6B6")
                    .rotation3DEffect(.degrees(14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
            }
            .frame(width: width, height: coverH)
            .offset(y: -h * 0.16)

            // 2. Animated 3D turning sheet sweeping +14° -> +90° (-z toward eyeball) -> +166°
            if flipProgress > 0.01 && flipProgress < 0.99 {
                let sweepDeg = 14.0 + flipProgress * 152.0
                let liftY = CGFloat(sin(flipProgress * .pi)) * (h * 0.30)
                let backSide = flipProgress > 0.5

                fannedPageBlock(
                    width: halfW,
                    height: coverH,
                    gradientColors: backSide
                        ? [Color(hex: "#FFFDF7"), Color(hex: "#EFE7D6")]
                        : [Color(hex: "#FFFFFF"), Color(hex: "#F7F1E4")],
                    borderHex: "#A89E8B"
                )
                .shadow(color: Color.black.opacity(0.20 * sin(flipProgress * .pi)), radius: 3, x: 0, y: 1)
                .rotation3DEffect(
                    .degrees(sweepDeg),
                    axis: (x: -0.22, y: 1.0, z: 0.06),
                    anchor: .leading,
                    perspective: 0.48
                )
                .offset(x: halfW * 0.5, y: -h * 0.18 - liftY)
            }

            // 3. Outer leather covers facing viewer, opening toward the eyeball (-z) in front of lower fan
            HStack(spacing: 2.0) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#8A6247"), Color(hex: "#5C3F2D")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(Color(hex: "#442B1D"), lineWidth: 1)
                    )
                    .rotation3DEffect(.degrees(-14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)

                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#8A6247"), Color(hex: "#5C3F2D")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(Color(hex: "#442B1D"), lineWidth: 1)
                    )
                    .overlay(
                        // Subtle minimalist emblem on cover
                        Circle()
                            .strokeBorder(Color(hex: "#D6B08C").opacity(0.55), lineWidth: 1)
                            .frame(width: halfW * 0.36, height: halfW * 0.36)
                    )
                    .rotation3DEffect(.degrees(14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
            }
            .frame(width: width, height: coverH)
            .offset(y: h * 0.06)

            // 4. Crisp leather book spine ridge & dangling ribbon bookmark closest to viewer
            Capsule()
                .fill(Color(hex: "#3E2B1E"))
                .frame(width: 4.5, height: coverH + 2)
                .offset(y: h * 0.06)

            Capsule()
                .fill(accentColor.opacity(0.95))
                .frame(width: 2.2, height: h * 0.42)
                .offset(y: h * 0.36)
        }
        .frame(width: width, height: h + 8)
    }

    @ViewBuilder
    private func fannedPageBlock(width: CGFloat, height: CGFloat, gradientColors: [Color], borderHex: String) -> some View {
        RoundedRectangle(cornerRadius: 2.5)
            .fill(LinearGradient(colors: gradientColors, startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: 2.5)
                    .strokeBorder(Color(hex: borderHex), lineWidth: 1.1)
            )
            .overlay(alignment: .top) {
                VStack(spacing: 2) {
                    Capsule().fill(Color(hex: "#CFC6B6")).frame(width: width * 0.78, height: 1)
                    Capsule().fill(Color(hex: "#DDD5C6")).frame(width: width * 0.72, height: 1)
                }
                .padding(.top, 2.5)
            }
            .frame(width: width, height: height)
    }
}

/// Digital tablet prop facing TOWARD the reading eyeball: metallic matte back toward viewer,
/// subtle rear lens badge, and warm screen glow spilling upward onto the reading eye.
private struct AbyssMiniTablet: View {
    let width: CGFloat
    let accentColor: Color
    var scrollPhase: Double = 0.0

    var body: some View {
        let h = (width * 0.48).rounded()
        let glowPulse = 0.28 + 0.14 * abs(sin(scrollPhase))

        ZStack {
            // Soft warm tabletop shadow under tablet
            Ellipse()
                .fill(Color(hex: "#786C5C").opacity(0.22))
                .frame(width: width * 0.90, height: max(6, h * 0.28))
                .offset(y: h * 0.44)

            // Upward screen backlight halo illuminating the reading eyeball above
            Ellipse()
                .fill(accentColor.opacity(glowPulse))
                .frame(width: width * 0.86, height: h * 0.42)
                .blur(radius: 6)
                .offset(y: -h * 0.36)

            ZStack {
                // Sleek brushed metallic tablet back shell tilted gently toward eyeball
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#E2E8F0"), Color(hex: "#94A3B8")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color(hex: "#64748B"), lineWidth: 1.2)
                    )

                // Subtle luminous screen glass edge visible along very top rim
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white.opacity(0.92))
                    .frame(width: width * 0.84, height: 2.5)
                    .offset(y: -h * 0.42)

                // Center tablet logo accent + top-corner camera bump
                Circle()
                    .fill(Color(hex: "#64748B").opacity(0.45))
                    .frame(width: width * 0.14, height: width * 0.14)

                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color(hex: "#334155"))
                    .frame(width: width * 0.13, height: width * 0.13)
                    .overlay(
                        Circle()
                            .fill(Color(hex: "#0F172A"))
                            .frame(width: width * 0.06, height: width * 0.06)
                    )
                    .offset(x: -width * 0.34, y: -h * 0.24)
            }
            .frame(width: width, height: h)
            .rotation3DEffect(.degrees(-18), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
        }
        .frame(width: width, height: h + 10)
    }
}
