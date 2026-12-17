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

export type DistractionTrigger = 'appSwitch' | 'deskPickup' | 'whitelistViolation' | 'gazeAway';

export type IrisSkinId = 'classic_amber' | 'cosmic_nebula' | 'mecha_gold';
export type PersonalityId = 'drill_sergeant' | 'tsundere_supervisor' | 'gentle_mentor';

export interface IrisSkinMeta {
  id: IrisSkinId;
  title: string;
  requirementText: string;
  requiredMinutes: number;
}

export const IRIS_CATALOG: readonly IrisSkinMeta[] = [
  { id: 'classic_amber', title: '經典琥珀', requirementText: '初始契約贈禮', requiredMinutes: 0 },
  { id: 'cosmic_nebula', title: '深海星雲', requirementText: '累積 60m 或連勝 3 天', requiredMinutes: 60 },
  { id: 'mecha_gold', title: '機械金瞳', requirementText: '累積 180m（零破戒通關）', requiredMinutes: 180 },
];

export const PERSONALITY_OPTIONS: readonly { id: PersonalityId; title: string }[] = [
  { id: 'drill_sergeant', title: '毒舌教官' },
  { id: 'tsundere_supervisor', title: '傲嬌監督' },
  { id: 'gentle_mentor', title: '溫柔伴讀' },
];

export function getTriggerKindForReason(reason: string): DistractionTrigger {
  if (reason.includes('切換')) return 'appSwitch';
  if (reason.includes('拿起') || reason.includes('移動')) return 'deskPickup';
  if (reason.includes('閱讀軟體')) return 'whitelistViolation';
  return 'gazeAway';
}

export function getDynamicSpeechBubble(
  trigger: DistractionTrigger,
  angerLevel: number,
  distractionCount: number,
  hourOfDay: number,
  personality: PersonalityId = 'tsundere_supervisor',
  taskTitle?: string
): string {
  const clampedAnger = Math.min(4, Math.max(1, Math.round(angerLevel)));
  const isLateNight = hourOfDay >= 23 || hourOfDay < 5;
  const cleanGoal = taskTitle?.trim() ?? '';

  if (cleanGoal.length > 0 && clampedAnger <= 2) {
    if (personality === 'drill_sergeant') {
      return trigger === 'deskPickup'
        ? `放回手機！你的【${cleanGoal}】還沒達標！`
        : `別想逃避【${cleanGoal}】！視線立刻歸位！`;
    }
    if (personality === 'gentle_mentor') {
      return `先回來顧著【${cleanGoal}】好嗎，我在這裡陪你`;
    }
    if (trigger === 'appSwitch') {
      return `為了滑這幾秒手機，要放著【${cleanGoal}】不管嗎？`;
    }
    return trigger === 'deskPickup'
      ? `別碰手機，【${cleanGoal}】還在等著你收尾`
      : `才看一眼就走神？【${cleanGoal}】還沒結束呢`;
  }

  if (personality === 'drill_sergeant') {
    if (clampedAnger >= 4) return '全軍集合！給我滑動撫摸消氣！';
    if (clampedAnger === 3) return `偷懶第 ${Math.max(1, distractionCount)} 次！手給我動起來！`;
    if (trigger === 'deskPickup') return '誰準你拿手機的！立刻放回！';
    return isLateNight ? '別在深夜當逃兵，快滾回來！' : '視線歸位！現在立刻回來！';
  }

  if (personality === 'gentle_mentor') {
    if (clampedAnger >= 4) return '我有點著急了，回來輕輕撫摸好嗎';
    if (clampedAnger === 3) return '已經離開一下囉，滑動安撫我吧';
    if (trigger === 'deskPickup') return '先把手機放回桌上深呼吸喔';
    return isLateNight ? '夜深了，專心收尾早點休息吧' : '別分心太久，我們繼續一起努力';
  }

  if (clampedAnger >= 4) {
    if (isLateNight) return '都深夜了，快摸我結束去睡';
    return distractionCount >= 3 ? '別再滑了！快來摸我消氣' : '氣到發抖了！快撫摸消氣';
  }

  if (clampedAnger === 3) {
    if (trigger === 'deskPickup') return '放下手機！回來摸我消氣';
    if (distractionCount >= 2) return `第 ${distractionCount} 次破戒，必須撫摸了`;
    return '盯緊沒用啦，快滑動消氣';
  }

  switch (trigger) {
    case 'deskPickup':
      if (clampedAnger === 2) return '手放開！別再拿起手機';
      return distractionCount >= 2 ? '手又癢啦？快放回桌上' : '抓到拿起手機囉';
    case 'whitelistViolation':
      return clampedAnger >= 2 ? '這不在閱讀白名單裡' : '禁止開分心軟體喔';
    case 'appSwitch':
      if (isLateNight && clampedAnger === 1) return '深夜偷滑最傷神，快回來';
      if (clampedAnger === 2) return '超過 5.8 秒囉，快切回';
      return distractionCount >= 2 ? `又切出去！第 ${distractionCount} 次抓包` : '偷看會加罰，快回來專注';
    case 'gazeAway':
      if (isLateNight) return '累了就合眼歇息，別發呆';
      return clampedAnger >= 2 ? '眼神跑太遠囉，快回來看' : '眼神飄走囉，回來盯書本';
  }
}

