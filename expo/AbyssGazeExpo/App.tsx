import * as Brightness from 'expo-brightness';
import { useCameraPermissions } from 'expo-camera';
import * as Haptics from 'expo-haptics';
import { activateKeepAwakeAsync, deactivateKeepAwake } from 'expo-keep-awake';
import * as Notifications from 'expo-notifications';
import { StatusBar } from 'expo-status-bar';
import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  AppState,
  AppStateStatus,
  PanResponder,
  Platform,
  SafeAreaView,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  View,
} from 'react-native';
import Svg, { Circle } from 'react-native-svg';
import { AbyssEye, MascotMood, moodFromGazeState } from './src/components/AbyssEye';
import { DynamicIslandAlertDrop } from './src/components/DynamicIslandAlertDrop';
import {
  CameraFrameTelemetry,
  FrontCameraMonitor,
} from './src/components/FrontCameraMonitor';
import { PettingGuideOverlay } from './src/components/PettingGuideOverlay';
import {
  analyzeGazeMetrics,
  DEFAULT_BLOCKED_APPS,
  FocusMode,
  GazeState,
  getAngerLevelForElapsedSec,
  getCoolingAngerLevel,
  getPenaltyUnlockSeconds,
  isIncrementalSlideMotion,
  READING_APP_OPTIONS,
  requiresPettingToCalm,
} from './src/engine/gazeEngine';
import { useMotionSensors } from './src/hooks/useMotionSensors';

type AppPhase = 'setup' | 'calibrating' | 'focusing';

interface ModeOption {
  id: FocusMode;
  title: string;
  subtitle: string;
  usesCamera: boolean;
  tag: string;
}

const FOCUS_MODES: ModeOption[] = [
  {
    id: 'DESK_LOCK',
    title: '桌面防拿模式',
    subtitle: '不開鏡頭省電！提醒專注後自動熄滅螢幕，一拿起或切出 App 立刻亮起生氣眼球。',
    usesCamera: false,
    tag: '超省電黑屏 + 陀螺儀',
  },
  {
    id: 'STAND_GAZE',
    title: '立架視線陪伴',
    subtitle: '忽略手機移動，純粹以 YOLO 辨識眼睛是否專注看著書本或螢幕。',
    usesCamera: true,
    tag: 'YOLO 讀書 / 螢幕眼神',
  },
  {
    id: 'HANDHELD',
    title: '手持閱讀專注',
    subtitle: '忽略手持晃動！允許閱讀白名單軟體，並以 YOLO 持續監控眼球視線轉動。',
    usesCamera: true,
    tag: '閱讀白名單 + YOLO 眼球',
  },
];

const CALIBRATION_MS = 200;
const DESK_SETTLE_MIN_MS = 1600;
const HOLD_TO_END_SECONDS = 2.5;
const RECOVERY_REQUIRED_SECONDS = 5.0;

Notifications.setNotificationHandler({
  handleNotification: async () => ({
    shouldShowAlert: true,
    shouldPlaySound: false,
    shouldSetBadge: false,
    shouldShowBanner: true,
    shouldShowList: true,
  }),
});

