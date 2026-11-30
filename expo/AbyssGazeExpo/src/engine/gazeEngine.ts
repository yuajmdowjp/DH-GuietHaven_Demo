export type PlatformType = 'DESKTOP' | 'ANDROID' | 'IOS';
export type FocusMode = 'DESK_LOCK' | 'STAND_GAZE' | 'HANDHELD';
export type GazeState = 'FOCUSED' | 'DRIFTING' | 'DISTRACTED';
export type DynamicIslandStatus = 'FOCUSING' | 'GAZE_DRIFT_WARN' | 'SHIELD_LOCKED';

export interface InterventionCommand {
  action: string;
  accent_hex: string;
  required_gaze_return_sec: number;
  dynamic_island_status: DynamicIslandStatus | null;
  reason: string;
}

export interface GazeAnalysisResult {
  gazeState: GazeState;
  focusScore: number;
  oppressionLevel: number;
  reason: string;
  accentHex: string;
}

export interface UnlockEvaluation {
  unlocked: boolean;
  remainingSeconds: number;
  message: string;
}

export interface Vector3D {
  x: number;
  y: number;
  z: number;
}

export interface ReadingAppOption {
  bundleId: string;
  label: string;
}

export const READING_APP_OPTIONS: ReadingAppOption[] = [
  { bundleId: 'com.apple.iBooks', label: 'Apple Books' },
  { bundleId: 'com.amazon.Lassen', label: 'Kindle' },
  { bundleId: 'io.readwise.reader', label: 'Readwise Reader' },
  { bundleId: 'notion.id', label: 'Notion' },
  { bundleId: 'com.readdle.PDFExpert5', label: 'PDF Expert' },
];

export const DEFAULT_BLOCKED_APPS = [
  'com.burbn.instagram',
  'com.zhiliaoapp.musically',
  'com.google.ios.youtube',
  'com.atebits.Tweetie2',
];

export const GAZE_COLORS: Record<GazeState, string> = {
  FOCUSED: '#38BDF8',
  DRIFTING: '#FF6B35',
  DISTRACTED: '#EF4444',
};

export function computeGyroMagnitude(x: number, y: number, z: number): number {
  return Math.sqrt(x * x + y * y + z * z);
}

export function computeGravityTiltDeg(current: Vector3D, baseline: Vector3D): number {
  const normCur = Math.sqrt(current.x * current.x + current.y * current.y + current.z * current.z);
  const normBase = Math.sqrt(baseline.x * baseline.x + baseline.y * baseline.y + baseline.z * baseline.z);
  if (normCur < 1e-4 || normBase < 1e-4) return 0;
  const dot = (current.x * baseline.x + current.y * baseline.y + current.z * baseline.z) / (normCur * normBase);
  const clamped = Math.min(1, Math.max(-1, dot));
  return (Math.acos(clamped) * 180) / Math.PI;
}

export function isFlatOnDesk(g: Vector3D): boolean {
  const norm = Math.sqrt(g.x * g.x + g.y * g.y + g.z * g.z);
  if (norm < 1e-4) return false;
  return Math.abs(g.z) / norm >= 0.91;
}

export function computeGravityDirectionalDeg(
  current: Vector3D,
  baseline: Vector3D
): { tiltYawDeg: number; tiltPitchDeg: number } {
  const tiltYawDeg = Math.min(45, Math.max(-45, (current.x - baseline.x) * 65));
  const tiltPitchDeg = Math.min(45, Math.max(-45, (current.y - baseline.y) * 65));
  return { tiltYawDeg, tiltPitchDeg };
}

