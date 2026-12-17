import ARKit
import AVFoundation
import Combine
import CoreImage
import CoreML
import Foundation
import UIKit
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
    @Published private(set) var coFocusPortalCaptureEnabled: Bool = false
    @Published private(set) var latestCoFocusThumbnailImage: UIImage? = nil
    @Published private(set) var latestCoFocusJpegBase64: String? = nil

    private var arSession: ARSession?
    private var captureSession: AVCaptureSession?
    private let videoQueue = DispatchQueue(label: "com.abyssgaze.edge.yolo")
    private let frameThrottler = VisionFrameThrottler()
    private let coFocusPortalEncoder = CoFocusThumbnailEncoder()
    private let orientationHolder = InterfaceOrientationHolder()
    private var coreMLVisionModel: VNCoreMLModel?

    @Published private(set) var interfaceOrientation: UIInterfaceOrientation = .portrait

    override init() {
        super.init()
        refreshInterfaceOrientationFromScenes()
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
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDeviceOrientationChanged),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleDeviceOrientationChanged() {
        syncWindowSceneGeometryToDeviceOrientationIfNeeded()
        refreshInterfaceOrientationFromScenes()
    }

    func syncWindowSceneGeometryToDeviceOrientationIfNeeded() {
        let target: UIInterfaceOrientation
        let mask: UIInterfaceOrientationMask
        switch UIDevice.current.orientation {
        case .landscapeLeft:
            target = .landscapeRight
            mask = .landscapeRight
        case .landscapeRight:
            target = .landscapeLeft
            mask = .landscapeLeft
        case .portrait:
            target = .portrait
            mask = .portrait
        default:
            // Preserve horizontal/vertical layout when laid flat (.faceUp/.faceDown) or .unknown
            return
        }

        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
        else { return }

        if scene.effectiveGeometry.interfaceOrientation != target {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }

    func refreshInterfaceOrientationFromScenes() {
        let sceneOrientation = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .effectiveGeometry.interfaceOrientation

        if let sceneOrientation, sceneOrientation.isLandscape {
            updateInterfaceOrientation(sceneOrientation)
            return
        }

        switch UIDevice.current.orientation {
        case .landscapeLeft:
            updateInterfaceOrientation(.landscapeRight)
        case .landscapeRight:
            updateInterfaceOrientation(.landscapeLeft)
        case .portrait:
            updateInterfaceOrientation(.portrait)
        case .portraitUpsideDown:
            updateInterfaceOrientation(.portraitUpsideDown)
        default:
            if let sceneOrientation {
                updateInterfaceOrientation(sceneOrientation)
            }
        }
    }

    func updateInterfaceOrientation(_ orientation: UIInterfaceOrientation) {
        guard orientation != .unknown else { return }
        if interfaceOrientation != orientation {
            interfaceOrientation = orientation
        }
        orientationHolder.set(orientation)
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
        refreshInterfaceOrientationFromScenes()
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

    func setCoFocusPortalCapture(enabled: Bool) {
        coFocusPortalCaptureEnabled = enabled
        coFocusPortalEncoder.setEnabled(enabled)
        if enabled {
            if !isTrackingActive && isCameraAvailable {
                startFrontCameraEdgeSession(modeTitle: "共學瞳孔視界開啟中")
            }
        } else {
            latestCoFocusThumbnailImage = nil
            latestCoFocusJpegBase64 = nil
        }
    }

    func stopTracking() {
        guard !coFocusPortalCaptureEnabled else {
            // Keep lightweight portal camera alive if user opted into Co-Focus camera supervision
            return
        }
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
    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let uiOrientation = orientationHolder.current
        let exifOrientation = AbyssGazeOrientationHelper.frontCameraExifOrientation(for: uiOrientation)
        if let encoded = coFocusPortalEncoder.encodeIfReady(pixelBuffer: frame.capturedImage, orientation: exifOrientation) {
            Task { @MainActor in
                self.latestCoFocusThumbnailImage = encoded.image
                self.latestCoFocusJpegBase64 = encoded.base64
            }
        }
        guard let faceAnchor = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first else {
            Task { @MainActor in
                self.faceDetected = false
                self.eyeCount = 0
            }
            return
        }

        // Map world-space face pose into the active screen-aligned camera coordinate frame
        // so turning Stand Mode sideways (landscapeLeft / landscapeRight) keeps yaw & pitch accurate.
        let viewMatrix = frame.camera.viewMatrix(for: uiOrientation)
        let faceInView = simd_mul(viewMatrix, faceAnchor.transform)
        let pitchRad = asin(max(-1.0, min(1.0, Double(faceInView.columns.2.y))))
        let yawRad = atan2(Double(faceInView.columns.2.x), Double(faceInView.columns.2.z))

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
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let exifOrientation = AbyssGazeOrientationHelper.frontCameraExifOrientation(for: orientationHolder.current)
        if let encoded = coFocusPortalEncoder.encodeIfReady(pixelBuffer: pixelBuffer, orientation: exifOrientation) {
            Task { @MainActor in
                self.latestCoFocusThumbnailImage = encoded.image
                self.latestCoFocusJpegBase64 = encoded.base64
            }
        }
        guard frameThrottler.shouldProcessFrame(minInterval: 0.28) else { return }

        if let yoloModel = coreMLVisionModelHolder(from: self) {
            let req = VNCoreMLRequest(model: yoloModel)
            req.imageCropAndScaleOption = .scaleFill
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: exifOrientation, options: [:])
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
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: exifOrientation, options: [:])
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

private final class CoFocusThumbnailEncoder: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled: Bool = false
    private var lastEncode = Date.distantPast
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    func setEnabled(_ value: Bool) {
        lock.lock()
        enabled = value
        if !value {
            lastEncode = Date.distantPast
        }
        lock.unlock()
    }

    func encodeIfReady(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation = .leftMirrored,
        minInterval: TimeInterval = 0.9
    ) -> (image: UIImage, base64: String)? {
        lock.lock()
        let isOn = enabled
        let now = Date()
        guard isOn, now.timeIntervalSince(lastEncode) >= minInterval else {
            lock.unlock()
            return nil
        }
        lastEncode = now
        lock.unlock()

        let oriented = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        let extent = oriented.extent
        let side = min(extent.width, extent.height)
        guard side > 16 else { return nil }
        let cropRect = CGRect(
            x: extent.midX - side / 2,
            y: extent.midY - side / 2,
            width: side,
            height: side
        )
        let targetSide: CGFloat = 192
        let scale = targetSide / side
        let cropped = oriented
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY)
                .scaledBy(x: scale, y: scale))
        let outRect = CGRect(x: 0, y: 0, width: targetSide, height: targetSide)
        guard let cg = ciContext.createCGImage(cropped, from: outRect) else { return nil }
        let img = UIImage(cgImage: cg)
        guard let jpeg = img.jpegData(compressionQuality: 0.42) else { return nil }
        return (img, jpeg.base64EncodedString())
    }
}

enum AbyssGazeOrientationHelper {
    static func frontCameraExifOrientation(for orientation: UIInterfaceOrientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .landscapeLeft:
            return .upMirrored
        case .landscapeRight:
            return .downMirrored
        case .portraitUpsideDown:
            return .rightMirrored
        default:
            return .leftMirrored
        }
    }

    static func isLandscape(_ orientation: UIInterfaceOrientation) -> Bool {
        orientation == .landscapeLeft || orientation == .landscapeRight
    }
}

private final class InterfaceOrientationHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var orientation: UIInterfaceOrientation = .portrait

    var current: UIInterfaceOrientation {
        lock.lock()
        defer { lock.unlock() }
        return orientation
    }

    func set(_ newValue: UIInterfaceOrientation) {
        lock.lock()
        orientation = newValue
        lock.unlock()
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