export default function App() {
  const [phase, setPhase] = useState<AppPhase>('setup');
  const [selectedMode, setSelectedMode] = useState<FocusMode>('DESK_LOCK');
  const [allowedReadingApps, setAllowedReadingApps] = useState<string[]>([
    'com.apple.iBooks',
    'com.amazon.Lassen',
  ]);
  const [allowSwitchForReading, setAllowSwitchForReading] = useState(true);
  const [showAdvanced, setShowAdvanced] = useState(false);

  const [sessionId, setSessionId] = useState<string | null>(null);
  const [cameraPermission, requestCameraPermission] = useCameraPermissions();

  // Sensor & YOLO CV State
  const [cameraYawDeg, setCameraYawDeg] = useState(0);
  const [cameraPitchDeg, setCameraPitchDeg] = useState(0);
  const [faceDetected, setFaceDetected] = useState(true);
  const [eyeCount, setEyeCount] = useState(2);

  const [gazeState, setGazeState] = useState<GazeState>('FOCUSED');
  const [joyfulMood, setJoyfulMood] = useState(false);
  const [reason, setReason] = useState('');
  const [isDistractedLock, setIsDistractedLock] = useState(false);
  const [isOledSleep, setIsOledSleep] = useState(false);
  const [isDeskSettling, setIsDeskSettling] = useState(false);
  const [showIslandAlert, setShowIslandAlert] = useState(false);
  const [islandSpeech, setIslandSpeech] = useState('快回來專注！');
  const [angerLevel, setAngerLevel] = useState(1);
  const [distractedElapsedSec, setDistractedElapsedSec] = useState(0);
  const [isPettingEye, setIsPettingEye] = useState(false);
  const [stationaryPressWarning, setStationaryPressWarning] = useState(false);
  const [recoverySeconds, setRecoverySeconds] = useState(0);
  const distractedSinceMsRef = useRef<number | null>(null);
  const peakAngerRef = useRef(1);
  const isPettingRef = useRef(false);
  const lastPetStrokeMsRef = useRef<number | null>(null);
  const lastPanPosRef = useRef<{ x: number; y: number } | null>(null);
  const petTimeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const lastPetHapticRef = useRef(0);

  // Subtle autonomous gaze drift when screen is lit & calm
  const [idleLook, setIdleLook] = useState({ yaw: 0, pitch: 0 });

  // End Focus Gesture: Long-press anywhere for 2.5s
  const [isHoldingEnd, setIsHoldingEnd] = useState(false);
  const [holdEndProgress, setHoldEndProgress] = useState(0);

  const isDistractedLockRef = useRef(false);
  isDistractedLockRef.current = isDistractedLock;
  const touchStartPosRef = useRef<{ x: number; y: number } | null>(null);
  const hasDraggedRef = useRef(false);

  const stagePanResponder = useRef(
    PanResponder.create({
      onStartShouldSetPanResponder: () => true,
      onMoveShouldSetPanResponder: () => true,
      onPanResponderGrant: (_, g) => {
        touchStartPosRef.current = { x: g.x0, y: g.y0 };
        lastPanPosRef.current = { x: g.x0, y: g.y0 };
        hasDraggedRef.current = false;
        setIsHoldingEnd(true);
      },
      onPanResponderMove: (_, g) => {
        const curX = g.moveX !== 0 || g.moveY !== 0 ? g.moveX : g.x0 + g.dx;
        const curY = g.moveX !== 0 || g.moveY !== 0 ? g.moveY : g.y0 + g.dy;
        const start = touchStartPosRef.current ?? { x: g.x0, y: g.y0 };
        const totalDist = Math.hypot(curX - start.x, curY - start.y);
        const dragFromZero = Math.hypot(g.dx, g.dy);

        if (totalDist >= 8 || dragFromZero >= 8) {
          hasDraggedRef.current = true;
          setIsHoldingEnd(false);
          setHoldEndProgress(0);
        }

        if (!isDistractedLockRef.current) return;

        const curPos = { x: curX, y: curY };
        if (!isIncrementalSlideMotion(lastPanPosRef.current, curPos, 6)) {
          lastPanPosRef.current = lastPanPosRef.current ?? curPos;
          return;
        }

        lastPanPosRef.current = curPos;
        isPettingRef.current = true;
        lastPetStrokeMsRef.current = Date.now();
        setIsPettingEye(true);
        setStationaryPressWarning(false);

        const now = Date.now();
        if (now - lastPetHapticRef.current >= 450) {
          lastPetHapticRef.current = now;
          Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
        }
        if (petTimeoutRef.current) clearTimeout(petTimeoutRef.current);
        petTimeoutRef.current = setTimeout(() => {
          isPettingRef.current = false;
          lastPetStrokeMsRef.current = null;
          setIsPettingEye(false);
          if (touchStartPosRef.current) {
            setStationaryPressWarning(true);
          }
        }, 480);
      },
      onPanResponderRelease: () => {
        if (petTimeoutRef.current) clearTimeout(petTimeoutRef.current);
        touchStartPosRef.current = null;
        lastPanPosRef.current = null;
        hasDraggedRef.current = false;
        isPettingRef.current = false;
        setIsHoldingEnd(false);
        setHoldEndProgress(0);
        setIsPettingEye(false);
        setStationaryPressWarning(false);
      },
      onPanResponderTerminate: () => {
        if (petTimeoutRef.current) clearTimeout(petTimeoutRef.current);
        touchStartPosRef.current = null;
        lastPanPosRef.current = null;
        hasDraggedRef.current = false;
        isPettingRef.current = false;
        setIsHoldingEnd(false);
        setHoldEndProgress(0);
        setIsPettingEye(false);
        setStationaryPressWarning(false);
      },
    })
  ).current;

  // Stats
  const [lastSummary, setLastSummary] = useState<{
    frames: number;
    distractions: number;
    avgScore: string;
  } | null>(null);
  const statsRef = useRef({ frames: 0, distractions: 0, scoreSum: 0 });
  const savedBrightnessRef = useRef<number | null>(null);

  // FastAPI YOLO Backend
  const [backendUrl, setBackendUrl] = useState('http://192.168.1.123:8000');
  const [backendOnline, setBackendOnline] = useState(false);

  const activeModeMeta = FOCUS_MODES.find((m) => m.id === selectedMode) ?? FOCUS_MODES[0];
  const cameraEnabled = activeModeMeta.usesCamera;

  // Motion sensors run for DESK_LOCK and temporarily while the angry Dynamic Island alert is open so the eyeball rotates with the phone.
  const motion = useMotionSensors(
    selectedMode === 'DESK_LOCK' || showIslandAlert,
    phase === 'focusing' && isOledSleep
  );
  const motionRef = useRef(motion);
  motionRef.current = motion;
  const appStateRef = useRef<AppStateStatus>('active');
  const lastStateRef = useRef<GazeState>('FOCUSED');

  const restoreBrightness = useCallback(async () => {
    try {
      if (savedBrightnessRef.current !== null) {
        await Brightness.setBrightnessAsync(savedBrightnessRef.current);
        savedBrightnessRef.current = null;
      }
    } catch {
      // Ignore on unsupported environments
    }
  }, []);

  const enterOledDim = useCallback(async () => {
    try {
      const avail = await Brightness.isAvailableAsync();
      if (avail) {
        if (savedBrightnessRef.current === null) {
          savedBrightnessRef.current = await Brightness.getBrightnessAsync();
        }
        await Brightness.setBrightnessAsync(0.01);
      }
    } catch {
      // Ignore on unsupported environments
    }
  }, []);

  const checkHealth = useCallback(async () => {
    try {
      const controller = new AbortController();
      const t = setTimeout(() => controller.abort(), 1500);
      const res = await fetch(`${backendUrl}/health`, { signal: controller.signal });
      clearTimeout(t);
      setBackendOnline(res.ok);
    } catch {
      setBackendOnline(false);
    }
  }, [backendUrl]);

  const toggleReadingApp = (bundleId: string) => {
    setAllowedReadingApps((prev) =>
      prev.includes(bundleId) ? prev.filter((x) => x !== bundleId) : [...prev, bundleId]
    );
  };

  // Instant startup (<0.3s): non-blocking backend session start + 250ms calibration
  const beginFocusFlow = async () => {
    if (cameraEnabled && !cameraPermission?.granted) {
      await requestCameraPermission();
    }
    Notifications.requestPermissionsAsync().catch(() => { });

    statsRef.current = { frames: 0, distractions: 0, scoreSum: 0 };
    setIsDistractedLock(false);
    setIsOledSleep(false);
    setShowIslandAlert(false);
    setIsDeskSettling(selectedMode === 'DESK_LOCK');
    setRecoverySeconds(0);
    setCameraYawDeg(0);
    setCameraPitchDeg(0);
    setFaceDetected(true);
    setEyeCount(2);
    setGazeState('FOCUSED');
    lastStateRef.current = 'FOCUSED';
    setJoyfulMood(false);
    setReason(
      selectedMode === 'DESK_LOCK'
          ? '請將手機放好，靜止後自動鎖定基準並熄滅螢幕'
          : 'YOLO 與陀螺儀即時監控中'
    );

    const localSid = `local-${Math.random().toString(36).slice(2, 10)}`;
    setSessionId(localSid);
    setPhase('calibrating');

    // Fire FastAPI session start asynchronously so startup is NEVER blocked by network timeout
    fetch(`${backendUrl}/api/v1/sessions/start`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        user_id: 'expo_go_mvp_user',
        platform: Platform.OS === 'android' ? 'ANDROID' : 'IOS',
        focus_mode: selectedMode,
        target_minutes: 45,
        blocked_apps: DEFAULT_BLOCKED_APPS,
        allowed_reading_apps: allowedReadingApps,
        unlock_gaze_seconds: RECOVERY_REQUIRED_SECONDS,
      }),
    })
      .then(async (res) => {
        if (res.ok) {
          const data = await res.json();
          setSessionId(data.session_id);
          setBackendOnline(true);
        }
      })
      .catch(() => setBackendOnline(false));
  };

  // Fast 200ms calibration -> enter fullscreen focus stage
  useEffect(() => {
    if (phase !== 'calibrating') return;
    const t = setTimeout(() => {
      motionRef.current.calibrateBaseline();
      setPhase('focusing');
      activateKeepAwakeAsync('abyssgaze-focus').catch(() => { });
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
    }, CALIBRATION_MS);
    return () => clearTimeout(t);
}, [phase]);