export function buildGoalReflectionReason(
  baseReason: string,
  taskTitle?: string,
  shortDistractedSec = 10
): string {
  const cleanGoal = taskTitle?.trim() ?? '';
  if (!cleanGoal) return baseReason;
  return `為了滑這 ${shortDistractedSec} 秒手機，要放著【${cleanGoal}】不管嗎？（${baseReason}）`;
}

export function getSelfRestraintPraise(personality: PersonalityId, taskTitle?: string): string {
  const cleanGoal = taskTitle?.trim() ?? '';
  const suffix = cleanGoal ? `，我們繼續守著【${cleanGoal}】` : '';
  switch (personality) {
    case 'drill_sergeant':
      return `算你懸崖勒馬！克制住了就繼續前進 👀${suffix}`;
    case 'gentle_mentor':
      return `太棒了，剛拿起來就自己放回去了，繼續加油 👀${suffix}`;
    default:
      return `算你克制住了，繼續加油 👀${suffix}`;
  }
}

export function getNoteResonanceWhisper(personality: PersonalityId): string {
  switch (personality) {
    case 'drill_sergeant':
      return '筆記速度不錯，繼續保持這個節奏 👀';
    case 'gentle_mentor':
      return '有看到你在認真翻頁作筆記喔，陪著你呢 💛';
    default:
      return '哼…有看到你在認真翻書做筆記啦 📖';
  }
}

export interface FocusSessionRecord {
  id: string;
  taskTitle: string;
  modeId: FocusMode;
  modeTitle: string;
  targetMinutes: number;
  actualMinutes: number;
  completionStatus: 'COMPLETED' | 'ABORTED';
  averageFocusScore: number;
  distractionCount: number;
  xpEarned: number;
  createdAtIso: string;
}

export interface AbyssUserProfile {
  streakDays: number;
  lastCompletedDayKey: string | null;
  totalFocusMinutes: number;
  bondXp: number;
  weeklyForgivenessPasses: number;
  forgivenessWeekKey: string | null;
  equippedIrisId: IrisSkinId;
  unlockedIrisIds: IrisSkinId[];
  personalityId: PersonalityId;
  lastActiveSessionAtIso: string | null;
  sessionHistory: FocusSessionRecord[];
}

export const PRESET_DURATIONS_MIN = [15, 25, 45, 90] as const;
export const MAX_WEEKLY_FORGIVENESS_PASSES = 2;
export const BLINK_BREAK_SECONDS = 60;
export const FORGIVENESS_WINDOW_SECONDS = 90;
export const DROWSY_ABSENCE_MS = 3 * 24 * 3600 * 1000;

export class FocusHeadResonanceDetector {
  private samples: { yaw: number; tsMs: number }[] = [];
  private lastTriggeredMs = 0;

  reset(): void {
    this.samples = [];
    this.lastTriggeredMs = 0;
  }

