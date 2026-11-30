import CoreML
import Foundation

struct EdgeYOLOPoseEstimate: Equatable {
    let faceDetected: Bool
    let eyeCount: Int
    let yawDeg: Double
    let pitchDeg: Double
    let detail: String
}

/// Decodes raw `[1, 56, 2100]` CoreML YOLOv8n-pose output on-device into head/eye gaze metrics.
enum EdgeYOLOPoseDecoder {
    private static let numAnchors = 2100
    private static let inputSize: Float = 320.0

    static func decode(multiArray: MLMultiArray) -> EdgeYOLOPoseEstimate {
        let shape = multiArray.shape.map { $0.intValue }
        guard shape.count == 3, shape[1] >= 20, shape[2] >= 1 else {
            return EdgeYOLOPoseEstimate(
                faceDetected: false,
                eyeCount: 0,
                yawDeg: 45,
                pitchDeg: -28,
                detail: "Edge YOLO 輸出張量維度異常"
            )
        }

        let anchors = shape[2]
        let s1 = multiArray.strides[1].intValue
        let s2 = multiArray.strides[2].intValue
        let ptr = multiArray.dataPointer
        let isFloat16 = (multiArray.dataType == .float16)

        @inline(__always)
        func read(_ ch: Int, _ a: Int) -> Float {
            let offset = ch * s1 + a * s2
            if isFloat16 {
                let bits = ptr.assumingMemoryBound(to: UInt16.self)[offset]
                return halfToFloat(bits)
            }
            return ptr.assumingMemoryBound(to: Float.self)[offset]
        }

        var bestAnchor = -1
        var bestConf: Float = 0.30
        for a in 0..<anchors {
            let conf = read(4, a)
            if conf > bestConf {
                bestConf = conf
                bestAnchor = a
            }
        }

        guard bestAnchor >= 0 else {
            return EdgeYOLOPoseEstimate(
                faceDetected: false,
                eyeCount: 0,
                yawDeg: 45.0,
                pitchDeg: -28.0,
                detail: "Edge YOLO 未偵測到使用者臉部（離席或未面向書本／螢幕）"
            )
        }

        // COCO facial keypoints: 0=nose (5..7), 1=left_eye (8..10), 2=right_eye (11..13), 3=left_ear (14..16), 4=right_ear (17..19)
        let nose = (x: read(5, bestAnchor), y: read(6, bestAnchor), c: read(7, bestAnchor))
        let lEye = (x: read(8, bestAnchor), y: read(9, bestAnchor), c: read(10, bestAnchor))
        let rEye = (x: read(11, bestAnchor), y: read(12, bestAnchor), c: read(13, bestAnchor))
        let lEar = (x: read(14, bestAnchor), y: read(15, bestAnchor), c: read(16, bestAnchor))
        let rEar = (x: read(17, bestAnchor), y: read(18, bestAnchor), c: read(19, bestAnchor))

        return estimateFromKeypoints(
            nose: nose,
            leftEye: lEye,
            rightEye: rEye,
            leftEar: lEar,
            rightEar: rEar,
            frameSize: inputSize
        )
    }

    static func estimateFromKeypoints(
        nose: (x: Float, y: Float, c: Float),
        leftEye: (x: Float, y: Float, c: Float),
        rightEye: (x: Float, y: Float, c: Float),
        leftEar: (x: Float, y: Float, c: Float),
        rightEar: (x: Float, y: Float, c: Float),
        frameSize: Float = 320.0
    ) -> EdgeYOLOPoseEstimate {
        let noseOk = nose.c > 0.30
        let lEyeOk = leftEye.c > 0.30
        let rEyeOk = rightEye.c > 0.30
        let lEarOk = leftEar.c > 0.25
        let rEarOk = rightEar.c > 0.25
        let eyeCount = (lEyeOk ? 1 : 0) + (rEyeOk ? 1 : 0)

        if !noseOk && eyeCount == 0 {
            return EdgeYOLOPoseEstimate(
                faceDetected: false,
                eyeCount: 0,
                yawDeg: 42.0,
                pitchDeg: -26.0,
                detail: "Edge YOLO 僅見輪廓但未偵測到眼睛與鼻樑關鍵點"
            )
        }

        if noseOk && lEyeOk && rEyeOk {
            let eyeSpan = max(8.0, abs(leftEye.x - rightEye.x))
            let eyeMidX = (leftEye.x + rightEye.x) * 0.5
            let eyeMidY = (leftEye.y + rightEye.y) * 0.5

            let noseOffsetX = (nose.x - eyeMidX) / eyeSpan
            let noseOffsetY = (nose.y - eyeMidY) / eyeSpan

            let yawFromPose = Double(noseOffsetX) * 58.0
            let yawFromFrame = (Double(eyeMidX - frameSize * 0.5) / Double(frameSize * 0.5)) * 22.0
            let yawDeg = min(75.0, max(-75.0, yawFromPose + yawFromFrame * 0.5))

            let pitchFromPose = (0.48 - Double(noseOffsetY)) * 55.0
            let pitchFromFrame = -((Double(eyeMidY - frameSize * 0.42) / Double(frameSize * 0.5)) * 20.0)
            let pitchDeg = min(75.0, max(-75.0, pitchFromPose + pitchFromFrame * 0.5))

            let roundedYaw = (yawDeg * 10).rounded() / 10
            let roundedPitch = (pitchDeg * 10).rounded() / 10
            return EdgeYOLOPoseEstimate(
                faceDetected: true,
                eyeCount: eyeCount,
                yawDeg: roundedYaw,
                pitchDeg: roundedPitch,
                detail: String(format: "邊緣端 YOLO 鎖定雙眼（%d眼 · Yaw %.1f° · Pitch %.1f°）", eyeCount, roundedYaw, roundedPitch)
            )
        }

        let yawSign: Double = ((lEarOk && !rEarOk) || (lEyeOk && !rEyeOk)) ? 1.0 : -1.0
        return EdgeYOLOPoseEstimate(
            faceDetected: true,
            eyeCount: eyeCount,
            yawDeg: 38.0 * yawSign,
            pitchDeg: -8.0,
            detail: "邊緣端 YOLO 偵測側臉轉頭（僅單側關鍵點可見）"
        )
    }

    static func halfToFloat(_ h: UInt16) -> Float {
        let sign = UInt32(h & 0x8000) << 16
        let exp = Int((h & 0x7C00) >> 10)
        let mant = UInt32(h & 0x03FF)
        if exp == 0 {
            if mant == 0 { return Float(bitPattern: sign) }
            var m = mant
            var e = 127 - 14
            while (m & 0x0400) == 0 {
                m <<= 1
                e -= 1
            }
            m &= 0x03FF
            let fBits = sign | (UInt32(e) << 23) | (m << 13)
            return Float(bitPattern: fBits)
        } else if exp == 31 {
            let fBits = sign | 0x7F800000 | (mant << 13)
            return Float(bitPattern: fBits)
        }
        let fBits = sign | (UInt32(exp + 112) << 23) | (mant << 13)
        return Float(bitPattern: fBits)
    }
}