// In DESK_LOCK, wait until phone rests still after placing down, lock baseline there, then black out OLED screen
useEffect(() => {
  if (phase !== 'focusing' || selectedMode !== 'DESK_LOCK' || isDistractedLock || isOledSleep) {
    return;
  }

  setIsDeskSettling(true);
  const startedAt = Date.now();
  const poll = setInterval(() => {
    const elapsed = Date.now() - startedAt;
    if (elapsed < DESK_SETTLE_MIN_MS) return;

    const cur = motionRef.current;
    const phoneIsStill = cur.gyroPeakRadS <= 0.35 && cur.accelDeltaG <= 0.12;
    if (phoneIsStill || elapsed >= 4200) {
      clearInterval(poll);
      cur.calibrateBaseline();
      setIsDeskSettling(false);
      setIsOledSleep(true);
      enterOledDim();
    }
  }, 150);

  return () => clearInterval(poll);
}, [enterOledDim, isDistractedLock, isOledSleep, phase, selectedMode]);

const finishFocusSession = useCallback(() => {
  Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
  setIsHoldingEnd(false);
  setHoldEndProgress(0);
  setIsDistractedLock(false);
  setIsOledSleep(false);
  setIsDeskSettling(false);
  setShowIslandAlert(false);
  setAngerLevel(1);
  setDistractedElapsedSec(0);
  setIsPettingEye(false);
  setStationaryPressWarning(false);
  isPettingRef.current = false;
  lastPetStrokeMsRef.current = null;
  lastPanPosRef.current = null;
  touchStartPosRef.current = null;
  hasDraggedRef.current = false;
  distractedSinceMsRef.current = null;
  peakAngerRef.current = 1;
  deactivateKeepAwake('abyssgaze-focus').catch(() => { });
  restoreBrightness();
  const { frames, distractions, scoreSum } = statsRef.current;
  const avgScore = frames > 0 ? (scoreSum / frames).toFixed(1) : '100.0';
  setLastSummary({ frames, distractions, avgScore });
  setPhase('setup');
  Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success).catch(() => { });
}, [restoreBrightness]);

