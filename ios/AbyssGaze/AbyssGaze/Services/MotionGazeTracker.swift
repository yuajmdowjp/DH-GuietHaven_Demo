import Combine
import CoreMotion
import Foundation

@MainActor
final class MotionGazeTracker: ObservableObject {
    @Published private(set) var isMotionAvailable: Bool = false
    @Published private(set) var isTracking: Bool = false
    @Published private(set) var gyroMagRadS: Double = 0.0
    @Published private(set) var tiltDeltaDeg: Double = 0.0
    @Published private(set) var accelDeltaG: Double = 0.0
    @Published private(set) var tiltYawDeg: Double = 0.0
    @Published private(set) var tiltPitchDeg: Double = 0.0
    @Published private(set) var isFlatResting: Bool = false

    private let motionManager = CMMotionManager()
    private var baselineGravity: CMAcceleration?
    private var latestGravity: CMAcceleration?
    private var peakGyro: (value: Double, timestamp: Date) = (0.0, .distantPast)

    init() {
        isMotionAvailable = motionManager.isDeviceMotionAvailable
    }

    func startTracking() {
        guard motionManager.isDeviceMotionAvailable else {
            isMotionAvailable = false
            isTracking = false
            return
        }
        isMotionAvailable = true
        baselineGravity = nil
        peakGyro = (0.0, .distantPast)
        motionManager.deviceMotionUpdateInterval = 0.08

        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            let g = data.gravity
            self.latestGravity = g
            if self.baselineGravity == nil {
                self.baselineGravity = g
            }

            let r = data.rotationRate
            let mag = sqrt(r.x * r.x + r.y * r.y + r.z * r.z)
            let now = Date()
            if mag >= self.peakGyro.value || now.timeIntervalSince(self.peakGyro.timestamp) > 1.2 {
                self.peakGyro = (mag, now)
            } else {
                self.peakGyro.value = max(mag, self.peakGyro.value * 0.92)
            }
            self.gyroMagRadS = (self.peakGyro.value * 100).rounded() / 100

            let ua = data.userAcceleration
            let linearMag = sqrt(ua.x * ua.x + ua.y * ua.y + ua.z * ua.z)
            self.accelDeltaG = (linearMag * 100).rounded() / 100

            if let base = self.baselineGravity {
                let normCur = sqrt(g.x * g.x + g.y * g.y + g.z * g.z)
                let normBase = sqrt(base.x * base.x + base.y * base.y + base.z * base.z)
                if normCur > 1e-4 && normBase > 1e-4 {
                    let dot = (g.x * base.x + g.y * base.y + g.z * base.z) / (normCur * normBase)
                    let clamped = min(1.0, max(-1.0, dot))
                    let deg = acos(clamped) * 180.0 / .pi
                    self.tiltDeltaDeg = (deg * 10).rounded() / 10
                    self.isFlatResting = (abs(g.z) / normCur) >= 0.91
                }
                self.tiltYawDeg = min(45.0, max(-45.0, (g.x - base.x) * 65.0))
                self.tiltPitchDeg = min(45.0, max(-45.0, (g.y - base.y) * 65.0))
            }
        }
        isTracking = true
    }

    func calibrateBaseline() {
        baselineGravity = latestGravity ?? motionManager.deviceMotion?.gravity
        peakGyro = (0.0, Date())
        gyroMagRadS = 0.0
        tiltDeltaDeg = 0.0
        accelDeltaG = 0.0
        tiltYawDeg = 0.0
        tiltPitchDeg = 0.0
    }

    func stopTracking() {
        motionManager.stopDeviceMotionUpdates()
        isTracking = false
        gyroMagRadS = 0.0
        tiltDeltaDeg = 0.0
        accelDeltaG = 0.0
        tiltYawDeg = 0.0
        tiltPitchDeg = 0.0
        baselineGravity = nil
    }
}
