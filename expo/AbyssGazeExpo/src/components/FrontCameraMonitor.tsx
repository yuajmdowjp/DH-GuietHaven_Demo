import { CameraView, useCameraPermissions } from 'expo-camera';
import React, { useEffect, useRef, useState } from 'react';
import { Platform, StyleSheet, Text, TouchableOpacity, View } from 'react-native';
import {
  DynamicIslandStatus,
  GazeState,
  InterventionCommand,
  validateBackendBaseUrl,
} from '../engine/gazeEngine';

export interface CameraFrameTelemetry {
  faceDetected: boolean;
  eyeCount: number;
  estimatedYawDeg: number;
  estimatedPitchDeg: number;
  visionDetail: string;
  gazeState: GazeState;
  focusScore: number;
  oppressionLevel: number;
  intervention: InterventionCommand;
  dynamicIslandStatus: DynamicIslandStatus | null;
}

interface FrontCameraMonitorProps {
  enabled: boolean;
  isSessionActive: boolean;
  headless?: boolean;
  allowCloudFrameUpload?: boolean;
  backendUrl: string;
  backendOnline: boolean;
  sessionId: string | null;
  sessionToken?: string | null;
  gyroMagRadS: number;
  tiltDeltaDeg: number;
  accelDeltaG: number;
  onFrameAnalyzed: (result: CameraFrameTelemetry) => void;
  onBackendError: () => void;
}