// Monitor AppState for background app switching (catches leaving to other apps)
useEffect(() => {
  if (phase !== 'focusing') return;
  const sub = AppState.addEventListener('change', (nextState: AppStateStatus) => {
    appStateRef.current = nextState;
    if (nextState === 'active') {
      Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
      if (distractedSinceMsRef.current !== null) {
        const elapsed = (Date.now() - distractedSinceMsRef.current) / 1000;
        const lv = Math.max(peakAngerRef.current, getAngerLevelForElapsedSec(elapsed));
        peakAngerRef.current = lv;
        setAngerLevel(lv);
        setDistractedElapsedSec(Math.floor(elapsed));
      }
      return;
    }
    if (nextState === 'background' || nextState === 'inactive') {
      if (selectedMode === 'HANDHELD' && allowSwitchForReading) {
        return;
      }
      const analysis = analyzeGazeMetrics(
        0,
        0,
        'APP_SWITCHED_AWAY',
        DEFAULT_BLOCKED_APPS,
        0,
        0,
        true,
        0,
        selectedMode,
        allowedReadingApps
      );
      statsRef.current.distractions += 1;
      setGazeState('DISTRACTED');
      lastStateRef.current = 'DISTRACTED';
      setIsOledSleep(false);
      restoreBrightness();
      setIsDistractedLock(true);
      setShowIslandAlert(true);
      if (distractedSinceMsRef.current === null) {
        distractedSinceMsRef.current = Date.now();
        peakAngerRef.current = 1;
        setAngerLevel(1);
        setDistractedElapsedSec(0);
      }
      const speech = '快回來專注！';
      setIslandSpeech(speech);
      setRecoverySeconds(0);
      setReason(analysis.reason);
      Haptics.notificationAsync(Haptics.NotificationFeedbackType.Error).catch(() => { });
      Notifications.cancelAllScheduledNotificationsAsync()
        .then(async () => {
          await Notifications.scheduleNotificationAsync({
            content: { title: '💢', body: speech },
            trigger: null,
          });
          // Queue escalating alerts getting faster if user stays out of app
          const delays = [
            { sec: 6, mark: '💢💢', body: '快回來專注！！' },
            { sec: 10, mark: '💢💢', body: '快回來專注！！' },
            { sec: 13, mark: '💢💢💢', body: '快回來專注！！！' },
            { sec: 15, mark: '💢💢💢', body: '快回來專注！！！' },
            { sec: 17, mark: '💢💢💢', body: '快回來專注！！！' },
          ];
          for (const d of delays) {
            await Notifications.scheduleNotificationAsync({
              content: { title: d.mark, body: d.body },
              trigger: {
                type: Notifications.SchedulableTriggerInputTypes.TIME_INTERVAL,
                seconds: d.sec,
              },
            });
          }
        })
        .catch(() => { });
    }
  });
  return () => sub.remove();
}, [allowSwitchForReading, allowedReadingApps, phase, restoreBrightness, selectedMode]);

// Pause 60fps idle eye animation during OLED sleep for maximum battery efficiency
useEffect(() => {
  if (phase !== 'focusing' || isDistractedLock || isOledSleep) return;
  const timer = setInterval(() => {
    const t = Date.now() / 1800;
    setIdleLook({
      yaw: Math.sin(t) * 8,
      pitch: Math.cos(t * 0.7) * 5,
    });
  }, 120);
  return () => clearInterval(timer);
}, [isDistractedLock, isOledSleep, phase]);

// Mode 1: Gyroscope/Accel loop; Modes 2 & 3: YOLO Eye-Focus loop (ignores phone motion!)
useEffect(() => {
  if (phase !== 'focusing' || isDistractedLock || isDeskSettling) return;
  if (selectedMode !== 'DESK_LOCK' && !backendOnline) {
    return;
  }

  const timer = setInterval(() => {
    const cur = motionRef.current;
    const isDeskMode = selectedMode === 'DESK_LOCK';

    const analysis = analyzeGazeMetrics(
      isDeskMode ? 0 : cameraYawDeg,
      isDeskMode ? 0 : cameraPitchDeg,
      null,
      DEFAULT_BLOCKED_APPS,
      isDeskMode ? cur.gyroPeakRadS : 0,
      isDeskMode ? cur.tiltDeltaDeg : 0,
      isDeskMode ? true : faceDetected,
      isDeskMode ? cur.accelDeltaG : 0,
      selectedMode,
      allowedReadingApps,
      isDeskMode ? 2 : eyeCount
    );

    statsRef.current.frames += 1;
    statsRef.current.scoreSum += analysis.focusScore;
    setGazeState(analysis.gazeState);

    if (analysis.gazeState === 'DISTRACTED') {
      statsRef.current.distractions += 1;
      setIsOledSleep(false);
      restoreBrightness();
      setIsDistractedLock(true);
      if (distractedSinceMsRef.current === null) {
        distractedSinceMsRef.current = Date.now();
        peakAngerRef.current = 1;
        setAngerLevel(1);
        setDistractedElapsedSec(0);
      }
      setRecoverySeconds(0);
      setReason(analysis.reason);
      Haptics.notificationAsync(Haptics.NotificationFeedbackType.Error).catch(() => { });
    } else if (analysis.gazeState === 'DRIFTING') {
      if (isOledSleep) {
        setIsOledSleep(false);
        restoreBrightness();
      }
      setReason(analysis.reason);
      if (lastStateRef.current !== 'DRIFTING') {
        Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => { });
      }
    } else if (!isOledSleep && selectedMode !== 'DESK_LOCK') {
      setReason('');
    }
    lastStateRef.current = analysis.gazeState;
  }, isOledSleep ? 280 : 250);

  return () => clearInterval(timer);
}, [
  allowedReadingApps,
  backendOnline,
  cameraPitchDeg,
  cameraYawDeg,
  eyeCount,
  faceDetected,
  isDeskSettling,
  isDistractedLock,
  isOledSleep,
  phase,
  restoreBrightness,
  selectedMode,
]);

