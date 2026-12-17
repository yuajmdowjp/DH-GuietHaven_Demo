import CoreHaptics
import Foundation
import UIKit

/// Synchronizes tactile CoreHaptics (.ahap) waveforms (haptic-only, zero audio playback)
/// per Hoggan et al. (2008) multimodal congruence findings:
/// 1) Tap-squish soft heavy touch (0.45 / 0.20) + 0.6s elastic rebound blip (sharpness 0.65).
/// 2) Velocity- and anger-scaled micro-grain texture during Lv.3+ calming strokes.
/// 3) Restraint sparkle cue when user puts the phone flat back down cleanly within 1.5s.
@MainActor
final class AbyssHapticsAndAudioEngine {
    static let shared = AbyssHapticsAndAudioEngine()

    private var engine: CHHapticEngine?
    private var lastStrokeTextureAt: Date = .distantPast

    private let supportsHaptics: Bool

    private init() {
        supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        prepareEngineIfNeeded()
    }

    // MARK: - Pure Testable .ahap Pattern Specifications

    /// Builds the official Apple .ahap dictionary for tactile orb tap-squish + 0.6s rebound wave.
    static func tapSquishAHAPDictionary() -> [CHHapticPattern.Key: Any] {
        [
            .pattern: [
                [
                    CHHapticPattern.Key.event: [
                        CHHapticPattern.Key.eventType: CHHapticEvent.EventType.hapticTransient.rawValue,
                        CHHapticPattern.Key.time: 0.0,
                        CHHapticPattern.Key.eventParameters: [
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticIntensity.rawValue, CHHapticPattern.Key.parameterValue: 0.45],
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticSharpness.rawValue, CHHapticPattern.Key.parameterValue: 0.20],
                        ],
                    ]
                ],
                [
                    CHHapticPattern.Key.event: [
                        CHHapticPattern.Key.eventType: CHHapticEvent.EventType.hapticContinuous.rawValue,
                        CHHapticPattern.Key.time: 0.02,
                        CHHapticPattern.Key.eventDuration: 0.14,
                        CHHapticPattern.Key.eventParameters: [
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticIntensity.rawValue, CHHapticPattern.Key.parameterValue: 0.22],
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticSharpness.rawValue, CHHapticPattern.Key.parameterValue: 0.16],
                        ],
                    ]
                ],
                [
                    CHHapticPattern.Key.event: [
                        CHHapticPattern.Key.eventType: CHHapticEvent.EventType.hapticTransient.rawValue,
                        CHHapticPattern.Key.time: 0.60,
                        CHHapticPattern.Key.eventParameters: [
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticIntensity.rawValue, CHHapticPattern.Key.parameterValue: 0.24],
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticSharpness.rawValue, CHHapticPattern.Key.parameterValue: 0.65],
                        ],
                    ]
                ],
            ]
        ]
    }

    /// Computes tactile grain intensity, sharpness, and cadence interval from cooling anger level & stroke speed.
    /// Higher anger = crisper, denser grain; lower anger = softer, slower soothing texture.
    static func angerStrokeTextureParameters(
        velocityPtPerSec: Double,
        angerLevel: Int
    ) -> (intensity: Double, sharpness: Double, minIntervalSec: TimeInterval) {
        let clampedAnger = min(4, max(1, angerLevel))
        let calmFactor = Double(clampedAnger - 1) / 3.0 // 0.0 (calm Lv.1) -> 1.0 (furious Lv.4)
        let speedNorm = min(1.0, max(0.0, (velocityPtPerSec - 40.0) / 760.0))

        let intensity = min(0.55, max(0.14, 0.16 + calmFactor * 0.18 + speedNorm * 0.14))
        let sharpness = min(0.75, max(0.12, 0.14 + calmFactor * 0.34 + speedNorm * 0.16))
        // Anger drops 4 -> 1 stretch grain interval from crisp 0.085s out to gentle 0.22s
        let interval = max(0.085, 0.22 - calmFactor * 0.11 - speedNorm * 0.025)
        return (intensity, sharpness, interval)
    }

    static func angerStrokeAHAPDictionary(velocityPtPerSec: Double, angerLevel: Int) -> [CHHapticPattern.Key: Any] {
        let p = angerStrokeTextureParameters(velocityPtPerSec: velocityPtPerSec, angerLevel: angerLevel)
        return [
            .pattern: [
                [
                    CHHapticPattern.Key.event: [
                        CHHapticPattern.Key.eventType: CHHapticEvent.EventType.hapticTransient.rawValue,
                        CHHapticPattern.Key.time: 0.0,
                        CHHapticPattern.Key.eventParameters: [
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticIntensity.rawValue, CHHapticPattern.Key.parameterValue: p.intensity],
                            [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticSharpness.rawValue, CHHapticPattern.Key.parameterValue: p.sharpness],
                        ],
                    ]
                ]
            ]
        ]
    }

    // MARK: - Playback Triggers

    func playTapSquishBoing(enabled: Bool = true) {
        guard enabled else { return }
        if supportsHaptics, playAHAP(Self.tapSquishAHAPDictionary()) {
            return
        }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.72)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.60) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.42)
        }
    }

    func playAngerCalmingTextureStroke(
        velocityPtPerSec: Double,
        angerLevel: Int,
        enabled: Bool = true,
        at now: Date = Date()
    ) {
        guard enabled else { return }
        let params = Self.angerStrokeTextureParameters(velocityPtPerSec: velocityPtPerSec, angerLevel: angerLevel)
        guard now.timeIntervalSince(lastStrokeTextureAt) >= params.minIntervalSec else { return }
        lastStrokeTextureAt = now

        if supportsHaptics, playAHAP(Self.angerStrokeAHAPDictionary(velocityPtPerSec: velocityPtPerSec, angerLevel: angerLevel)) {
            return
        }
        let style: UIImpactFeedbackGenerator.FeedbackStyle = angerLevel >= 3 ? .rigid : .soft
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: CGFloat(min(1.0, params.intensity * 1.4)))
    }

    func playRestraintSparkleCue(enabled: Bool = true) {
        guard enabled else { return }
        if supportsHaptics {
            let dict: [CHHapticPattern.Key: Any] = [
                .pattern: [
                    [
                        CHHapticPattern.Key.event: [
                            CHHapticPattern.Key.eventType: CHHapticEvent.EventType.hapticTransient.rawValue,
                            CHHapticPattern.Key.time: 0.0,
                            CHHapticPattern.Key.eventParameters: [
                                [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticIntensity.rawValue, CHHapticPattern.Key.parameterValue: 0.35],
                                [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticSharpness.rawValue, CHHapticPattern.Key.parameterValue: 0.72],
                            ],
                        ]
                    ],
                    [
                        CHHapticPattern.Key.event: [
                            CHHapticPattern.Key.eventType: CHHapticEvent.EventType.hapticTransient.rawValue,
                            CHHapticPattern.Key.time: 0.11,
                            CHHapticPattern.Key.eventParameters: [
                                [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticIntensity.rawValue, CHHapticPattern.Key.parameterValue: 0.50],
                                [CHHapticPattern.Key.parameterID: CHHapticEvent.ParameterID.hapticSharpness.rawValue, CHHapticPattern.Key.parameterValue: 0.85],
                            ],
                        ]
                    ],
                ]
            ]
            if playAHAP(dict) { return }
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - Private Setup

    private func prepareEngineIfNeeded() {
        guard supportsHaptics, engine == nil else { return }
        do {
            let newEngine = try CHHapticEngine()
            newEngine.playsHapticsOnly = true
            newEngine.resetHandler = { [weak self] in
                Task { @MainActor in
                    try? self?.engine?.start()
                }
            }
            try newEngine.start()
            engine = newEngine
        } catch {
            engine = nil
        }
    }

    private func playAHAP(_ dict: [CHHapticPattern.Key: Any]) -> Bool {
        prepareEngineIfNeeded()
        guard let engine else { return false }
        do {
            try engine.start()
            let pattern = try CHHapticPattern(dictionary: dict)
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }
}