export function analyzeGazeMetrics(
  yawDeg: number,
  pitchDeg: number,
  foregroundApp: string | null,
  blockedApps: string[],
  gyroMagRadS = 0,
  tiltDeltaDeg = 0,
  faceDetected = true,
  accelDeltaG = 0,
  focusMode: FocusMode = 'STAND_GAZE',
  allowedReadingApps: string[] = [],
  eyeCount = 2
): GazeAnalysisResult {
  if (foregroundApp === 'APP_SWITCHED_AWAY') {
    return {
      gazeState: 'DISTRACTED',
      focusScore: 10,
      oppressionLevel: 3,
      reason: '偵測到切換至其他前景或背景程式，請專心！',
      accentHex: GAZE_COLORS.DISTRACTED,
    };
  }

  if (focusMode === 'HANDHELD' && foregroundApp && allowedReadingApps.length > 0) {
    if (!allowedReadingApps.includes(foregroundApp)) {
      return {
        gazeState: 'DISTRACTED',
        focusScore: 15,
        oppressionLevel: 3,
        reason: `手持閱讀模式僅允許白名單閱讀軟體，偵測到開啟：${foregroundApp}`,
        accentHex: GAZE_COLORS.DISTRACTED,
      };
    }
  }

  if (foregroundApp && blockedApps.includes(foregroundApp)) {
    return {
      gazeState: 'DISTRACTED',
      focusScore: 15,
      oppressionLevel: 3,
      reason: `偵測到開啟黑名單分心 App：${foregroundApp}`,
      accentHex: GAZE_COLORS.DISTRACTED,
    };
  }

  // Mode 1: DESK_LOCK uses gyroscope/tilt/pickup only (no camera)
  if (focusMode === 'DESK_LOCK') {
    if (tiltDeltaDeg >= 10.0 || gyroMagRadS >= 0.95 || accelDeltaG >= 0.22) {
      const score = Math.max(
        12,
        Math.round(100 - tiltDeltaDeg * 2.1 - gyroMagRadS * 12.0 - accelDeltaG * 40.0)
      );
      return {
        gazeState: 'DISTRACTED',
        focusScore: score,
        oppressionLevel: 3,
        reason: `偵測到拿起或移動手機（傾角 ${tiltDeltaDeg.toFixed(1)}° · Gyro ${gyroMagRadS.toFixed(2)} rad/s）`,
        accentHex: GAZE_COLORS.DISTRACTED,
      };
    }
    const score = Math.max(60, min100(Math.round(100 - tiltDeltaDeg * 0.8 - gyroMagRadS * 4.0)));
    return {
      gazeState: 'FOCUSED',
      focusScore: score,
      oppressionLevel: 0,
      reason: '桌面靜置監控中',
      accentHex: GAZE_COLORS.FOCUSED,
    };
  }

  // Modes 2 & 3 (STAND_GAZE / HANDHELD): YOLO Eye/Gaze ONLY — phone movement is completely ignored!
  if (!faceDetected) {
    return {
      gazeState: 'DISTRACTED',
      focusScore: 18,
      oppressionLevel: 3,
      reason: 'YOLO 未偵測到使用者臉部（離席或未面向書本／螢幕）',
      accentHex: GAZE_COLORS.DISTRACTED,
    };
  }

  const absYaw = Math.abs(yawDeg);
  if (focusMode === 'STAND_GAZE') {
    if (absYaw > 32.0 || pitchDeg < -44.0 || (eyeCount === 0 && absYaw > 20.0)) {
      const score = Math.max(12, Math.round(100 - absYaw * 1.4 - Math.abs(pitchDeg) * 0.9));
      return {
        gazeState: 'DISTRACTED',
        focusScore: score,
        oppressionLevel: 3,
        reason: `YOLO 偵測視線離開書本與螢幕（Yaw=${yawDeg.toFixed(1)}°, Pitch=${pitchDeg.toFixed(1)}°）`,
        accentHex: GAZE_COLORS.DISTRACTED,
      };
    }
    if (absYaw > 22.0 || pitchDeg < -34.0 || pitchDeg > 20.0) {
      const score = Math.max(45, Math.round(100 - absYaw * 1.1 - Math.abs(pitchDeg) * 0.8));
      return {
        gazeState: 'DRIFTING',
        focusScore: score,
        oppressionLevel: 1,
        reason: `YOLO 偵測眼神開始飄移（Yaw=${yawDeg.toFixed(1)}°, Pitch=${pitchDeg.toFixed(1)}°）`,
        accentHex: GAZE_COLORS.DRIFTING,
      };
    }
    const score = Math.max(55, min100(Math.round(100 - absYaw * 0.45 - Math.abs(pitchDeg) * 0.25)));
    return {
      gazeState: 'FOCUSED',
      focusScore: score,
      oppressionLevel: 0,
      reason: `YOLO 鎖定雙眼（${eyeCount} 眼）專注看著書本／螢幕`,
      accentHex: GAZE_COLORS.FOCUSED,
    };
  }

  // HANDHELD mode: eye gaze focused on reading app / screen
  if (absYaw > 30.0 || pitchDeg < -32.0 || (eyeCount === 0 && absYaw > 18.0)) {
    const score = Math.max(12, Math.round(100 - absYaw * 1.4 - Math.abs(pitchDeg) * 1.1));
    return {
      gazeState: 'DISTRACTED',
      focusScore: score,
      oppressionLevel: 3,
      reason: `YOLO 偵測眼睛已偏離閱讀螢幕（Yaw=${yawDeg.toFixed(1)}°, Pitch=${pitchDeg.toFixed(1)}°）`,
      accentHex: GAZE_COLORS.DISTRACTED,
    };
  }
  if (absYaw > 18.0 || pitchDeg < -22.0 || pitchDeg > 18.0) {
    const score = Math.max(45, Math.round(100 - absYaw * 1.1 - Math.abs(pitchDeg) * 0.9));
    return {
      gazeState: 'DRIFTING',
      focusScore: score,
      oppressionLevel: 1,
      reason: `YOLO 偵測眼球視線轉動偏移（Yaw=${yawDeg.toFixed(1)}°, Pitch=${pitchDeg.toFixed(1)}°）`,
      accentHex: GAZE_COLORS.DRIFTING,
    };
  }

  const score = Math.max(55, min100(Math.round(100 - absYaw * 0.45 - Math.abs(pitchDeg) * 0.35)));
  return {
    gazeState: 'FOCUSED',
    focusScore: score,
    oppressionLevel: 0,
    reason: `YOLO 鎖定雙眼（${eyeCount} 眼）專注閱讀中`,
    accentHex: GAZE_COLORS.FOCUSED,
  };
}