// Automatic Recovery Loop when Angry Eye is awake (tight gaze OR petting eyeball)
useEffect(() => {
  if (phase !== 'focusing' || !isDistractedLock) return;

  const timer = setInterval(() => {
    const cur = motionRef.current;
    const isDeskMode = selectedMode === 'DESK_LOCK';

    if (distractedSinceMsRef.current !== null) {
      const elapsed = Math.max(0, (Date.now() - distractedSinceMsRef.current) / 1000);
      setDistractedElapsedSec(Math.floor(elapsed));
      const lvFromElapsed = getAngerLevelForElapsedSec(elapsed);
      if (lvFromElapsed > peakAngerRef.current && recoverySeconds === 0) {
        peakAngerRef.current = lvFromElapsed;
        setAngerLevel(lvFromElapsed);
      }
    }

    const motionSteady = !isDeskMode ||
      (cur.tiltDeltaDeg <= 9.0 && cur.gyroPeakRadS <= 0.7) ||
      (cur.isFlatResting && cur.gyroPeakRadS <= 0.4 && cur.accelDeltaG <= 0.12);
    const camSteady =
      isDeskMode ||
      !backendOnline ||
      (faceDetected &&
        eyeCount >= 1 &&
        Math.abs(cameraYawDeg) <= (selectedMode === 'STAND_GAZE' ? 22 : 18) &&
        cameraPitchDeg >= (selectedMode === 'STAND_GAZE' ? -34 : -22));

    const needsPet = requiresPettingToCalm(peakAngerRef.current);
    const petActive =
      isPettingRef.current ||
      (lastPetStrokeMsRef.current !== null && Date.now() - lastPetStrokeMsRef.current <= 950);
    const canCalm =
      appStateRef.current === 'active' &&
      (needsPet ? petActive : petActive || (motionSteady && camSteady));
    if (!canCalm) {
      setRecoverySeconds(0);
      return;
    }

    const requiredSec = getPenaltyUnlockSeconds(peakAngerRef.current);
    const step = 0.1;

    setRecoverySeconds((prev) => {
      const next = Math.min(requiredSec, +(prev + step).toFixed(1));
      if (next >= requiredSec) {
        if (isDeskMode) cur.calibrateBaseline();
        Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
        setIsDistractedLock(false);
        setShowIslandAlert(false);
        setAngerLevel(1);
        setDistractedElapsedSec(0);
        setIsPettingEye(false);
        setStationaryPressWarning(false);
        isPettingRef.current = false;
        lastPetStrokeMsRef.current = null;
        lastPanPosRef.current = null;
        distractedSinceMsRef.current = null;
        peakAngerRef.current = 1;
        setGazeState('FOCUSED');
        lastStateRef.current = 'FOCUSED';
        setJoyfulMood(true);
        setIsDeskSettling(isDeskMode);
        setReason(
          isDeskMode ? '表現很好，螢幕即將再次熄滅進入省電監控' : ''
        );
        Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success).catch(() => { });
        setTimeout(() => setJoyfulMood(false), 1200);
      }
      return next;
    });
  }, 100);

  return () => clearInterval(timer);
}, [
  backendOnline,
  cameraPitchDeg,
  cameraYawDeg,
  eyeCount,
  faceDetected,
  isDistractedLock,
  phase,
  recoverySeconds,
  selectedMode,
]);

// Escalate haptic pulses while user remains distracted
useEffect(() => {
  if (phase !== 'focusing' || !isDistractedLock) {
    setAngerLevel(1);
    return;
  }
  return;
}, [isDistractedLock, phase]);

useEffect(() => {
  if (phase !== 'focusing' || !isDistractedLock) return;
  const intervalMs = [3600, 2400, 1450, 900][Math.min(4, Math.max(1, angerLevel)) - 1];
  const pulseTimer = setInterval(() => {
    if (appStateRef.current === 'active' && !isPettingRef.current) {
      Haptics.notificationAsync(Haptics.NotificationFeedbackType.Error).catch(() => { });
    }
  }, intervalMs);
  return () => clearInterval(pulseTimer);
}, [angerLevel, isDistractedLock, phase]);

// Long-press anywhere for 2.5s to end fullscreen focus mode
useEffect(() => {
  if (phase !== 'focusing' || !isHoldingEnd) {
    setHoldEndProgress(0);
    return;
  }

  const startedAt = Date.now();
  const timer = setInterval(() => {
    const elapsed = (Date.now() - startedAt) / 1000;
    const pct = Math.min(1, elapsed / HOLD_TO_END_SECONDS);
    setHoldEndProgress(pct);
    if (pct >= 1) {
      clearInterval(timer);
      finishFocusSession();
    }
  }, 50);

  return () => clearInterval(timer);
}, [finishFocusSession, isHoldingEnd, phase]);

const handleCameraFrameAnalyzed = useCallback((res: CameraFrameTelemetry) => {
  setFaceDetected(res.faceDetected);
  setEyeCount(res.eyeCount);
  setCameraYawDeg(res.estimatedYawDeg);
  setCameraPitchDeg(res.estimatedPitchDeg);
}, []);

const useCam = cameraEnabled && backendOnline;
const eyeYaw =
  phase === 'focusing'
    ? useCam
      ? cameraYawDeg
      : selectedMode === 'DESK_LOCK'
        ? motion.tiltYawDeg * 1.1
        : idleLook.yaw
    : 0;
const eyePitch =
  phase === 'focusing'
    ? useCam
      ? cameraPitchDeg
      : selectedMode === 'DESK_LOCK'
        ? motion.tiltPitchDeg * 1.1
        : idleLook.pitch
    : 0;

// MARK: - Phase 2: Instant Calibration (0.25s)
if (phase === 'calibrating') {
  return (
    <View style={styles.fullscreenStage}>
      <StatusBar hidden />
      <AbyssEye gazeState="FOCUSED" yawDeg={0} pitchDeg={0} size={220} paused />
      <Text style={styles.calibratingTitle}>瞬間校正完成...</Text>
    </View>
  );
}

