import ARKit
import AVFoundation
import Combine
import CoreML
import Foundation
import Vision

/// Provides on-device Edge Vision Gaze & Eye tracking:
/// 1) Bundled CoreML `YOLOv8nPose.mlmodelc` running locally on Neural Engine / GPU via `VNCoreMLRequest`
/// 2) Falls back to ARKit TrueDepth (`ARFaceTrackingConfiguration`) or Apple `VNDetectFaceRectanglesRequest` if model is absent.
@MainActor
final class ARKitGazeTracker: NSObject, ObservableObject {
    @Published private(set) var isARKitSupported: Bool = ARFaceTrackingConfiguration.isSupported
    @Published private(set) var isCameraAvailable: Bool = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil
    @Published private(set) var isTrackingActive: Bool = false
    @Published private(set) var liveYawDeg: Double = 0.0
    @Published private(set) var livePitchDeg: Double = 0.0
    @Published private(set) var faceDetected: Bool = true
    @Published private(set) var eyeCount: Int = 2
    @Published private(set) var trackingModeLabel: String = "待機中"

    private var arSession: ARSession?
    private var captureSession: AVCaptureSession?
    private let videoQueue = DispatchQueue(label: "com.abyssgaze.edge.yolo")
    private let frameThrottler = VisionFrameThrottler()
    private var coreMLVisionModel: VNCoreMLModel?

    override init() {
        super.init()
        loadEdgeYOLOModel()
        if coreMLVisionModel != nil && isCameraAvailable {
            trackingModeLabel = "邊緣端 CoreML YOLOv8n-Pose 就緒"
        } else if ARFaceTrackingConfiguration.isSupported {
            trackingModeLabel = "ARKit TrueDepth 視線就緒"
        } else if isCameraAvailable {
            trackingModeLabel = "前置相機 Vision 人臉就緒"
        } else {
            trackingModeLabel = "無可用實體相機（模擬器模式）"
        }
    }

    private func loadEdgeYOLOModel() {
        guard let url = Bundle.main.url(forResource: "YOLOv8nPose", withExtension: "mlmodelc") else {
            return
        }
        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        if let mlModel = try? MLModel(contentsOf: url, configuration: cfg),
           let vnModel = try? VNCoreMLModel(for: mlModel) {
            coreMLVisionModel = vnModel
        }
    }

    func startTracking() {
        if coreMLVisionModel != nil && isCameraAvailable {
            startFrontCameraEdgeSession(modeTitle: "邊緣端 CoreML YOLOv8n-Pose 追蹤中")
            return
        }

        if ARFaceTrackingConfiguration.isSupported {
            let session = arSession ?? ARSession()
            session.delegate = self
            let config = ARFaceTrackingConfiguration()
            config.isLightEstimationEnabled = false
            session.run(config, options: [.resetTracking, .removeExistingAnchors])
            self.arSession = session
            self.isTrackingActive = true
            self.trackingModeLabel = "ARKit TrueDepth 追蹤中"
            return
        }

        guard isCameraAvailable else {
            isTrackingActive = false
            trackingModeLabel = "無可用實體相機（模擬器模式）"
            return
        }

        startFrontCameraEdgeSession(modeTitle: "Apple Vision 前置人臉追蹤中")
    }

    func stopTracking() {
        arSession?.pause()
        let cap = captureSession
        videoQueue.async {
            cap?.stopRunning()
        }
        isTrackingActive = false
        faceDetected = true
        eyeCount = 2
    }

    private func startFrontCameraEdgeSession(modeTitle: String) {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.trackingModeLabel = "未授權相機權限"
                    self.isTrackingActive = false
                    return
                }
                self.configureCaptureSession(modeTitle: modeTitle)
            }
        }
    }

    private func configureCaptureSession(modeTitle: String) {
        let session = AVCaptureSession()
        session.sessionPreset = .medium
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            trackingModeLabel = "無法初始化前置相機"
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(output) {
            session.addOutput(output)
        }
        self.captureSession = session
        self.isTrackingActive = true
        self.trackingModeLabel = modeTitle
        videoQueue.async {
            session.startRunning()
        }
    }
}

extension ARKitGazeTracker: ARSessionDelegate {
    nonisolated func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        guard let faceAnchor = anchors.compactMap({ $0 as? ARFaceAnchor }).first else {
            Task { @MainActor in
                self.faceDetected = false
                self.eyeCount = 0
            }
            return
        }

        let t = faceAnchor.transform
        let pitchRad = asin(max(-1.0, min(1.0, -Double(t.columns.2.y))))
        let yawRad = atan2(Double(t.columns.2.x), Double(t.columns.2.z))

        let yawDeg = (yawRad * 180.0 / .pi).clamped(to: -90.0...90.0)
        let pitchDeg = (pitchRad * 180.0 / .pi).clamped(to: -90.0...90.0)

        Task { @MainActor in
            self.faceDetected = faceAnchor.isTracked
            self.eyeCount = faceAnchor.isTracked ? 2 : 0
            self.liveYawDeg = yawDeg
            self.livePitchDeg = pitchDeg
        }
    }
}

extension ARKitGazeTracker: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard frameThrottler.shouldProcessFrame(minInterval: 0.28) else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        if let yoloModel = coreMLVisionModelHolder(from: self) {
            let req = VNCoreMLRequest(model: yoloModel)
            req.imageCropAndScaleOption = .scaleFill
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .leftMirrored, options: [:])
            try? handler.perform([req])

            if let obs = req.results?.first as? VNCoreMLFeatureValueObservation,
               let arr = obs.featureValue.multiArrayValue {
                let estimate = EdgeYOLOPoseDecoder.decode(multiArray: arr)
                Task { @MainActor in
                    self.faceDetected = estimate.faceDetected
                    self.eyeCount = estimate.eyeCount
                    self.liveYawDeg = estimate.yawDeg
                    self.livePitchDeg = estimate.pitchDeg
                    self.trackingModeLabel = estimate.detail
                }
                return
            }
        }

        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .leftMirrored, options: [:])
        try? handler.perform([request])

        guard let face = request.results?.first else {
            Task { @MainActor in
                self.faceDetected = false
                self.eyeCount = 0
                self.liveYawDeg = 42.0
                self.livePitchDeg = -25.0
            }
            return
        }

        let yawDeg = ((face.yaw?.doubleValue ?? 0.0) * 180.0 / .pi).clamped(to: -90.0...90.0)
        let centerY = Double(face.boundingBox.midY)
        let pitchDeg = ((centerY - 0.5) * 60.0).clamped(to: -90.0...90.0)

        Task { @MainActor in
            self.faceDetected = true
            self.eyeCount = 2
            self.liveYawDeg = yawDeg
            self.livePitchDeg = pitchDeg
        }
    }

    nonisolated private func coreMLVisionModelHolder(from tracker: ARKitGazeTracker) -> VNCoreMLModel? {
        // CoreML model is initialized once on init before camera callbacks begin
        MainActor.assumeIsolated { tracker.coreMLVisionModel }
    }
}

private final class VisionFrameThrottler: @unchecked Sendable {
    private var lastSample = Date.distantPast

    func shouldProcessFrame(minInterval: TimeInterval = 0.28) -> Bool {
        let now = Date()
        guard now.timeIntervalSince(lastSample) >= minInterval else { return false }
        lastSample = now
        return true
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