  ingest(
    yawDeg: number,
    gazeState: GazeState,
    isResting: boolean,
    isDistractedLock: boolean,
    nowMs = Date.now()
  ): boolean {
    if (gazeState !== 'FOCUSED' || isResting || isDistractedLock) {
      this.samples = [];
      return false;
    }
    this.samples.push({ yaw: yawDeg, tsMs: nowMs });
    this.samples = this.samples.filter((s) => nowMs - s.tsMs <= 2800);
    if (this.samples.length < 5) return false;
    if (nowMs - this.lastTriggeredMs < 10000) return false;

    let cumulativeTravel = 0;
    let directionReversals = 0;
    let prevSign = 0;

    for (let i = 1; i < this.samples.length; i += 1) {
      const delta = this.samples[i].yaw - this.samples[i - 1].yaw;
      cumulativeTravel += Math.abs(delta);
      if (Math.abs(delta) >= 1.8) {
        const sign = delta > 0 ? 1 : -1;
        if (prevSign !== 0 && sign !== prevSign) {
          directionReversals += 1;
        }
        prevSign = sign;
      }
    }

    if (cumulativeTravel >= 12.0 && directionReversals >= 2) {
      this.lastTriggeredMs = nowMs;
      this.samples = [];
      return true;
    }
    return false;
  }
}

export function buildReflectiveNarrative(
  profile: AbyssUserProfile,
  latestRecord?: FocusSessionRecord | null,
  now = new Date()
): string {
  const records = profile.sessionHistory ?? [];
  const personality = profile.personalityId;

  const isLateHour = (iso: string) => {
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return false;
    const hr = d.getHours();
    return hr >= 23 || hr < 5;
  };
  const isEarlyHour = (iso: string) => {
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return false;
    const hr = d.getHours();
    return hr >= 5 && hr < 9;
  };

  let consecutiveLate = 0;
  for (let i = 0; i < records.length; i += 1) {
    if (records[i].completionStatus === 'COMPLETED' && isLateHour(records[i].createdAtIso)) {
      consecutiveLate += 1;
    } else {
      break;
    }
  }
  const effectiveLate =
    latestRecord && latestRecord.completionStatus === 'COMPLETED' && consecutiveLate >= 2
      ? consecutiveLate
      : now.getHours() >= 23 || now.getHours() < 5
        ? Math.max(consecutiveLate, latestRecord ? 2 : 0)
        : consecutiveLate;

  if (effectiveLate >= 2) {
    switch (personality) {
      case 'drill_sergeant':
        return `已經連續 ${effectiveLate} 個深夜一起硬撐了，收隊補眠去吧`;
      case 'gentle_mentor':
        return `已經連續 ${effectiveLate} 個晚上陪你在深夜搶進度了，快去休息 🌙`;
      default:
        return `已經連續 ${effectiveLate} 個晚上跟你在深夜搶進度了，快去休息`;
    }
  }

  let consecutiveEarly = 0;
  for (let i = 0; i < records.length; i += 1) {
    if (records[i].completionStatus === 'COMPLETED' && isEarlyHour(records[i].createdAtIso)) {
      consecutiveEarly += 1;
    } else {
      break;
    }
  }
  if (consecutiveEarly >= 2) {
    return personality === 'drill_sergeant'
      ? `連續 ${consecutiveEarly} 天清晨點名準時開讀，自律表現合格！`
      : `已經連續 ${consecutiveEarly} 個早晨並肩開工了，今天也穩穩前進 ☀️`;
  }

  const refTitle = latestRecord?.taskTitle?.trim() || records[0]?.taskTitle?.trim() || '';
  if (refTitle && refTitle !== '深淵專注契約') {
    const sameGoalCount = records.filter((r) => r.taskTitle.trim() === refTitle).length;
    if (sameGoalCount >= 2) {
      return personality === 'drill_sergeant'
        ? `為了啃下【${refTitle}】已經拼戰 ${sameGoalCount} 輪，這場也給我拿下來！`
        : `這已經是我們第 ${sameGoalCount} 次一起守護【${refTitle}】囉 ✨`;
    }
  }

  if (latestRecord && latestRecord.completionStatus === 'COMPLETED' && latestRecord.distractionCount === 0) {
    return personality === 'gentle_mentor'
      ? '這場零破戒過關了，安靜陪你衝刺的感覺真好 💛'
      : '零破戒收官！看來這次是真的有進入心流狀態嘛 👁️';
  }

  if (profile.lastActiveSessionAtIso) {
    const lastMs = new Date(profile.lastActiveSessionAtIso).getTime();
    if (!Number.isNaN(lastMs) && now.getTime() - lastMs >= DROWSY_ABSENCE_MS) {
      return '好久沒一起盯著進度了… 這次就讓我繼續看著你完成吧 💤';
    }
  }

  if (profile.streakDays >= 3) {
    return `並肩連勝第 ${profile.streakDays} 天！我們已經習慣彼此的節奏了 🔥`;
  }
  return personality === 'drill_sergeant'
    ? '隨時準備好上戰場，報上任務我就替你盯緊四方'
    : '寫下這回合想守住的目標，我會安靜在一旁看著你 📖';
}