export const FrontCameraMonitor: React.FC<FrontCameraMonitorProps> = ({
  enabled,
  isSessionActive,
  headless = false,
  allowCloudFrameUpload = false,
  backendUrl,
  backendOnline,
  sessionId,
  sessionToken = null,
  gyroMagRadS,
  tiltDeltaDeg,
  accelDeltaG,
  onFrameAnalyzed,
  onBackendError,
}) => {
  const [permission, requestPermission] = useCameraPermissions();
  const [cameraReady, setCameraReady] = useState(false);
  const [statusText, setStatusText] = useState('前置相機就緒（隱私防線：預設不上傳影格）');
  const cameraRef = useRef<CameraView | null>(null);
  const busyRef = useRef(false);

  const sensorRef = useRef({ gyroMagRadS, tiltDeltaDeg, accelDeltaG });
  sensorRef.current = { gyroMagRadS, tiltDeltaDeg, accelDeltaG };

  useEffect(() => {
    if (!enabled || !isSessionActive || !cameraReady || !permission?.granted) {
      return;
    }
    if (!allowCloudFrameUpload) {
      setStatusText('隱私保護中：影格僅留端側（未啟用雲端解析）');
      return;
    }
    const safeBackendUrl = validateBackendBaseUrl(backendUrl);
    if (!backendOnline || !safeBackendUrl || !sessionId || !sessionToken || sessionId.startsWith('local-')) {
      setStatusText('相機就緒（未連 FastAPI CV 時由陀螺儀守護）');
      return;
    }

    const timer = setInterval(async () => {
      if (busyRef.current || !cameraRef.current) return;
      busyRef.current = true;
      try {
        const pic = await cameraRef.current.takePictureAsync({
          quality: 0.25,
          base64: true,
          shutterSound: false,
        });
        if (!pic?.base64 || pic.base64.length > 1_400_000) return;
        const res = await fetch(`${safeBackendUrl}/api/v1/telemetry/frame`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${sessionToken}`,
          },
          body: JSON.stringify({
            session_id: sessionId,
            platform: Platform.OS === 'android' ? 'ANDROID' : 'IOS',
            image_base64: pic.base64,
            gyro_mag_rad_s: sensorRef.current.gyroMagRadS,
            tilt_delta_deg: sensorRef.current.tiltDeltaDeg,
            accel_delta_g: sensorRef.current.accelDeltaG,
          }),
        });
        if (!res.ok) {
          onBackendError();
          return;
        }
        const data = await res.json();
        setStatusText(data.vision_detail);
        onFrameAnalyzed({
          faceDetected: data.face_detected,
          eyeCount: data.eye_count,
          estimatedYawDeg: data.estimated_yaw_deg,
          estimatedPitchDeg: data.estimated_pitch_deg,
          visionDetail: data.vision_detail,
          gazeState: data.gaze_state,
          focusScore: data.focus_score,
          oppressionLevel: data.oppression_level,
          intervention: data.intervention,
          dynamicIslandStatus: data.intervention?.dynamic_island_status ?? null,
        });
      } catch {
        onBackendError();
      } finally {
        busyRef.current = false;
      }
    }, 1200);

    return () => clearInterval(timer);
  }, [
    allowCloudFrameUpload,
    backendOnline,
    backendUrl,
    cameraReady,
    enabled,
    isSessionActive,
    onBackendError,
    onFrameAnalyzed,
    permission?.granted,
    sessionId,
    sessionToken,
  ]);

  if (!enabled) return null;

  if (!permission?.granted) {
    if (headless) return null;
    return (
      <View style={styles.permissionBox}>
        <Text style={styles.muted}>需要前置相機權限以偵測人臉與視線</Text>
        <TouchableOpacity onPress={requestPermission} style={styles.permButton}>
          <Text style={styles.permButtonText}>授權前置相機</Text>
        </TouchableOpacity>
      </View>
    );
  }

  if (headless) {
    return (
      <View style={styles.headlessWrap} pointerEvents="none">
        <CameraView
          ref={cameraRef}
          style={styles.headlessCam}
          facing="front"
          onCameraReady={() => setCameraReady(true)}
        />
      </View>
    );
  }

  return (
    <View style={styles.previewFrame}>
      <CameraView
        ref={cameraRef}
        style={styles.camera}
        facing="front"
        onCameraReady={() => setCameraReady(true)}
      />
      <View style={styles.overlayBadge}>
        <View
          style={[
            styles.liveDot,
            { backgroundColor: backendOnline ? '#22C55E' : '#F59E0B' },
          ]}
        />
        <Text style={styles.overlayText} numberOfLines={1}>
          {statusText}
        </Text>
      </View>
    </View>
  );
};

const styles = StyleSheet.create({
  headlessWrap: {
    position: 'absolute',
    width: 2,
    height: 2,
    opacity: 0.01,
    overflow: 'hidden',
  },
  headlessCam: {
    width: 2,
    height: 2,
  },
  previewFrame: {
    height: 112,
    borderRadius: 16,
    overflow: 'hidden',
    backgroundColor: '#1C1917',
    borderWidth: 1,
    borderColor: '#E5DFD3',
  },
  camera: {
    flex: 1,
  },
  overlayBadge: {
    position: 'absolute',
    left: 8,
    right: 8,
    bottom: 8,
    flexDirection: 'row',
    alignItems: 'center',
    gap: 6,
    backgroundColor: 'rgba(28, 25, 23, 0.78)',
    paddingHorizontal: 10,
    paddingVertical: 5,
    borderRadius: 999,
  },
  liveDot: {
    width: 7,
    height: 7,
    borderRadius: 4,
  },
  overlayText: {
    flex: 1,
    color: '#FFFFFF',
    fontSize: 11,
    fontWeight: '600',
  },
  permissionBox: {
    backgroundColor: '#FAF8F4',
    borderRadius: 14,
    padding: 12,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    alignItems: 'center',
    gap: 8,
  },
  permButton: {
    backgroundColor: '#2B2623',
    borderRadius: 999,
    paddingHorizontal: 14,
    paddingVertical: 7,
  },
  permButtonText: {
    color: '#FFFFFF',
    fontSize: 12,
    fontWeight: '700',
  },
  muted: {
    color: '#78716C',
    fontSize: 12,
    textAlign: 'center',
  },
});