function min100(v: number): number {
  return Math.min(100, v);
}

export function buildInterventionCommand(
  platform: PlatformType,
  gazeState: GazeState,
  unlockSeconds: number,
  reason: string
): InterventionCommand {
  if (gazeState === 'FOCUSED') {
    return {
      action: 'NONE',
      accent_hex: GAZE_COLORS.FOCUSED,
      required_gaze_return_sec: 0.0,
      dynamic_island_status: platform === 'IOS' ? 'FOCUSING' : null,
      reason,
    };
  }

  if (gazeState === 'DRIFTING') {
    return {
      action: 'VISUAL_WARNING',
      accent_hex: GAZE_COLORS.DRIFTING,
      required_gaze_return_sec: 0.0,
      dynamic_island_status: platform === 'IOS' ? 'GAZE_DRIFT_WARN' : null,
      reason,
    };
  }

  if (platform === 'ANDROID') {
    return {
      action: 'ANDROID_SYSTEM_ALERT_WINDOW',
      accent_hex: GAZE_COLORS.DISTRACTED,
      required_gaze_return_sec: unlockSeconds,
      dynamic_island_status: null,
      reason: `${reason}；已下發 SYSTEM_ALERT_WINDOW 全螢幕覆蓋層指令。`,
    };
  }

  if (platform === 'IOS') {
    return {
      action: 'IOS_SCREEN_TIME_SHIELD',
      accent_hex: GAZE_COLORS.DISTRACTED,
      required_gaze_return_sec: unlockSeconds,
      dynamic_island_status: 'SHIELD_LOCKED',
      reason: `${reason}；已觸發 Screen Time ManagedSettings 護盾並啟動 YOLO 視線回歸檢核。`,
    };
  }

  return {
    action: 'DESKTOP_FULLSCREEN_EYE_ALERT',
    accent_hex: GAZE_COLORS.DISTRACTED,
    required_gaze_return_sec: unlockSeconds,
    dynamic_island_status: null,
    reason: `${reason}；已觸發桌面端深淵之眼血紅壓迫警示。`,
  };
}

export function evaluateUnlockChallenge(
  sustainedGazeSeconds: number,
  requiredSeconds: number,
  verified: boolean
): UnlockEvaluation {
  if (!verified) {
    return {
      unlocked: false,
      remainingSeconds: requiredSeconds,
      message: '請回到專注視線／位置，方能解除警告。',
    };
  }
  if (sustainedGazeSeconds >= requiredSeconds) {
    return {
      unlocked: true,
      remainingSeconds: 0.0,
      message: `已穩定專注滿 ${requiredSeconds.toFixed(1)} 秒，恢復專注。`,
    };
  }
  const remaining = Math.round((requiredSeconds - sustainedGazeSeconds) * 100) / 100;
  return {
    unlocked: false,
    remainingSeconds: remaining,
    message: `持續穩定注視中，尚需 ${remaining.toFixed(1)} 秒。`,
  };
}

export function getAngerLevelForElapsedSec(elapsedSec: number): number {
  if (elapsedSec < 5.8) return 1;
  if (elapsedSec < 10.2) return 2;
  if (elapsedSec < 13.4) return 3;
  return 4;
}

export function getPenaltyUnlockSeconds(angerLevel: number): number {
  const clamped = Math.min(4, Math.max(1, Math.round(angerLevel)));
  switch (clamped) {
    case 1:
      return 3.0;
    case 2:
      return 6.0;
    case 3:
      return 10.0;
    default:
      return 15.0;
  }
}

export function requiresPettingToCalm(angerLevel: number): boolean {
  return Math.round(angerLevel) >= 3;
}

export function isIncrementalSlideMotion(
  prev: { x: number; y: number } | null,
  cur: { x: number; y: number },
  minStepPx = 6
): boolean {
  if (!prev) return false;
  return Math.hypot(cur.x - prev.x, cur.y - prev.y) >= minStepPx;
}

export function getCoolingAngerLevel(peakAnger: number, recoveryProgress: number): number {
  const clampedPeak = Math.min(4, Math.max(1, Math.round(peakAnger)));
  const remaining = Math.max(0, 1 - Math.max(0, Math.min(1, recoveryProgress)));
  return Math.max(1, Math.min(clampedPeak, Math.ceil(remaining * clampedPeak)));
}