export interface CoFocusPeer {
  memberId: string;
  displayName: string;
  equippedIrisId: IrisSkinId;
  focusMode?: FocusMode;
  cameraEnabled: boolean;
  mood: 'IDLE' | 'ANGRY';
  angerLevel: number;
  distractedSec: number;
  focusScore: number;
  cheersCount: number;
}

export function buildEightPeerSquad(
  myIrisId: IrisSkinId,
  existingPeerDistracted = false
): CoFocusPeer[] {
  return [
    {
      memberId: 'peer_xiaoyu',
      displayName: '小宇 · 盟友',
      equippedIrisId: 'cosmic_nebula',
      focusMode: 'STAND_GAZE',
      cameraEnabled: true,
      mood: existingPeerDistracted ? 'ANGRY' : 'IDLE',
      angerLevel: existingPeerDistracted ? 3 : 1,
      distractedSec: existingPeerDistracted ? 14 : 0,
      focusScore: existingPeerDistracted ? 76 : 97,
      cheersCount: 1,
    },
    {
      memberId: 'peer_lin',
      displayName: '阿霖 · 高微戰友',
      equippedIrisId: 'classic_amber',
      focusMode: 'DESK_LOCK',
      cameraEnabled: false,
      mood: 'IDLE',
      angerLevel: 1,
      distractedSec: 0,
      focusScore: 95,
      cheersCount: 0,
    },
    {
      memberId: 'peer_momo',
      displayName: 'Momo · 夜讀',
      equippedIrisId: 'mecha_gold',
      focusMode: 'HANDHELD',
      cameraEnabled: false,
      mood: 'IDLE',
      angerLevel: 1,
      distractedSec: 0,
      focusScore: 98,
      cheersCount: 2,
    },
    {
      memberId: 'peer_kai',
      displayName: '凱文 · 計網衝刺',
      equippedIrisId: 'classic_amber',
      focusMode: 'STAND_GAZE',
      cameraEnabled: true,
      mood: 'IDLE',
      angerLevel: 1,
      distractedSec: 0,
      focusScore: 92,
      cheersCount: 0,
    },
    {
      memberId: 'peer_yuna',
      displayName: 'Yuna · 論文室',
      equippedIrisId: 'cosmic_nebula',
      focusMode: 'HANDHELD',
      cameraEnabled: false,
      mood: 'IDLE',
      angerLevel: 1,
      distractedSec: 0,
      focusScore: 94,
      cheersCount: 1,
    },
    {
      memberId: 'peer_zen',
      displayName: '阿哲 · 刷題組',
      equippedIrisId: 'mecha_gold',
      focusMode: 'DESK_LOCK',
      cameraEnabled: false,
      mood: 'IDLE',
      angerLevel: 1,
      distractedSec: 0,
      focusScore: 91,
      cheersCount: 0,
    },
    {
      memberId: 'peer_chloe',
      displayName: 'Chloe · 多益',
      equippedIrisId: myIrisId === 'mecha_gold' ? 'classic_amber' : 'mecha_gold',
      focusMode: 'STAND_GAZE',
      cameraEnabled: true,
      mood: 'IDLE',
      angerLevel: 1,
      distractedSec: 0,
      focusScore: 96,
      cheersCount: 3,
    },
  ];
}