// MARK: - Phase 3: Pure Fullscreen Living Eye / OLED Deep-Black Sleep
if (phase === 'focusing') {
  if (isOledSleep && !isDistractedLock) {
    return (
      <View
        {...stagePanResponder.panHandlers}
        style={styles.oledBlackoutStage}
      >
        <StatusBar hidden />
        {isHoldingEnd && (
          <View style={styles.exitHintContainer} pointerEvents="none">
            <View style={[styles.exitBarTrack, { backgroundColor: 'rgba(255,255,255,0.2)' }]}>
              <View
                style={[
                  styles.exitBarFill,
                  { width: `${holdEndProgress * 100}%`, backgroundColor: '#FFFFFF' },
                ]}
              />
            </View>
            <Text style={[styles.exitWhisper, { color: 'rgba(255,255,255,0.55)' }]}>
              繼續按住以結束省電專注 ({(HOLD_TO_END_SECONDS * (1 - holdEndProgress)).toFixed(1)}s)
            </Text>
          </View>
        )}
      </View>
    );
  }

  const mood: MascotMood = joyfulMood ? 'JOYFUL' : moodFromGazeState(gazeState);
  const requiredUnlockSec = getPenaltyUnlockSeconds(peakAngerRef.current);
  const recRadius = 132;
  const recCirc = 2 * Math.PI * recRadius;
  const recProgress = requiredUnlockSec > 0 ? Math.min(1, recoverySeconds / requiredUnlockSec) : 0;
  const coolingLevel = getCoolingAngerLevel(peakAngerRef.current, recProgress);
  const ringStroke = coolingLevel >= 3 ? '#EF4444' : coolingLevel === 2 ? '#F59E0B' : '#10B981';
  const trembleIntensity = isDistractedLock
    ? Math.max(0.18, (coolingLevel / 4) * (1 - recProgress * 0.65))
    : 0;

  return (
    <View
      {...stagePanResponder.panHandlers}
      style={[
        styles.fullscreenStage,
        isDistractedLock && styles.fullscreenAngryTint,
      ]}
    >
      <StatusBar hidden />
      <DynamicIslandAlertDrop
        visible={showIslandAlert}
        speech={islandSpeech}
        yawDeg={motion.tiltYawDeg * 1.1}
        pitchDeg={motion.tiltPitchDeg * 1.1}
        angerLevel={angerLevel}
        distractedElapsedSec={distractedElapsedSec}
      />

      {/* YOLO camera only runs in camera-enabled modes (OFF in DESK_LOCK for zero battery drain) */}
      <FrontCameraMonitor
        enabled={cameraEnabled}
        isSessionActive={true}
        headless={true}
        backendUrl={backendUrl}
        backendOnline={backendOnline}
        sessionId={sessionId}
        gyroMagRadS={motion.gyroPeakRadS}
        tiltDeltaDeg={motion.tiltDeltaDeg}
        accelDeltaG={motion.accelDeltaG}
        onFrameAnalyzed={handleCameraFrameAnalyzed}
        onBackendError={() => setBackendOnline(false)}
      />

      <View
        style={styles.eyeStageCenter}
        pointerEvents="none"
      >
        {isDistractedLock && (
          <Svg width={284} height={284} style={styles.recoveryRingSvg}>
            <Circle
              cx="142"
              cy="142"
              r={recRadius}
              stroke="rgba(220, 38, 38, 0.20)"
              strokeWidth="7"
              fill="none"
            />
            <Circle
              cx="142"
              cy="142"
              r={recRadius}
              stroke={ringStroke}
              strokeWidth="7"
              fill="none"
              strokeDasharray={`${recCirc}`}
              strokeDashoffset={recCirc * (1 - recProgress)}
              strokeLinecap="round"
              rotation="-90"
              origin="142, 142"
            />
          </Svg>
        )}

        <View style={{ zIndex: 1, elevation: 1 }}>
          <AbyssEye
            gazeState={gazeState}
            moodOverride={mood}
            yawDeg={eyeYaw}
            pitchDeg={eyePitch}
            angerLevel={coolingLevel}
            isPetting={isPettingEye}
            trembleIntensity={trembleIntensity}
            size={230}
          />
        </View>

        <View style={styles.guideLayerFront} pointerEvents="none">
          <PettingGuideOverlay
            visible={isDistractedLock && !isPettingEye}
            emphasized={requiresPettingToCalm(peakAngerRef.current)}
          />
        </View>
      </View>

      <Text style={[styles.fullscreenMoodTag, isDistractedLock && { color: '#991B1B' }]}>
        [{mood}]
      </Text>

      {isDistractedLock ? (
        <View style={styles.distractNotice} pointerEvents="none">
          <Text style={styles.distractReason}>
            {requiresPettingToCalm(peakAngerRef.current)
              ? `懲罰 Lv.${peakAngerRef.current} · 氣度 Lv.${coolingLevel}（必須撫摸 ${requiredUnlockSec} 秒）`
              : `懲罰 Lv.${peakAngerRef.current} · 氣度 Lv.${coolingLevel}（解鎖需 ${requiredUnlockSec} 秒）`}
          </Text>
          <Text style={styles.distractHint}>
            {stationaryPressWarning
              ? '不能只按著不動！請跟著上方手勢左右來回滑動撫摸眼球'
              : isPettingEye
              ? `滑動撫摸消氣中... ${recoverySeconds.toFixed(1)} / ${requiredUnlockSec.toFixed(0)} 秒`
              : requiresPettingToCalm(peakAngerRef.current)
              ? `氣度達 Lv.3 以上緊盯無效！請依示範左右來回滑動 ${requiredUnlockSec.toFixed(0)} 秒`
              : recoverySeconds > 0
              ? `正在消氣 ${recoverySeconds.toFixed(1)} / ${requiredUnlockSec.toFixed(0)} 秒（緊盯或左右滑動摸摸眼球）`
              : `請緊盯或依示範左右滑動撫摸眼球滿 ${requiredUnlockSec.toFixed(0)} 秒消氣`}
          </Text>
        </View>
      ) : reason ? (
        <Text style={styles.driftWhisper}>{reason}</Text>
      ) : null}

      <View style={styles.exitHintContainer} pointerEvents="none">
        {isHoldingEnd ? (
          <View style={styles.exitBarTrack}>
            <View style={[styles.exitBarFill, { width: `${holdEndProgress * 100}%` }]} />
          </View>
        ) : null}
        <Text style={styles.exitWhisper}>
          {isHoldingEnd
            ? `繼續按住以結束專注 (${(HOLD_TO_END_SECONDS * (1 - holdEndProgress)).toFixed(1)}s)`
            : '長按螢幕任一處 2.5 秒結束專注'}
        </Text>
      </View>
    </View>
  );
}