export function selectSpotlightPeers(
  peers: CoFocusPeer[],
  selectedId: string | null
): CoFocusPeer[] {
  if (peers.length === 0) return [];
  const chosen: CoFocusPeer[] = [];
  const pushUnique = (peer?: CoFocusPeer) => {
    if (!peer || chosen.some((p) => p.memberId === peer.memberId)) return;
    chosen.push(peer);
  };

  for (const p of peers) {
    if (p.mood === 'ANGRY') {
      pushUnique(p);
      if (chosen.length === 2) return chosen;
    }
  }
  if (selectedId) {
    pushUnique(peers.find((p) => p.memberId === selectedId));
  }
  const targetCount = peers.length >= 2 ? 2 : 1;
  for (const p of peers) {
    if (chosen.length >= targetCount) break;
    pushUnique(p);
  }
  return chosen;
}

export function selectSatellitePeers(
  peers: CoFocusPeer[],
  spotlightPeers: CoFocusPeer[]
): CoFocusPeer[] {
  const spotIds = new Set(spotlightPeers.map((p) => p.memberId));
  return peers.filter((p) => !spotIds.has(p.memberId));
}

export function sanitizeRoomCodeInput(raw: string): string {
  return raw.replace(/[^0-9]/g, '').slice(0, 4);
}

export function isValidRoomCode(code: string): boolean {
  return /^[0-9]{4}$/.test(code);
}

const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '::1', '[::1]']);

export function validateBackendBaseUrl(
  rawUrl: string,
  allowLoopbackDebugHttp = typeof __DEV__ !== 'undefined' ? Boolean(__DEV__) : true
): string | null {
  const trimmed = rawUrl.trim();
  if (!trimmed) return null;
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    return null;
  }
  if (parsed.username || parsed.password || parsed.search || parsed.hash) {
    return null;
  }
  const proto = parsed.protocol.toLowerCase();
  const hostname = parsed.hostname.toLowerCase();
  if (!hostname) return null;
  if (proto === 'https:') {
    // Valid TLS origin
  } else if (proto === 'http:') {
    if (!allowLoopbackDebugHttp || !LOOPBACK_HOSTS.has(hostname)) {
      return null;
    }
  } else {
    return null;
  }
  const normalizedPath = parsed.pathname.replace(/\/+$/, '');
  return `${proto}//${parsed.host}${normalizedPath === '/' ? '' : normalizedPath}`;
}

export function sanitizeCoFocusJpegBase64(raw?: string | null): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 200_000) return null;
  const commaIdx = trimmed.indexOf(',');
  const payload =
    commaIdx >= 0 && trimmed.slice(0, commaIdx).toLowerCase().startsWith('data:image/jpeg;base64')
      ? trimmed.slice(commaIdx + 1).trim()
      : trimmed;
  if (!payload || payload.length > 200_000) return null;
  // Require valid base64 encoding starting with JPEG magic bytes FF D8 FF ("/9j/")
  if (!payload.startsWith('/9j/')) return null;
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(payload) || payload.length % 4 !== 0) {
    return null;
  }
  return payload;
}

export function clampSyncedTargetMinutes(minutes: number): number {
  return Math.min(120, Math.max(5, Math.round(minutes)));
}

export function isExpiredSyncedStart(
  targetMinutes: number,
  startedAtIso?: string | null,
  nowMs = Date.now()
): boolean {
  if (!startedAtIso) return true;
  const parsed = Date.parse(startedAtIso);
  if (!Number.isFinite(parsed)) return true;
  if (parsed - nowMs > 300_000) return true;
  return computeSyncedRemainingSeconds(clampSyncedTargetMinutes(targetMinutes), startedAtIso, nowMs) < 15;
}

export function computeSyncedRemainingSeconds(
  targetMinutes: number,
  startedAtIso?: string | null,
  nowMs = Date.now()
): number {
  const clampedMin = Math.min(240, Math.max(1, Math.round(targetMinutes)));
  const totalSec = clampedMin * 60;
  if (!startedAtIso) return totalSec;
  const parsed = Date.parse(startedAtIso);
  if (!Number.isFinite(parsed)) return totalSec;
  const elapsed = Math.max(0, Math.floor((nowMs - parsed) / 1000));
  return Math.max(0, totalSec - elapsed);
}

export function createDefaultProfile(now = new Date()): AbyssUserProfile {
  return {
    streakDays: 0,
    lastCompletedDayKey: null,
    totalFocusMinutes: 0,
    bondXp: 0,
    weeklyForgivenessPasses: MAX_WEEKLY_FORGIVENESS_PASSES,
    forgivenessWeekKey: getIsoWeekKey(now),
    equippedIrisId: 'classic_amber',
    unlockedIrisIds: ['classic_amber'],
    personalityId: 'tsundere_supervisor',
    lastActiveSessionAtIso: null,
    sessionHistory: [],
  };
}

export function isProfileDrowsy(profile: AbyssUserProfile, now = new Date()): boolean {
  if (!profile.lastActiveSessionAtIso) return false;
  const lastMs = Date.parse(profile.lastActiveSessionAtIso);
  if (!Number.isFinite(lastMs)) return false;
  return now.getTime() - lastMs >= DROWSY_ABSENCE_MS;
}

export function refreshUnlockedIrises(profile: AbyssUserProfile): AbyssUserProfile {
  const unlocked = new Set<IrisSkinId>(profile.unlockedIrisIds ?? ['classic_amber']);
  unlocked.add('classic_amber');
  if (profile.totalFocusMinutes >= 60 || profile.streakDays >= 3) {
    unlocked.add('cosmic_nebula');
  }
  const hasCleanWin = (profile.sessionHistory ?? []).some(
    (s) => s.completionStatus === 'COMPLETED' && s.distractionCount === 0
  );
  if (profile.totalFocusMinutes >= 180 || (profile.streakDays >= 7 && hasCleanWin)) {
    unlocked.add('mecha_gold');
  }
  return {
    ...profile,
    equippedIrisId: profile.equippedIrisId ?? 'classic_amber',
    personalityId: profile.personalityId ?? 'tsundere_supervisor',
    unlockedIrisIds: IRIS_CATALOG.map((item) => item.id).filter((id) => unlocked.has(id)),
  };
}

export function getBondLevel(bondXp: number): number {
  return Math.max(1, 1 + Math.floor(Math.max(0, bondXp) / 150));
}

export function getDayKey(date: Date): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function getIsoWeekKey(date: Date): string {
  const d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
  const dayNum = d.getUTCDay() || 7;
  d.setUTCDate(d.getUTCDate() + 4 - dayNum);
  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  const weekNo = Math.ceil(((d.getTime() - yearStart.getTime()) / 86400000 + 1) / 7);
  return `${d.getUTCFullYear()}-W${String(weekNo).padStart(2, '0')}`;
}

export function replenishProfilePasses(
  profile: AbyssUserProfile,
  now = new Date()
): AbyssUserProfile {
  const curWeek = getIsoWeekKey(now);
  const normalized = refreshUnlockedIrises(profile);
  if (normalized.forgivenessWeekKey === curWeek) return normalized;
  return {
    ...normalized,
    forgivenessWeekKey: curWeek,
    weeklyForgivenessPasses: MAX_WEEKLY_FORGIVENESS_PASSES,
  };
}

export function calculateCompletionXp(
  targetMinutes: number,
  distractionCount: number,
  averageFocusScore: number
): number {
  const base = Math.max(15, targetMinutes * 2);
  const cleanBonus = distractionCount === 0 ? 30 : 0;
  const scoreBonus = averageFocusScore >= 90 ? 20 : averageFocusScore >= 75 ? 10 : 0;
  return base + cleanBonus + scoreBonus;
}

export function applySessionOutcome(
  profile: AbyssUserProfile,
  params: {
    taskTitle: string;
    modeId: FocusMode;
    modeTitle: string;
    targetMinutes: number;
    actualElapsedSeconds: number;
    completed: boolean;
    averageFocusScore: number;
    distractionCount: number;
  },
  now = new Date()
): { profile: AbyssUserProfile; record: FocusSessionRecord } {
  const next = { ...replenishProfilePasses(profile, now) };
  const resolvedTitle = params.taskTitle.trim() || '深淵專注契約';
  const actualMinutes = Math.max(
    params.completed ? params.targetMinutes : 0,
    Math.floor(params.actualElapsedSeconds / 60)
  );

  let xpEarned = 0;
  if (params.completed) {
    xpEarned = calculateCompletionXp(
      params.targetMinutes,
      params.distractionCount,
      params.averageFocusScore
    );
    next.bondXp += xpEarned;
    next.totalFocusMinutes += Math.max(1, params.targetMinutes);

    const today = getDayKey(now);
    const yesterdayDate = new Date(now.getTime() - 86400000);
    const yesterday = getDayKey(yesterdayDate);

    if (next.lastCompletedDayKey === today) {
      next.streakDays = Math.max(1, next.streakDays);
    } else if (next.lastCompletedDayKey === yesterday) {
      next.streakDays = Math.max(1, next.streakDays + 1);
    } else {
      next.streakDays = 1;
    }
    next.lastCompletedDayKey = today;
  }

  const record: FocusSessionRecord = {
    id: `sess-${Math.random().toString(36).slice(2, 10)}`,
    taskTitle: resolvedTitle,
    modeId: params.modeId,
    modeTitle: params.modeTitle,
    targetMinutes: params.targetMinutes,
    actualMinutes,
    completionStatus: params.completed ? 'COMPLETED' : 'ABORTED',
    averageFocusScore: Math.round(params.averageFocusScore * 10) / 10,
    distractionCount: params.distractionCount,
    xpEarned,
    createdAtIso: now.toISOString(),
  };

  next.lastActiveSessionAtIso = now.toISOString();
  next.sessionHistory = [record, ...next.sessionHistory].slice(0, 30);
  return { profile: refreshUnlockedIrises(next), record };
}