// MARK: - Phase 1: Mode Selection Setup Screen
return (
  <SafeAreaView style={styles.safeArea}>
    <StatusBar style="dark" />
    <ScrollView contentContainerStyle={styles.setupContent}>
      <View style={styles.setupHero}>
        <AbyssEye
          gazeState="FOCUSED"
          yawDeg={motion.tiltYawDeg * 0.9}
          pitchDeg={motion.tiltPitchDeg * 0.9}
          size={128}
        />
        <Text style={styles.brandTitle}>AbyssGaze</Text>
        <Text style={styles.brandSubtitle}>選擇專注模式，啟動後進入無按鍵全螢幕／極致省電監控</Text>
      </View>

      {lastSummary && (
        <View style={styles.summaryPill}>
          <Text style={styles.summaryText}>
            上次專注：平均 {lastSummary.avgScore} 分 · 生氣抓包 {lastSummary.distractions} 次
          </Text>
        </View>
      )}

      <View style={styles.modeList}>
        {FOCUS_MODES.map((mode) => {
          const active = selectedMode === mode.id;
          return (
            <TouchableOpacity
              key={mode.id}
              onPress={() => setSelectedMode(mode.id)}
              style={[styles.modeCard, active && styles.modeCardActive]}
            >
              <View style={styles.modeHeader}>
                <Text style={styles.modeTitle}>{mode.title}</Text>
                <View style={[styles.modeTag, active && styles.modeTagActive]}>
                  <Text style={[styles.modeTagText, active && styles.modeTagTextActive]}>
                    {mode.tag}
                  </Text>
                </View>
              </View>
              <Text style={styles.modeSub}>{mode.subtitle}</Text>
            </TouchableOpacity>
          );
        })}
      </View>

      {/* Reading App Whitelist selector when HANDHELD mode is selected */}
      {selectedMode === 'HANDHELD' && (
        <View style={styles.whitelistCard}>
          <Text style={styles.whitelistTitle}>允許使用的閱讀軟體白名單</Text>
          <View style={styles.chipRow}>
            {READING_APP_OPTIONS.map((app) => {
              const picked = allowedReadingApps.includes(app.bundleId);
              return (
                <TouchableOpacity
                  key={app.bundleId}
                  onPress={() => toggleReadingApp(app.bundleId)}
                  style={[styles.chip, picked && styles.chipActive]}
                >
                  <Text style={[styles.chipText, picked && styles.chipTextActive]}>
                    {app.label}
                  </Text>
                </TouchableOpacity>
              );
            })}
          </View>
          <TouchableOpacity
            onPress={() => setAllowSwitchForReading((v) => !v)}
            style={styles.switchRow}
          >
            <Text style={styles.whitelistNote}>
              {allowSwitchForReading
                ? '☑ 允許切換至閱讀軟體（YOLO 持續監控眼球轉動）'
                : '☐ 嚴格鎖定於本畫面（切離立即亮出生氣眼球）'}
            </Text>
          </TouchableOpacity>
        </View>
      )}

      <TouchableOpacity onPress={beginFocusFlow} style={styles.startButton}>
        <Text style={styles.startButtonText}>開始全螢幕專注模式</Text>
      </TouchableOpacity>

      <TouchableOpacity
        onPress={() => setShowAdvanced((v) => !v)}
        style={styles.advancedToggle}
      >
        <Text style={styles.advancedToggleText}>
          {showAdvanced ? '收起 YOLO 後端與感測設定 ▲' : 'YOLO 後端與感測設定 ▼'}
        </Text>
      </TouchableOpacity>

      {showAdvanced && (
        <View style={styles.advancedCard}>
          <Text style={styles.advLabel}>
            陀螺儀峰值：{motion.gyroPeakRadS.toFixed(2)} rad/s · 傾角：{motion.tiltDeltaDeg.toFixed(1)}°
          </Text>
          <FrontCameraMonitor
            enabled={cameraEnabled}
            isSessionActive={false}
            backendUrl={backendUrl}
            backendOnline={backendOnline}
            sessionId={sessionId}
            gyroMagRadS={motion.gyroPeakRadS}
            tiltDeltaDeg={motion.tiltDeltaDeg}
            accelDeltaG={motion.accelDeltaG}
            onFrameAnalyzed={handleCameraFrameAnalyzed}
            onBackendError={() => setBackendOnline(false)}
          />
          <TextInput
            value={backendUrl}
            onChangeText={setBackendUrl}
            autoCapitalize="none"
            autoCorrect={false}
            style={styles.input}
            placeholder="http://192.168.1.x:8000"
            placeholderTextColor="#A8A29E"
          />
          <View style={styles.rowBetween}>
            <TouchableOpacity onPress={checkHealth} style={styles.healthBtn}>
              <Text style={styles.healthBtnText}>測試 YOLO 後端連線</Text>
            </TouchableOpacity>
            <Text style={{ color: backendOnline ? '#16A34A' : '#78716C', fontSize: 12 }}>
              {backendOnline ? 'YOLO 後端已連線' : '端側陀螺儀待命'}
            </Text>
          </View>
        </View>
      )}
    </ScrollView>
  </SafeAreaView>
);
}