export function applyVictoryRewardStroke(
  profile: AbyssUserProfile,
  currentBonusCount: number,
  now = new Date()
): { profile: AbyssUserProfile; xpAdded: number } {
  if (currentBonusCount >= 5) {
    return { profile, xpAdded: 0 };
  }
  const base = replenishProfilePasses(profile, now);
  return {
    profile: { ...base, bondXp: base.bondXp + 5 },
    xpAdded: 5,
  };
}

export function consumeForgivenessPass(
  profile: AbyssUserProfile,
  now = new Date()
): { profile: AbyssUserProfile; granted: boolean } {
  const base = replenishProfilePasses(profile, now);
  if (base.weeklyForgivenessPasses <= 0) {
    return { profile: base, granted: false };
  }
  return {
    profile: {
      ...base,
      weeklyForgivenessPasses: base.weeklyForgivenessPasses - 1,
    },
    granted: true,
  };
}

export function formatClockMMSS(totalSec: number): string {
  const clamped = Math.max(0, Math.floor(totalSec));
  const m = Math.floor(clamped / 60);
  const s = clamped % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

export const DIAL_MIN_MINUTES = 5;
export const DIAL_MAX_MINUTES = 120;
export const DIAL_STEP_MINUTES = 5;

export function getClockwiseDialDegrees(dx: number, dy: number): number {
  let deg = (Math.atan2(dx, -dy) * 180) / Math.PI;
  if (deg < 0) deg += 360;
  return deg;
}

export function getDialAngleForMinutes(minutes: number): number {
  const clamped = Math.min(DIAL_MAX_MINUTES, Math.max(DIAL_MIN_MINUTES, minutes));
  return (clamped / DIAL_MAX_MINUTES) * 360;
}

export function snapDialMinutesForDegrees(
  deg: number,
  previousMinutes: number,
  clampCrossingBoundary: boolean
): number {
  let safeDeg = deg % 360;
  if (safeDeg < 0) safeDeg += 360;

  if (clampCrossingBoundary) {
    if (previousMinutes >= 100 && safeDeg < 75) return DIAL_MAX_MINUTES;
    if (previousMinutes <= 20 && safeDeg > 285) return DIAL_MIN_MINUTES;
  }

  const raw = (safeDeg / 360) * DIAL_MAX_MINUTES;
  if (raw >= DIAL_MAX_MINUTES - 2.5 || safeDeg >= 352.5) {
    return DIAL_MAX_MINUTES;
  }
  const stepped = Math.round(raw / DIAL_STEP_MINUTES) * DIAL_STEP_MINUTES;
  return Math.min(DIAL_MAX_MINUTES, Math.max(DIAL_MIN_MINUTES, stepped));
}

export function formatDurationTitle(minutes: number): string {
  const clamped = Math.min(DIAL_MAX_MINUTES, Math.max(DIAL_MIN_MINUTES, minutes));
  const hrs = Math.floor(clamped / 60);
  const rem = clamped % 60;
  if (hrs === 0) return `${clamped} 分鐘`;
  if (rem === 0) return `${hrs} 小時`;
  return `${hrs} 小時 ${rem} 分`;
}