const styles = StyleSheet.create({
  safeArea: {
    flex: 1,
    backgroundColor: '#F3F1EC',
  },
  setupContent: {
    padding: 20,
    gap: 14,
  },
  setupHero: {
    alignItems: 'center',
    paddingVertical: 4,
    gap: 4,
  },
  brandTitle: {
    color: '#2B2623',
    fontSize: 24,
    fontWeight: '800',
  },
  brandSubtitle: {
    color: '#78716C',
    fontSize: 12,
    textAlign: 'center',
  },
  summaryPill: {
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#E5DFD3',
    borderRadius: 999,
    paddingVertical: 8,
    paddingHorizontal: 14,
    alignSelf: 'center',
  },
  summaryText: {
    color: '#57534E',
    fontSize: 12,
    fontWeight: '600',
  },
  modeList: {
    gap: 10,
  },
  modeCard: {
    backgroundColor: '#FFFFFF',
    borderRadius: 20,
    borderWidth: 1.5,
    borderColor: '#E5DFD3',
    padding: 15,
    gap: 6,
  },
  modeCardActive: {
    borderColor: '#D97706',
    backgroundColor: '#FFFDF8',
  },
  modeHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
  },
  modeTitle: {
    color: '#2B2623',
    fontSize: 16,
    fontWeight: '800',
  },
  modeTag: {
    backgroundColor: '#F3F1EC',
    borderRadius: 999,
    paddingHorizontal: 10,
    paddingVertical: 3,
  },
  modeTagActive: {
    backgroundColor: '#FEF3C7',
  },
  modeTagText: {
    color: '#78716C',
    fontSize: 11,
    fontWeight: '700',
  },
  modeTagTextActive: {
    color: '#B45309',
  },
  modeSub: {
    color: '#78716C',
    fontSize: 12,
    lineHeight: 17,
  },
  whitelistCard: {
    backgroundColor: '#FFFFFF',
    borderRadius: 18,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 14,
    gap: 10,
  },
  whitelistTitle: {
    color: '#2B2623',
    fontSize: 13,
    fontWeight: '700',
  },
  chipRow: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: 8,
  },
  chip: {
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    backgroundColor: '#FAF8F4',
    paddingHorizontal: 12,
    paddingVertical: 6,
  },
  chipActive: {
    borderColor: '#D97706',
    backgroundColor: '#FEF3C7',
  },
  chipText: {
    color: '#78716C',
    fontSize: 12,
    fontWeight: '600',
  },
  chipTextActive: {
    color: '#B45309',
    fontWeight: '700',
  },
  switchRow: {
    paddingTop: 4,
  },
  whitelistNote: {
    color: '#57534E',
    fontSize: 12,
  },
  startButton: {
    backgroundColor: '#2B2623',
    borderRadius: 20,
    paddingVertical: 16,
    alignItems: 'center',
    marginTop: 4,
  },
  startButtonText: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '800',
  },
  advancedToggle: {
    alignItems: 'center',
    paddingVertical: 6,
  },
  advancedToggleText: {
    color: '#78716C',
    fontSize: 12,
    fontWeight: '600',
  },
  advancedCard: {
    backgroundColor: '#FFFFFF',
    borderRadius: 18,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 14,
    gap: 10,
  },
  advLabel: {
    color: '#57534E',
    fontSize: 12,
    fontFamily: 'Courier',
  },
  input: {
    backgroundColor: '#FAF8F4',
    borderRadius: 12,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    color: '#2B2623',
    fontFamily: 'Courier',
    fontSize: 13,
    paddingHorizontal: 12,
    paddingVertical: 9,
  },
  rowBetween: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
  },
  healthBtn: {
    backgroundColor: '#FEF3C7',
    borderRadius: 10,
    paddingHorizontal: 12,
    paddingVertical: 7,
  },
  healthBtnText: {
    color: '#B45309',
    fontSize: 12,
    fontWeight: '700',
  },

  // Fullscreen Stage & OLED Blackout Sleep
  oledBlackoutStage: {
    flex: 1,
    backgroundColor: '#000000',
    alignItems: 'center',
    justifyContent: 'center',
  },
  fullscreenStage: {
    flex: 1,
    backgroundColor: '#F3F1EC',
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: 24,
  },
  fullscreenAngryTint: {
    backgroundColor: '#FEE2E2',
  },
  calibratingTitle: {
    color: '#2B2623',
    fontSize: 17,
    fontWeight: '800',
    marginTop: 10,
  },
  eyeStageCenter: {
    alignItems: 'center',
    justifyContent: 'center',
  },
  guideLayerFront: {
    position: 'absolute',
    top: 0,
    left: 0,
    right: 0,
    bottom: 0,
    alignItems: 'center',
    justifyContent: 'center',
    zIndex: 200,
    elevation: 24,
  },
  recoveryRingSvg: {
    position: 'absolute',
  },
  fullscreenMoodTag: {
    color: '#57483F',
    fontSize: 15,
    fontWeight: '800',
    fontFamily: 'Courier',
    letterSpacing: 1.2,
    marginTop: 12,
  },
  distractNotice: {
    marginTop: 14,
    alignItems: 'center',
    gap: 6,
  },
  distractReason: {
    color: '#DC2626',
    fontSize: 13,
    fontWeight: '700',
    textAlign: 'center',
  },
  distractHint: {
    color: '#78716C',
    fontSize: 12,
    textAlign: 'center',
  },
  driftWhisper: {
    marginTop: 10,
    color: '#D97706',
    fontSize: 12,
    fontWeight: '600',
    textAlign: 'center',
  },
  exitHintContainer: {
    position: 'absolute',
    bottom: 42,
    left: 40,
    right: 40,
    alignItems: 'center',
    gap: 8,
  },
  exitBarTrack: {
    width: 180,
    height: 5,
    borderRadius: 999,
    backgroundColor: 'rgba(87, 72, 63, 0.16)',
    overflow: 'hidden',
  },
  exitBarFill: {
    height: '100%',
    backgroundColor: '#2B2623',
  },
  exitWhisper: {
    color: 'rgba(87, 72, 63, 0.45)',
    fontSize: 12,
    fontWeight: '600',
  },
});
