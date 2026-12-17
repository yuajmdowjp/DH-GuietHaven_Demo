import AsyncStorage from '@react-native-async-storage/async-storage';
import * as Brightness from 'expo-brightness';
import { useCameraPermissions } from 'expo-camera';
import * as Haptics from 'expo-haptics';
import { activateKeepAwakeAsync, deactivateKeepAwake } from 'expo-keep-awake';
import * as Notifications from 'expo-notifications';
import { StatusBar } from 'expo-status-bar';
import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  Animated,
  AppState,
  AppStateStatus,
  Modal,
  PanResponder,
  Platform,
  SafeAreaView,
  ScrollView,
  Share,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  useWindowDimensions,
  View,
} from 'react-native';
import Svg, { Circle } from 'react-native-svg';
import { AbyssEye, MascotMood, moodFromGazeState } from './src/components/AbyssEye';
import { DurationWheelDial } from './src/components/DurationWheelDial';
import { DynamicIslandAlertDrop } from './src/components/DynamicIslandAlertDrop';
import {
  CameraFrameTelemetry,
  FrontCameraMonitor,
} from './src/components/FrontCameraMonitor';
import { PettingGuideOverlay } from './src/components/PettingGuideOverlay';
import { PupilPortalView } from './src/components/PupilPortalView';
import {
  AbyssUserProfile,
  analyzeGazeMetrics,
  applySessionOutcome,
  applyVictoryRewardStroke,
  BLINK_BREAK_SECONDS,
  buildEightPeerSquad,
  buildGoalReflectionReason,
  buildReflectiveNarrative,
  clampSyncedTargetMinutes,
  CoFocusPeer,
  computeSyncedRemainingSeconds,
  consumeForgivenessPass,
  createDefaultProfile,
  DEFAULT_BLOCKED_APPS,
  DistractionTrigger,
  FocusHeadResonanceDetector,
  FocusMode,
  FocusSessionRecord,
  FORGIVENESS_WINDOW_SECONDS,
  formatClockMMSS,
  formatDurationTitle,
  GazeState,
  getAngerLevelForElapsedSec,
  getBondLevel,
  getCoolingAngerLevel,
  getDynamicSpeechBubble,
  getNoteResonanceWhisper,
  getPenaltyUnlockSeconds,
  getSelfRestraintPraise,
  getTriggerKindForReason,
  isExpiredSyncedStart,
  isIncrementalSlideMotion,
  isValidRoomCode,
  IRIS_CATALOG,
  IrisSkinId,
  isProfileDrowsy,
  PERSONALITY_OPTIONS,
  PersonalityId,
  READING_APP_OPTIONS,
  refreshUnlockedIrises,
  replenishProfilePasses,
  requiresPettingToCalm,
  sanitizeCoFocusJpegBase64,
  sanitizeRoomCodeInput,
  selectSatellitePeers,
  selectSpotlightPeers,
  validateBackendBaseUrl,
} from './src/engine/gazeEngine';
import { useMotionSensors } from './src/hooks/useMotionSensors';

type AppPhase = 'setup' | 'calibrating' | 'focusing' | 'victory';
const PROFILE_STORAGE_KEY = 'abyss_user_profile_v1';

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
  const { width: windowWidth, height: windowHeight } = useWindowDimensions();
  const isLandscape = windowWidth > windowHeight;
  const windowWidthRef = useRef(windowWidth);
  windowWidthRef.current = windowWidth;

  const [phase, setPhase] = useState<AppPhase>('setup');
  const [selectedMode, setSelectedMode] = useState<FocusMode>('DESK_LOCK');
  const [contractTrack, setContractTrack] = useState<'solo' | 'cofocus'>('solo');
  const [coFocusEntryIsJoin, setCoFocusEntryIsJoin] = useState(false);
  const [targetMinutes, setTargetMinutes] = useState<number>(45);
  const [taskTitle, setTaskTitle] = useState<string>('');
  const taskTitleRef = useRef('');
  taskTitleRef.current = taskTitle;
  const [userProfile, setUserProfile] = useState<AbyssUserProfile>(() => createDefaultProfile());
  const userProfileRef = useRef(userProfile);
  userProfileRef.current = userProfile;
  const [showHistory, setShowHistory] = useState(false);
  const [setupBanner, setSetupBanner] = useState('');
  const [setupTab, setSetupTab] = useState<'focus' | 'sanctuary' | 'cofocus'>('focus');
  const [focusSetupStep, setFocusSetupStep] = useState<'duration' | 'mode'>('duration');
  const [allowCloudFrameUpload, setAllowCloudFrameUpload] = useState(false);
  const [coFocusRoomCode, setCoFocusRoomCode] = useState<string | null>(null);
  const [coFocusRoomTitle, setCoFocusRoomTitle] = useState('深夜衝刺自習室');
  const [coFocusDisplayName, setCoFocusDisplayName] = useState('我');
  const [coFocusInputCode, setCoFocusInputCode] = useState('');
  const [coFocusPeerDistracted, setCoFocusPeerDistracted] = useState(false);
  const [coFocusBanner, setCoFocusBanner] = useState('');
  const [coFocusCameraEnabled, setCoFocusCameraEnabled] = useState(false);
  const [coFocusMyMemberId, setCoFocusMyMemberId] = useState<string | null>(null);
  const [coFocusIsHost, setCoFocusIsHost] = useState(true);
  const [coFocusSessionStatus, setCoFocusSessionStatus] = useState<'WAITING' | 'ACTIVE'>('WAITING');
  const [coFocusStartedAt, setCoFocusStartedAt] = useState<string | null>(null);
  const [coFocusActiveDisplay, setCoFocusActiveDisplay] = useState<'grid' | 'eye'>('grid');
  const activeSyncedStartAtRef = useRef<string | null>(null);
  const coFocusMemberTokenRef = useRef<string | null>(null);
  const sessionTokenRef = useRef<string | null>(null);
  const [coFocusPeerFrameB64, setCoFocusPeerFrameB64] = useState<string | null>(null);
  const [coFocusMyFrameB64, setCoFocusMyFrameB64] = useState<string | null>(null);
  const [coFocusPeers, setCoFocusPeers] = useState<CoFocusPeer[]>([]);
  const [coFocusSelectedSpotlightId, setCoFocusSelectedSpotlightId] = useState<string | null>(null);
  const [pendingCoFocusSyncInvite, setPendingCoFocusSyncInvite] = useState<{
    roomCode: string;
    roomTitle: string;
    hostName: string;
    targetMinutes: number;
    taskTitle: string;
    startedAtIso: string;
  } | null>(null);

  // P0 Contract Countdown & Safety Valves
  const [contractRemainingSec, setContractRemainingSec] = useState(45 * 60);
  const [contractTotalSec, setContractTotalSec] = useState(45 * 60);
  const elapsedContractSecRef = useRef(0);
  const [isBlinkResting, setIsBlinkResting] = useState(false);
  const isBlinkRestingRef = useRef(false);
  isBlinkRestingRef.current = isBlinkResting;
  const [blinkRestRemainingSec, setBlinkRestRemainingSec] = useState(0);
  const [isForgivenessActive, setIsForgivenessActive] = useState(false);
  const isForgivenessActiveRef = useRef(false);
  isForgivenessActiveRef.current = isForgivenessActive;
  const [forgivenessRemainingSec, setForgivenessRemainingSec] = useState(0);
  const [victoryRecord, setVictoryRecord] = useState<FocusSessionRecord | null>(null);
  const [victoryPetBonusCount, setVictoryPetBonusCount] = useState(0);
  const victoryPetBonusCountRef = useRef(0);
  victoryPetBonusCountRef.current = victoryPetBonusCount;
  const [victoryBonusXp, setVictoryBonusXp] = useState(0);
  const [victoryIsPetting, setVictoryIsPetting] = useState(false);
  const victoryLastPanPosRef = useRef<{ x: number; y: number } | null>(null);
  const victoryLastBonusAtRef = useRef(0);
  const victoryPetTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const [allowedReadingApps, setAllowedReadingApps] = useState<string[]>([
    'com.apple.iBooks',
    'com.amazon.Lassen',
  ]);
  const [allowSwitchForReading, setAllowSwitchForReading] = useState(false);
  const [showAdvanced, setShowAdvanced] = useState(false);

  const [sessionId, setSessionId] = useState<string | null>(null);
  const [sessionToken, setSessionToken] = useState<string | null>(null);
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
  const [islandSpeech, setIslandSpeech] = useState('偷看會加罰，快回來專注');
  const [activeTrigger, setActiveTrigger] = useState<DistractionTrigger>('appSwitch');
  const activeTriggerRef = useRef<DistractionTrigger>('appSwitch');
  activeTriggerRef.current = activeTrigger;
  const [angerLevel, setAngerLevel] = useState(1);
  const [distractedElapsedSec, setDistractedElapsedSec] = useState(0);
  const [isPettingEye, setIsPettingEye] = useState(false);
  const [stationaryPressWarning, setStationaryPressWarning] = useState(false);
  const [recoverySeconds, setRecoverySeconds] = useState(0);
  const [isNaturalBlinking, setIsNaturalBlinking] = useState(false);
  const [isEyePoked, setIsEyePoked] = useState(false);
  const [eyePokeDirection, setEyePokeDirection] = useState(0);
  const [headResonanceTiltDeg, setHeadResonanceTiltDeg] = useState(0);
  const [calmInteractionMessage, setCalmInteractionMessage] = useState('');
  const headResonanceDetectorRef = useRef(new FocusHeadResonanceDetector());
  const headResonanceTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const coolingAngerRef = useRef(1);
  const distractedSinceMsRef = useRef<number | null>(null);
  const peakAngerRef = useRef(1);
  const isPettingRef = useRef(false);
  const lastPetStrokeMsRef = useRef<number | null>(null);
  const lastPanPosRef = useRef<{ x: number; y: number } | null>(null);
  const petTimeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pokeClearTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const interactionMsgTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const lastPetHapticRef = useRef(0);
  const lastCalmPetMsgAtRef = useRef(0);
  const pokeCountRef = useRef(0);

  // Subtle autonomous gaze drift when screen is lit & calm
  const [idleLook, setIdleLook] = useState({ yaw: 0, pitch: 0 });

  // End Focus Gesture: Long-press anywhere for 2.5s
  const [isHoldingEnd, setIsHoldingEnd] = useState(false);
  const [holdEndProgress, setHoldEndProgress] = useState(0);

  const isDistractedLockRef = useRef(false);
  isDistractedLockRef.current = isDistractedLock;
  const isOledSleepRef = useRef(false);
  isOledSleepRef.current = isOledSleep;
  const touchStartPosRef = useRef<{ x: number; y: number } | null>(null);
  const touchStartMsRef = useRef<number | null>(null);
  const hasDraggedRef = useRef(false);

  const showTransientCalmMessage = useCallback((msg: string, durationMs: number) => {
    if (interactionMsgTimerRef.current) clearTimeout(interactionMsgTimerRef.current);
    setCalmInteractionMessage(msg);
    interactionMsgTimerRef.current = setTimeout(() => {
      setCalmInteractionMessage('');
    }, durationMs);
  }, []);

  const triggerExpoEyePoke = useCallback(
    (tapX: number) => {
      if (isOledSleepRef.current || isBlinkRestingRef.current) return;
      if (pokeClearTimerRef.current) clearTimeout(pokeClearTimerRef.current);
      setIsNaturalBlinking(false);
      setIsHoldingEnd(false);
      setHoldEndProgress(0);
      setIsPettingEye(false);
      isPettingRef.current = false;

      pokeCountRef.current += 1;
      const count = pokeCountRef.current;
      const halfW = Math.max(120, windowWidthRef.current * 0.35);
      let rawDir = (tapX - windowWidthRef.current * 0.5) / halfW;
      if (Math.abs(rawDir) < 0.14) {
        rawDir = count % 2 === 0 ? 0.65 : -0.65;
      }
      setEyePokeDirection(Math.max(-1, Math.min(1, rawDir)));

      if (isDistractedLockRef.current) {
        Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Heavy).catch(() => { });
        showTransientCalmMessage('別戳！正在生氣，用滑的「摸摸頭」才會消氣 💢', 1800);
        return;
      }

      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => { });
      setIsEyePoked(true);
      pokeClearTimerRef.current = setTimeout(() => setIsEyePoked(false), 1150);

      const mod = count % 3;
      const copy =
        mod === 1
          ? '哎唷！不要突然戳眼睛啦 ❗'
          : mod === 2
            ? '被偷戳了一下… 我還在盯著你專注 👀'
            : '喂喂！摸摸頭可以，一直戳會害羞的 ⚡';
      showTransientCalmMessage(copy, 2200);
    },
    [showTransientCalmMessage]
  );

  const stagePanResponder = useRef(
    PanResponder.create({
      onStartShouldSetPanResponder: () => true,
      onMoveShouldSetPanResponder: () => true,
      onPanResponderGrant: (_, g) => {
        touchStartMsRef.current = Date.now();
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

        if (totalDist >= 10 || dragFromZero >= 10) {
          hasDraggedRef.current = true;
          setIsHoldingEnd(false);
          setHoldEndProgress(0);
        }

        if (isOledSleepRef.current || isBlinkRestingRef.current) return;
        if (!isDistractedLockRef.current && !hasDraggedRef.current) return;

        const curPos = { x: curX, y: curY };
        if (!isIncrementalSlideMotion(lastPanPosRef.current, curPos, 6)) {
          lastPanPosRef.current = lastPanPosRef.current ?? curPos;
          return;
        }

        lastPanPosRef.current = curPos;
        if (pokeClearTimerRef.current) clearTimeout(pokeClearTimerRef.current);
        setIsEyePoked(false);
        setIsNaturalBlinking(false);
        isPettingRef.current = true;
        lastPetStrokeMsRef.current = Date.now();
        setIsPettingEye(true);
        setStationaryPressWarning(false);

        const now = Date.now();
        const curCooling = coolingAngerRef.current;
        const cadenceMs = isDistractedLockRef.current ? [620, 480, 340, 230][Math.min(4, Math.max(1, curCooling)) - 1] : 450;
        if (now - lastPetHapticRef.current >= cadenceMs) {
          lastPetHapticRef.current = now;
          const style =
            curCooling >= 4
              ? Haptics.ImpactFeedbackStyle.Heavy
              : curCooling === 3
                ? Haptics.ImpactFeedbackStyle.Medium
                : Haptics.ImpactFeedbackStyle.Light;
          Haptics.impactAsync(style).catch(() => { });
        }
        if (!isDistractedLockRef.current && now - lastCalmPetMsgAtRef.current >= 2200) {
          lastCalmPetMsgAtRef.current = now;
          showTransientCalmMessage('呼嚕… 被溫柔摸摸頭好安心，繼續專注 💛', 2000);
        }
        if (petTimeoutRef.current) clearTimeout(petTimeoutRef.current);
        petTimeoutRef.current = setTimeout(() => {
          isPettingRef.current = false;
          lastPetStrokeMsRef.current = null;
          setIsPettingEye(false);
          if (isDistractedLockRef.current && touchStartPosRef.current) {
            setStationaryPressWarning(true);
          }
        }, 480);
      },
      onPanResponderRelease: (_, g) => {
        const elapsedMs = touchStartMsRef.current ? Date.now() - touchStartMsRef.current : 1000;
        const dragDist = Math.hypot(g.dx, g.dy);
        const isQuickPoke =
          !hasDraggedRef.current &&
          dragDist < 12 &&
          elapsedMs < 380 &&
          !isOledSleepRef.current &&
          !isBlinkRestingRef.current;
        const releaseX = g.moveX !== 0 ? g.moveX : g.x0;

        if (petTimeoutRef.current) clearTimeout(petTimeoutRef.current);
        touchStartMsRef.current = null;
        touchStartPosRef.current = null;
        lastPanPosRef.current = null;
        hasDraggedRef.current = false;
        isPettingRef.current = false;
        setIsHoldingEnd(false);
        setHoldEndProgress(0);
        setIsPettingEye(false);
        setStationaryPressWarning(false);

        if (isQuickPoke) {
          triggerExpoEyePoke(releaseX);
        }
      },
      onPanResponderTerminate: () => {
        if (petTimeoutRef.current) clearTimeout(petTimeoutRef.current);
        touchStartMsRef.current = null;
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

  const persistProfile = useCallback(async (nextProfile: AbyssUserProfile) => {
    setUserProfile(nextProfile);
    userProfileRef.current = nextProfile;
    try {
      await AsyncStorage.setItem(PROFILE_STORAGE_KEY, JSON.stringify(nextProfile));
    } catch {
      // Graceful fallback if storage unavailable
    }
  }, []);

  useEffect(() => {
    (async () => {
      try {
        const raw = await AsyncStorage.getItem(PROFILE_STORAGE_KEY);
        if (raw) {
          const parsed = JSON.parse(raw) as AbyssUserProfile;
          const replenished = replenishProfilePasses(parsed);
          setUserProfile(replenished);
          userProfileRef.current = replenished;
          if (replenished !== parsed) {
            AsyncStorage.setItem(PROFILE_STORAGE_KEY, JSON.stringify(replenished)).catch(() => { });
          }
        }
      } catch {
        // Keep default profile
      }
    })();
  }, []);

  const blinkKnobX = useRef(new Animated.Value(0)).current;
  const startBlinkBreakRef = useRef<() => void>(() => { });
  const blinkPanResponder = useRef(
    PanResponder.create({
      onStartShouldSetPanResponder: () => true,
      onMoveShouldSetPanResponder: () => true,
      onPanResponderGrant: () => {
        setIsHoldingEnd(false);
        setHoldEndProgress(0);
      },
      onPanResponderMove: (_, g) => {
        const x = Math.max(0, Math.min(182, g.dx));
        blinkKnobX.setValue(x);
      },
      onPanResponderRelease: (_, g) => {
        if (g.dx >= 56) {
          startBlinkBreakRef.current();
        }
        Animated.spring(blinkKnobX, {
          toValue: 0,
          useNativeDriver: true,
        }).start();
      },
      onPanResponderTerminate: () => {
        Animated.spring(blinkKnobX, {
          toValue: 0,
          useNativeDriver: true,
        }).start();
      },
    })
  ).current;

  const victoryPanResponder = useRef(
    PanResponder.create({
      onStartShouldSetPanResponder: () => true,
      onMoveShouldSetPanResponder: () => true,
      onPanResponderGrant: (_, g) => {
        victoryLastPanPosRef.current = { x: g.x0, y: g.y0 };
      },
      onPanResponderMove: (_, g) => {
        const curX = g.moveX !== 0 || g.moveY !== 0 ? g.moveX : g.x0 + g.dx;
        const curY = g.moveX !== 0 || g.moveY !== 0 ? g.moveY : g.y0 + g.dy;
        const cur = { x: curX, y: curY };
        if (!isIncrementalSlideMotion(victoryLastPanPosRef.current, cur, 6)) {
          victoryLastPanPosRef.current = victoryLastPanPosRef.current ?? cur;
          return;
        }
        victoryLastPanPosRef.current = cur;
        setVictoryIsPetting(true);
        const now = Date.now();
        if (now - lastPetHapticRef.current >= 420) {
          lastPetHapticRef.current = now;
          Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
        }
        if (now - victoryLastBonusAtRef.current >= 550) {
          victoryLastBonusAtRef.current = now;
          const res = applyVictoryRewardStroke(
            userProfileRef.current,
            victoryPetBonusCountRef.current
          );
          if (res.xpAdded > 0) {
            victoryPetBonusCountRef.current += 1;
            setVictoryPetBonusCount(victoryPetBonusCountRef.current);
            setVictoryBonusXp((prev) => prev + res.xpAdded);
            persistProfile(res.profile);
          }
        }
        if (victoryPetTimerRef.current) clearTimeout(victoryPetTimerRef.current);
        victoryPetTimerRef.current = setTimeout(() => setVictoryIsPetting(false), 450);
      },
      onPanResponderRelease: () => {
        if (victoryPetTimerRef.current) clearTimeout(victoryPetTimerRef.current);
        victoryLastPanPosRef.current = null;
        setVictoryIsPetting(false);
      },
      onPanResponderTerminate: () => {
        if (victoryPetTimerRef.current) clearTimeout(victoryPetTimerRef.current);
        victoryLastPanPosRef.current = null;
        setVictoryIsPetting(false);
      },
    })
  ).current;

  // FastAPI YOLO Backend (strict non-cleartext default)
  const [backendUrl, setBackendUrl] = useState('https://api.abyssgaze.example');
  const [backendOnline, setBackendOnline] = useState(false);
  const safeBackendUrl = validateBackendBaseUrl(backendUrl);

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
    const validUrl = validateBackendBaseUrl(backendUrl);
    if (!validUrl) {
      setBackendOnline(false);
      return;
    }
    try {
      const controller = new AbortController();
      const t = setTimeout(() => controller.abort(), 1500);
      const res = await fetch(`${validUrl}/health`, { signal: controller.signal });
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

  const resetLockAndPettingState = useCallback(() => {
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
    setRecoverySeconds(0);
    setIsNaturalBlinking(false);
    setIsEyePoked(false);
    setEyePokeDirection(0);
    setHeadResonanceTiltDeg(0);
    setCalmInteractionMessage('');
    headResonanceDetectorRef.current.reset();
    coolingAngerRef.current = 1;
    if (headResonanceTimerRef.current) clearTimeout(headResonanceTimerRef.current);
    if (pokeClearTimerRef.current) clearTimeout(pokeClearTimerRef.current);
    if (interactionMsgTimerRef.current) clearTimeout(interactionMsgTimerRef.current);
    isPettingRef.current = false;
    lastPetStrokeMsRef.current = null;
    lastPanPosRef.current = null;
    touchStartPosRef.current = null;
    touchStartMsRef.current = null;
    hasDraggedRef.current = false;
    pokeCountRef.current = 0;
    distractedSinceMsRef.current = null;
    peakAngerRef.current = 1;
  }, []);

  // Instant startup (<0.3s): non-blocking backend session start + 250ms calibration
  const beginFocusFlow = useCallback(
    async (opts?: {
      forceCoFocus?: boolean;
      overrideMinutes?: number;
      overrideStartedAt?: string | null;
      overrideRoomCode?: string | null;
    }) => {
      if (cameraEnabled && !cameraPermission?.granted) {
        await requestCameraPermission();
      }
      Notifications.requestPermissionsAsync().catch(() => { });

      const activeTrack = opts?.forceCoFocus ? 'cofocus' : contractTrack;
      if (opts?.forceCoFocus && contractTrack !== 'cofocus') {
        setContractTrack('cofocus');
      }

      let resolvedMinutes = opts?.overrideMinutes ?? targetMinutes;
      let resolvedStartedAt = opts?.overrideStartedAt ?? coFocusStartedAt;
      let resolvedRoomCode = opts?.overrideRoomCode ?? coFocusRoomCode;

      if (activeTrack === 'cofocus') {
        if (!resolvedRoomCode) {
          const cleanTask = taskTitleRef.current.trim();
          const title = cleanTask || '深夜衝刺自習室';
          setCoFocusRoomTitle(title);
          const validUrl = validateBackendBaseUrl(backendUrl);
          if (backendOnline && validUrl) {
            try {
              const createRes = await fetch(`${validUrl}/api/v1/rooms/create`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                  host_name: coFocusDisplayName.trim() || '我',
                  room_title: title,
                  task_title: cleanTask,
                  target_minutes: Math.max(5, resolvedMinutes),
                  equipped_iris_id: userProfileRef.current.equippedIrisId,
                  host_focus_mode: selectedMode,
                }),
              });
              if (createRes.ok) {
                const roomData = await createRes.json();
                if (typeof roomData.room_code === 'string' && isValidRoomCode(roomData.room_code)) {
                  resolvedRoomCode = roomData.room_code;
                  coFocusMemberTokenRef.current = roomData.member_token ?? null;
                  setCoFocusRoomCode(roomData.room_code);
                  setCoFocusMyMemberId(roomData.host_member_id ?? null);
                  setCoFocusIsHost(true);
                  setCoFocusSessionStatus(roomData.session_status === 'ACTIVE' ? 'ACTIVE' : 'WAITING');
                  setCoFocusPeers(buildEightPeerSquad(userProfileRef.current.equippedIrisId, false).slice(0, 1));
                }
              }
            } catch {
              // Offline fallback below
            }
          }
          if (!resolvedRoomCode) {
            resolvedRoomCode = '8492';
            coFocusMemberTokenRef.current = null;
            setCoFocusRoomCode('8492');
            setCoFocusMyMemberId('host_me');
            setCoFocusIsHost(true);
            setCoFocusPeers(buildEightPeerSquad(userProfileRef.current.equippedIrisId, false).slice(0, 1));
          }
        }

        if (coFocusIsHost && coFocusSessionStatus !== 'ACTIVE') {
          const validUrl = validateBackendBaseUrl(backendUrl);
          if (backendOnline && validUrl && resolvedRoomCode && isValidRoomCode(resolvedRoomCode) && coFocusMemberTokenRef.current) {
            try {
              const syncRes = await fetch(`${validUrl}/api/v1/rooms/${resolvedRoomCode}/start`, {
                method: 'POST',
                headers: {
                  'Content-Type': 'application/json',
                  Authorization: `Bearer ${coFocusMemberTokenRef.current}`,
                },
                body: JSON.stringify({ host_member_id: coFocusMyMemberId }),
              });
              if (syncRes.ok) {
                const syncedData = await syncRes.json();
                resolvedStartedAt = syncedData.started_at ?? new Date().toISOString();
                resolvedMinutes = clampSyncedTargetMinutes(syncedData.target_minutes ?? resolvedMinutes);
              }
            } catch {
              // Fallback to local sync timestamp
            }
          }
          if (!resolvedStartedAt) {
            resolvedStartedAt = new Date().toISOString();
          }
          setCoFocusSessionStatus('ACTIVE');
          setCoFocusStartedAt(resolvedStartedAt);
        }

        if (resolvedStartedAt) {
          activeSyncedStartAtRef.current = resolvedStartedAt;
        }
        setCoFocusActiveDisplay('grid');
      }

      setSetupBanner('');
      setPendingCoFocusSyncInvite(null);
      setUserProfile((prev) => replenishProfilePasses(prev));
      statsRef.current = { frames: 0, distractions: 0, scoreSum: 0 };
      elapsedContractSecRef.current = 0;
      const validStarted =
        activeTrack === 'cofocus' &&
        resolvedStartedAt &&
        !isExpiredSyncedStart(resolvedMinutes, resolvedStartedAt);
      const totalSec = validStarted
        ? Math.max(5, computeSyncedRemainingSeconds(clampSyncedTargetMinutes(resolvedMinutes), resolvedStartedAt))
        : Math.max(60, resolvedMinutes * 60);
      setContractTotalSec(totalSec);
      setContractRemainingSec(totalSec);
      setIsBlinkResting(false);
      setBlinkRestRemainingSec(0);
      setIsForgivenessActive(false);
      setForgivenessRemainingSec(0);
      setVictoryRecord(null);
      setVictoryPetBonusCount(0);
      setVictoryBonusXp(0);
      setVictoryIsPetting(false);
      resetLockAndPettingState();
      setIsDeskSettling(selectedMode === 'DESK_LOCK');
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
      sessionTokenRef.current = null;
      setSessionToken(null);
      setSessionId(localSid);
      setPhase('calibrating');

      // Only connect to remote backend when explicitly online and URL passes HTTPS/loopback policy
      const validSessionUrl = validateBackendBaseUrl(backendUrl);
      if (backendOnline && validSessionUrl) {
        fetch(`${validSessionUrl}/api/v1/sessions/start`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            user_id: 'expo_go_mvp_user',
            platform: Platform.OS === 'android' ? 'ANDROID' : 'IOS',
            focus_mode: selectedMode,
            target_minutes: resolvedMinutes,
            blocked_apps: DEFAULT_BLOCKED_APPS,
            allowed_reading_apps: allowedReadingApps,
            unlock_gaze_seconds: RECOVERY_REQUIRED_SECONDS,
          }),
        })
          .then(async (res) => {
            if (res.ok) {
              const data = await res.json();
              sessionTokenRef.current = data.session_token ?? null;
              setSessionToken(data.session_token ?? null);
              setSessionId(data.session_id);
              setBackendOnline(true);
            }
          })
          .catch(() => setBackendOnline(false));
      }
    },
    [
      allowedReadingApps,
      backendOnline,
      backendUrl,
      cameraEnabled,
      cameraPermission?.granted,
      coFocusDisplayName,
      coFocusIsHost,
      coFocusMyMemberId,
      coFocusRoomCode,
      coFocusSessionStatus,
      coFocusStartedAt,
      contractTrack,
      requestCameraPermission,
      resetLockAndPettingState,
      selectedMode,
      targetMinutes,
    ]
  );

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
    if (
      phase !== 'focusing' ||
      selectedMode !== 'DESK_LOCK' ||
      isDistractedLock ||
      isOledSleep ||
      isForgivenessActive
    ) {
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
  }, [enterOledDim, isDistractedLock, isForgivenessActive, isOledSleep, phase, selectedMode]);

  const endRemoteFocusSession = useCallback(() => {
    const sid = sessionId;
    const tok = sessionTokenRef.current;
    const validUrl = validateBackendBaseUrl(backendUrl);
    sessionTokenRef.current = null;
    setSessionToken(null);
    if (backendOnline && validUrl && sid && tok && !sid.startsWith('local-')) {
      fetch(`${validUrl}/api/v1/sessions/${encodeURIComponent(sid)}/end`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${tok}` },
      }).catch(() => { });
    }
  }, [backendOnline, backendUrl, sessionId]);

  const flushCameraOffIfInRoom = useCallback(() => {
    setCoFocusCameraEnabled(false);
    setCoFocusMyFrameB64(null);
    const validUrl = validateBackendBaseUrl(backendUrl);
    if (
      backendOnline &&
      validUrl &&
      coFocusRoomCode &&
      isValidRoomCode(coFocusRoomCode) &&
      coFocusMyMemberId &&
      coFocusMemberTokenRef.current
    ) {
      fetch(`${validUrl}/api/v1/rooms/${coFocusRoomCode}/heartbeat`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${coFocusMemberTokenRef.current}`,
        },
        body: JSON.stringify({
          member_id: coFocusMyMemberId,
          mood: 'IDLE',
          focus_score: 100,
          anger_level: 1,
          is_petting: false,
          distracted_sec: 0,
          camera_enabled: false,
          camera_frame_base64: null,
        }),
      }).catch(() => { });
    }
  }, [backendOnline, backendUrl, coFocusMyMemberId, coFocusRoomCode]);

  const finishFocusSession = useCallback(
    (aborted = true) => {
      Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
      resetLockAndPettingState();
      flushCameraOffIfInRoom();
      endRemoteFocusSession();
      setIsBlinkResting(false);
      setBlinkRestRemainingSec(0);
      setIsForgivenessActive(false);
      setForgivenessRemainingSec(0);
      deactivateKeepAwake('abyssgaze-focus').catch(() => { });
      restoreBrightness();
      const { frames, distractions, scoreSum } = statsRef.current;
      const avgScoreNum = frames > 0 ? scoreSum / frames : 100.0;
      const avgScore = avgScoreNum.toFixed(1);
      setLastSummary({ frames, distractions, avgScore });

      if (frames > 0 || elapsedContractSecRef.current > 0) {
        const outcome = applySessionOutcome(userProfileRef.current, {
          taskTitle,
          modeId: selectedMode,
          modeTitle: activeModeMeta.title,
          targetMinutes,
          actualElapsedSeconds: elapsedContractSecRef.current,
          completed: !aborted,
          averageFocusScore: avgScoreNum,
          distractionCount: distractions,
        });
        persistProfile(outcome.profile);
      }

      setSetupBanner(aborted ? '本次契約已中斷（未累計連勝）' : '');
      setFocusSetupStep('duration');
      setPhase('setup');
      Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success).catch(() => { });
    },
    [activeModeMeta.title, persistProfile, resetLockAndPettingState, restoreBrightness, selectedMode, targetMinutes, taskTitle]
  );

  const completeContractSuccess = useCallback(() => {
    Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
    resetLockAndPettingState();
    flushCameraOffIfInRoom();
    endRemoteFocusSession();
    setIsBlinkResting(false);
    setBlinkRestRemainingSec(0);
    setIsForgivenessActive(false);
    setForgivenessRemainingSec(0);
    deactivateKeepAwake('abyssgaze-focus').catch(() => { });
    restoreBrightness();

    const { frames, distractions, scoreSum } = statsRef.current;
    const avgScoreNum = frames > 0 ? scoreSum / frames : 100.0;
    setLastSummary({ frames, distractions, avgScore: avgScoreNum.toFixed(1) });

    const outcome = applySessionOutcome(userProfileRef.current, {
      taskTitle,
      modeId: selectedMode,
      modeTitle: activeModeMeta.title,
      targetMinutes,
      actualElapsedSeconds: Math.max(contractTotalSec, elapsedContractSecRef.current),
      completed: true,
      averageFocusScore: avgScoreNum,
      distractionCount: distractions,
    });
    persistProfile(outcome.profile);
    setVictoryRecord(outcome.record);
    setVictoryPetBonusCount(0);
    setVictoryBonusXp(0);
    setVictoryIsPetting(false);
    setJoyfulMood(true);
    setPhase('victory');
    Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success).catch(() => { });
  }, [
    activeModeMeta.title,
    contractTotalSec,
    persistProfile,
    resetLockAndPettingState,
    restoreBrightness,
    selectedMode,
    targetMinutes,
    taskTitle,
  ]);

  const startBlinkBreak = useCallback(() => {
    if (phase !== 'focusing' || !cameraEnabled || isDistractedLock || isForgivenessActive) return;
    setIsHoldingEnd(false);
    setHoldEndProgress(0);
    setIsBlinkResting(true);
    setBlinkRestRemainingSec(BLINK_BREAK_SECONDS);
    setReason('合眼護眼歇息中（視線暫停監控 60 秒）');
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
  }, [cameraEnabled, isDistractedLock, isForgivenessActive, phase]);
  startBlinkBreakRef.current = startBlinkBreak;

  const endBlinkBreak = useCallback(() => {
    setIsBlinkResting(false);
    setBlinkRestRemainingSec(0);
    setReason('');
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
  }, []);

  const activateForgivenessPass = useCallback(() => {
    if (phase !== 'focusing' || isForgivenessActive) return;
    const res = consumeForgivenessPass(userProfileRef.current);
    if (!res.granted) return;
    persistProfile(res.profile);
    Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
    resetLockAndPettingState();
    restoreBrightness();
    setIsBlinkResting(false);
    setBlinkRestRemainingSec(0);
    setGazeState('FOCUSED');
    lastStateRef.current = 'FOCUSED';
    setIsForgivenessActive(true);
    setForgivenessRemainingSec(FORGIVENESS_WINDOW_SECONDS);
    setReason('🎟️ 已啟動豁免緊急暫離 90 秒（連勝受保護）');
    Notifications.scheduleNotificationAsync({
      content: {
        title: '豁免時間到囉',
        body: '90 秒緊急暫離結束，回來繼續守護專注契約！',
      },
      trigger: {
        type: Notifications.SchedulableTriggerInputTypes.TIME_INTERVAL,
        seconds: FORGIVENESS_WINDOW_SECONDS,
      },
    }).catch(() => { });
    Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success).catch(() => { });
  }, [isForgivenessActive, persistProfile, phase, resetLockAndPettingState, restoreBrightness]);

  const endForgivenessPass = useCallback(() => {
    Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
    setIsForgivenessActive(false);
    setForgivenessRemainingSec(0);
    setReason('');
    if (selectedMode === 'DESK_LOCK' && appStateRef.current === 'active') {
      motionRef.current.calibrateBaseline();
      setIsDeskSettling(true);
    }
  }, [selectedMode]);

  const selectIrisSkin = useCallback(
    (skinId: IrisSkinId) => {
      const normalized = refreshUnlockedIrises(userProfileRef.current);
      const meta = IRIS_CATALOG.find((item) => item.id === skinId);
      if (!normalized.unlockedIrisIds.includes(skinId)) {
        setSetupBanner(
          `尚未解鎖「${meta?.title ?? skinId}」：需 ${meta?.requirementText ?? '累積專注'}`
        );
        return;
      }
      persistProfile({ ...normalized, equippedIrisId: skinId });
      setSetupBanner(`已換裝「${meta?.title ?? skinId}」虹膜核心`);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => { });
    },
    [persistProfile]
  );

  const selectPersonality = useCallback(
    (personalityId: PersonalityId) => {
      const next = { ...userProfileRef.current, personalityId };
      persistProfile(next);
      const label = PERSONALITY_OPTIONS.find((o) => o.id === personalityId)?.title ?? personalityId;
      setSetupBanner(`靈魂人格已切換為「${label}」`);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
    },
    [persistProfile]
  );

  const handleCreateCoFocusRoom = useCallback(async () => {
    const cleanTask = taskTitleRef.current.trim();
    const resolvedTitle = cleanTask || '深夜衝刺自習室';
    const resolvedMinutes = Math.max(5, targetMinutes);
    setCoFocusRoomTitle(resolvedTitle);
    setCoFocusIsHost(true);
    setCoFocusSessionStatus('WAITING');
    setCoFocusStartedAt(null);
    activeSyncedStartAtRef.current = null;
    const validUrl = validateBackendBaseUrl(backendUrl);
    if (backendOnline && validUrl) {
      try {
        const res = await fetch(`${validUrl}/api/v1/rooms/create`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            host_name: coFocusDisplayName.trim() || '我 (主監護)',
            room_title: resolvedTitle,
            task_title: cleanTask,
            target_minutes: resolvedMinutes,
            equipped_iris_id: userProfileRef.current.equippedIrisId,
            host_focus_mode: selectedMode,
          }),
        });
        if (res.ok) {
          const data = await res.json();
          if (typeof data.room_code === 'string' && isValidRoomCode(data.room_code)) {
            coFocusMemberTokenRef.current = data.member_token ?? null;
            setCoFocusRoomCode(data.room_code);
            setCoFocusMyMemberId(data.host_member_id ?? null);
            setCoFocusPeers(buildEightPeerSquad(userProfileRef.current.equippedIrisId, false).slice(0, 1));
            setCoFocusBanner(`已連線雲端自習室 #${data.room_code}（目標 ${data.target_minutes} 分鐘）`);
            return;
          }
        }
      } catch {
        // Fallback gracefully to offline preview room
      }
    }
    coFocusMemberTokenRef.current = null;
    setCoFocusRoomCode('8492');
    setCoFocusMyMemberId('host_me');
    setCoFocusPeers(buildEightPeerSquad(userProfileRef.current.equippedIrisId, false).slice(0, 1));
    setCoFocusBanner(`已建立共生自習室 #8492（目標 ${resolvedMinutes}m）`);
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
  }, [backendOnline, backendUrl, coFocusDisplayName, selectedMode, targetMinutes]);

  const handleJoinCoFocusRoom = useCallback(async () => {
    const cleaned = sanitizeRoomCodeInput(coFocusInputCode);
    setCoFocusInputCode(cleaned);
    if (!isValidRoomCode(cleaned)) {
      setCoFocusBanner('房號必須為 4 位純數字（例如 8492）');
      return;
    }
    activeSyncedStartAtRef.current = null;
    setPendingCoFocusSyncInvite(null);
    const validUrl = validateBackendBaseUrl(backendUrl);
    if (backendOnline && validUrl) {
      try {
        const res = await fetch(`${validUrl}/api/v1/rooms/${cleaned}/join`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            display_name: coFocusDisplayName.trim() || '我 (加入)',
            equipped_iris_id: userProfileRef.current.equippedIrisId,
            focus_mode: selectedMode,
          }),
        });
        if (res.ok) {
          const data = await res.json();
          if (typeof data.room_code !== 'string' || !isValidRoomCode(data.room_code)) {
            setCoFocusBanner('伺服器回傳無效房號格式');
            return;
          }
          coFocusMemberTokenRef.current = data.member_token ?? null;
          setCoFocusRoomCode(data.room_code);
          setCoFocusRoomTitle(data.room_title ?? '深夜衝刺自習室');
          setCoFocusIsHost(false);
          setCoFocusSessionStatus(data.session_status === 'ACTIVE' ? 'ACTIVE' : 'WAITING');
          setCoFocusStartedAt(data.started_at ?? null);
          const safeMinutes = clampSyncedTargetMinutes(
            typeof data.target_minutes === 'number' ? data.target_minutes : targetMinutes
          );
          setCoFocusMyMemberId(data.joined_member_id ?? null);
          const mapped: CoFocusPeer[] = (data.members || [])
            .filter((m: any) => m.member_id !== data.joined_member_id)
            .map((m: any) => ({
              memberId: m.member_id,
              displayName: m.display_name,
              equippedIrisId: (m.equipped_iris_id ?? 'classic_amber') as IrisSkinId,
              focusMode: (m.focus_mode ?? 'DESK_LOCK') as FocusMode,
              cameraEnabled: Boolean(m.camera_enabled),
              mood: m.mood === 'ANGRY' ? 'ANGRY' : 'IDLE',
              angerLevel: m.anger_level ?? 1,
              distractedSec: m.distracted_sec ?? 0,
              focusScore: m.focus_score ?? 100,
              cheersCount: m.cheers_count ?? 0,
            }));
          setCoFocusPeers(
            mapped.length > 0 ? mapped : buildEightPeerSquad(userProfileRef.current.equippedIrisId, false).slice(0, 1)
          );
          if (
            data.session_status === 'ACTIVE' &&
            data.started_at &&
            !isExpiredSyncedStart(safeMinutes, data.started_at)
          ) {
            const hostPeer = (data.members || []).find((m: any) => m.member_id === data.host_member_id);
            setPendingCoFocusSyncInvite({
              roomCode: data.room_code,
              roomTitle: data.room_title ?? '深夜衝刺自習室',
              hostName: hostPeer?.display_name ?? '房主',
              targetMinutes: safeMinutes,
              taskTitle: data.task_title ?? '',
              startedAtIso: data.started_at,
            });
            setCoFocusBanner(`⚡ 房主已開始 ${safeMinutes}m 共學，請確認是否加入同步`);
          } else {
            setCoFocusBanner(`已加入雲端自習室 #${data.room_code}（房主契約 ${safeMinutes} 分鐘）`);
          }
          return;
        }
        setCoFocusBanner(
          res.status === 409
            ? '自習室已達 8 人上限'
            : res.status === 429
              ? '嘗試加入過於頻繁，請稍後再試'
              : '找不到此 4 位數房號或連線異常'
        );
        return;
      } catch {
        // Offline preview fallback
      }
    }
    coFocusMemberTokenRef.current = null;
    setCoFocusRoomCode(cleaned);
    setCoFocusIsHost(false);
    setCoFocusMyMemberId('joiner_me');
    setCoFocusPeers(buildEightPeerSquad(userProfileRef.current.equippedIrisId, false).slice(0, 1));
    setCoFocusBanner(`已加入共生自習室 #${cleaned}（本地預覽）`);
  }, [backendOnline, backendUrl, coFocusDisplayName, coFocusInputCode, selectedMode, targetMinutes]);

  const pushCoFocusCameraHeartbeat = useCallback(
    async (cameraOn: boolean, frameBase64?: string | null, modeOverride?: FocusMode) => {
      const effectiveMode = modeOverride ?? selectedMode;
      const effectiveCam = effectiveMode === 'DESK_LOCK' ? false : cameraOn;
      const cleanFrame = effectiveCam ? sanitizeCoFocusJpegBase64(frameBase64) : null;
      if (effectiveCam && cleanFrame) setCoFocusMyFrameB64(cleanFrame);
      if (!effectiveCam) setCoFocusMyFrameB64(null);
      const validUrl = validateBackendBaseUrl(backendUrl);
      if (
        !backendOnline ||
        !validUrl ||
        !coFocusRoomCode ||
        !isValidRoomCode(coFocusRoomCode) ||
        !coFocusMyMemberId ||
        !coFocusMemberTokenRef.current
      ) {
        return;
      }
      try {
        const res = await fetch(`${validUrl}/api/v1/rooms/${coFocusRoomCode}/heartbeat`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${coFocusMemberTokenRef.current}`,
          },
          body: JSON.stringify({
            member_id: coFocusMyMemberId,
            mood: phase === 'focusing' ? (isDistractedLock ? 'ANGRY' : 'IDLE') : 'IDLE',
            focus_score: 100,
            anger_level: angerLevel,
            is_petting: isPettingEye,
            distracted_sec: distractedElapsedSec,
            equipped_iris_id: userProfileRef.current.equippedIrisId,
            focus_mode: effectiveMode,
            camera_enabled: effectiveCam,
            camera_frame_base64: cleanFrame,
          }),
        });
        if (res.ok) {
          const data = await res.json();
          setCoFocusSessionStatus(data.session_status === 'ACTIVE' ? 'ACTIVE' : 'WAITING');
          setCoFocusStartedAt(data.started_at ?? null);
          const remotePeers: CoFocusPeer[] = (data.members || [])
            .filter((m: any) => m.member_id !== coFocusMyMemberId)
            .map((m: any) => ({
              memberId: m.member_id,
              displayName: m.display_name,
              equippedIrisId: (m.equipped_iris_id ?? 'classic_amber') as IrisSkinId,
              focusMode: (m.focus_mode ?? 'DESK_LOCK') as FocusMode,
              cameraEnabled: Boolean(m.camera_enabled),
              mood: m.mood === 'ANGRY' ? 'ANGRY' : 'IDLE',
              angerLevel: m.anger_level ?? 1,
              distractedSec: m.distracted_sec ?? 0,
              focusScore: m.focus_score ?? 100,
              cheersCount: m.cheers_count ?? 0,
            }));
          if (remotePeers.length > 0) {
            setCoFocusPeers(remotePeers);
            const first = remotePeers[0];
            setCoFocusPeerDistracted(first.mood === 'ANGRY');
          }
          const peer = (data.members || []).find((m: any) => m.member_id !== coFocusMyMemberId);
          if (peer) {
            setCoFocusPeerFrameB64(
              peer.camera_enabled ? sanitizeCoFocusJpegBase64(peer.camera_frame_base64) : null
            );
          }
          const me = (data.members || []).find((m: any) => m.member_id === coFocusMyMemberId);
          if (me?.pending_cheer_from) {
            setCoFocusBanner(`❤️ ${me.pending_cheer_from} 給了你一個無聲喝水打氣`);
          }
          if (
            data.session_status === 'ACTIVE' &&
            data.started_at &&
            data.started_at !== activeSyncedStartAtRef.current &&
            phase === 'setup' &&
            !coFocusIsHost
          ) {
            const safeMinutes = clampSyncedTargetMinutes(data.target_minutes ?? targetMinutes);
            if (!isExpiredSyncedStart(safeMinutes, data.started_at)) {
              const hostPeer = (data.members || []).find((m: any) => m.member_id === data.host_member_id);
              setPendingCoFocusSyncInvite({
                roomCode: data.room_code,
                roomTitle: data.room_title ?? coFocusRoomTitle,
                hostName: hostPeer?.display_name ?? '房主',
                targetMinutes: safeMinutes,
                taskTitle: data.task_title ?? '',
                startedAtIso: data.started_at,
              });
              setCoFocusBanner(`⚡ 房主已發起 ${safeMinutes}m 共學同步，請確認加入`);
            }
          }
        }
      } catch {
        // Offline resilience
      }
    },
    [
      angerLevel,
      backendOnline,
      backendUrl,
      coFocusIsHost,
      coFocusMyMemberId,
      coFocusRoomCode,
      coFocusRoomTitle,
      distractedElapsedSec,
      isDistractedLock,
      isPettingEye,
      phase,
      selectedMode,
      targetMinutes,
    ]
  );

  const applyCoFocusCameraToggle = useCallback(
    (nextCam: boolean) => {
      let nextMode = selectedMode;
      if (nextCam && selectedMode === 'DESK_LOCK') {
        nextMode = 'STAND_GAZE';
        setSelectedMode('STAND_GAZE');
        setCoFocusBanner('📷 已開啟鏡頭互看，自動切換為「立架視線陪伴」');
      }
      setCoFocusCameraEnabled(nextCam);
      if (!nextCam) setCoFocusMyFrameB64(null);
      pushCoFocusCameraHeartbeat(nextCam, null, nextMode);
    },
    [pushCoFocusCameraHeartbeat, selectedMode]
  );

  useEffect(() => {
    if (selectedMode === 'DESK_LOCK' && coFocusCameraEnabled) {
      setCoFocusCameraEnabled(false);
      setCoFocusMyFrameB64(null);
      setCoFocusBanner('🔒 桌面防拿模式省電關閉鏡頭（眼靈維持看書陪伴狀態）');
      pushCoFocusCameraHeartbeat(false, null, 'DESK_LOCK');
    } else if (coFocusRoomCode) {
      pushCoFocusCameraHeartbeat(coFocusCameraEnabled, coFocusMyFrameB64, selectedMode);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectedMode]);

  useEffect(() => {
    if (!backendOnline || !coFocusRoomCode || !coFocusMyMemberId) return;
    const t = setInterval(() => {
      pushCoFocusCameraHeartbeat(coFocusCameraEnabled, coFocusMyFrameB64);
    }, 2000);
    return () => clearInterval(t);
  }, [
    backendOnline,
    coFocusCameraEnabled,
    coFocusMyMemberId,
    coFocusMyFrameB64,
    coFocusRoomCode,
    pushCoFocusCameraHeartbeat,
  ]);

  const handleNudgeCoFocusPeer = useCallback(
    (peerName = '小宇 · 盟友') => {
      setCoFocusBanner(`已向 ${peerName} 發出隔空震動催促提醒 ⚡`);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Heavy).catch(() => { });
    },
    []
  );

  const handleLeaveCoFocusRoom = useCallback(() => {
    const code = coFocusRoomCode;
    const tok = coFocusMemberTokenRef.current;
    const validUrl = validateBackendBaseUrl(backendUrl);
    activeSyncedStartAtRef.current = null;
    coFocusMemberTokenRef.current = null;
    setPendingCoFocusSyncInvite(null);
    setCoFocusCameraEnabled(false);
    setCoFocusMyFrameB64(null);
    setCoFocusPeerFrameB64(null);
    setCoFocusRoomCode(null);
    setCoFocusMyMemberId(null);
    setCoFocusSessionStatus('WAITING');
    setCoFocusStartedAt(null);
    setCoFocusPeers([]);
    setCoFocusSelectedSpotlightId(null);
    setCoFocusBanner('');
    if (backendOnline && validUrl && code && isValidRoomCode(code) && tok) {
      fetch(`${validUrl}/api/v1/rooms/${code}/leave`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${tok}` },
      }).catch(() => { });
    }
  }, [backendOnline, backendUrl, coFocusRoomCode]);

  const acceptPendingCoFocusSyncInvite = useCallback(() => {
    if (!pendingCoFocusSyncInvite) return;
    const invite = pendingCoFocusSyncInvite;
    setPendingCoFocusSyncInvite(null);
    if (isExpiredSyncedStart(invite.targetMinutes, invite.startedAtIso)) {
      setCoFocusBanner('此同步倒數已結束，請等待房主開新契約');
      return;
    }
    const safeMin = clampSyncedTargetMinutes(invite.targetMinutes);
    setTargetMinutes(safeMin);
    if (invite.taskTitle && !taskTitleRef.current.trim()) {
      setTaskTitle(invite.taskTitle);
    }
    activeSyncedStartAtRef.current = invite.startedAtIso;
    beginFocusFlow({
      forceCoFocus: true,
      overrideRoomCode: invite.roomCode,
      overrideMinutes: safeMin,
      overrideStartedAt: invite.startedAtIso,
    });
  }, [beginFocusFlow, pendingCoFocusSyncInvite]);

  const declinePendingCoFocusSyncInvite = useCallback(() => {
    handleLeaveCoFocusRoom();
    setCoFocusBanner('已略過遠端共學同步邀請');
  }, [handleLeaveCoFocusRoom]);

  const handleCheerCoFocusPeer = useCallback(
    async (memberId: string, peerName: string, emoji = '❤️') => {
      setCoFocusPeers((prev) =>
        prev.map((p) => (p.memberId === memberId ? { ...p, cheersCount: p.cheersCount + 1 } : p))
      );
      setCoFocusBanner(`${emoji} 已對 ${peerName} 送出無聲比讚 / 一起喝口水鼓勵`);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
      const validUrl = validateBackendBaseUrl(backendUrl);
      if (
        backendOnline &&
        validUrl &&
        coFocusRoomCode &&
        isValidRoomCode(coFocusRoomCode) &&
        coFocusMyMemberId &&
        coFocusMemberTokenRef.current
      ) {
        try {
          await fetch(`${validUrl}/api/v1/rooms/${coFocusRoomCode}/cheer`, {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              Authorization: `Bearer ${coFocusMemberTokenRef.current}`,
            },
            body: JSON.stringify({
              from_member_id: coFocusMyMemberId,
              target_member_id: memberId,
              reaction_emoji: emoji,
            }),
          });
        } catch {
          // Keep optimistic UI increment
        }
      }
    },
    [backendOnline, backendUrl, coFocusMyMemberId, coFocusRoomCode]
  );

  const handleExpandEightSquad = useCallback(() => {
    setCoFocusPeers(buildEightPeerSquad(userProfileRef.current.equippedIrisId, coFocusPeerDistracted));
    setCoFocusBanner('👁️ 已載入 8 人共學班底（全員 8 席同畫面共學監督）');
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => { });
  }, [coFocusPeerDistracted]);

  // 1Hz Contract & Safety-Valve Countdown Loop
  useEffect(() => {
    if (phase !== 'focusing') return;
    const timer = setInterval(() => {
      if (isBlinkRestingRef.current) {
        setBlinkRestRemainingSec((prev) => {
          if (prev <= 1) {
            endBlinkBreak();
            return 0;
          }
          return prev - 1;
        });
        return;
      }
      if (isForgivenessActiveRef.current) {
        setForgivenessRemainingSec((prev) => {
          if (prev <= 1) {
            endForgivenessPass();
            return 0;
          }
          return prev - 1;
        });
        return;
      }
      if (isDistractedLockRef.current) return;
      elapsedContractSecRef.current += 1;
      setContractRemainingSec((prev) => {
        if (prev <= 1) {
          clearInterval(timer);
          completeContractSuccess();
          return 0;
        }
        return prev - 1;
      });
    }, 1000);
    return () => clearInterval(timer);
  }, [completeContractSuccess, endBlinkBreak, endForgivenessPass, phase]);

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
        if (isForgivenessActiveRef.current || isBlinkRestingRef.current) {
          return;
        }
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
        const distCount = statsRef.current.distractions;
        const trig = getTriggerKindForReason(analysis.reason);
        setActiveTrigger(trig);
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
        const hr = new Date().getHours();
        const tone = userProfileRef.current.personalityId;
        const speech = getDynamicSpeechBubble(trig, 1, distCount, hr, tone, taskTitleRef.current);
        setIslandSpeech(speech);
        setRecoverySeconds(0);
        setReason(buildGoalReflectionReason(analysis.reason, taskTitleRef.current));
        Haptics.notificationAsync(Haptics.NotificationFeedbackType.Error).catch(() => { });
        Notifications.cancelAllScheduledNotificationsAsync()
          .then(async () => {
            await Notifications.scheduleNotificationAsync({
              content: { title: '💢', body: speech },
              trigger: null,
            });
            // Queue escalating alerts with dynamic contextual copy
            const delays = [
              { sec: 6, lv: 2, mark: '💢💢' },
              { sec: 10, lv: 3, mark: '💢💢' },
              { sec: 13, lv: 4, mark: '💢💢💢' },
              { sec: 16, lv: 4, mark: '💢💢💢' },
            ];
            for (const d of delays) {
              await Notifications.scheduleNotificationAsync({
                content: {
                  title: d.mark,
                  body: getDynamicSpeechBubble(trig, d.lv, distCount, hr, tone, taskTitleRef.current),
                },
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

  // Pause 60fps idle eye animation during OLED sleep, resting, or forgiveness
  useEffect(() => {
    if (phase !== 'focusing' || isDistractedLock || isOledSleep || isBlinkResting) return;
    const timer = setInterval(() => {
      const t = Date.now() / 1800;
      setIdleLook({
        yaw: Math.sin(t) * 8,
        pitch: Math.cos(t * 0.7) * 5,
      });
    }, 120);
    return () => clearInterval(timer);
  }, [isBlinkResting, isDistractedLock, isOledSleep, phase]);

  // Natural endogenous blinking during active focus (~4.3s–6.8s, per Ruhland et al., 2015)
  useEffect(() => {
    if (
      phase !== 'focusing' ||
      isDistractedLock ||
      isOledSleep ||
      isBlinkResting ||
      joyfulMood ||
      isPettingEye ||
      isEyePoked ||
      isForgivenessActive ||
      gazeState === 'DISTRACTED'
    ) {
      setIsNaturalBlinking(false);
      return;
    }

    let cancelled = false;
    let waitTimer: ReturnType<typeof setTimeout> | null = null;
    let openTimer: ReturnType<typeof setTimeout> | null = null;

    const scheduleNext = (delayOverrideMs?: number) => {
      if (cancelled) return;
      const delayMs = delayOverrideMs ?? 4300 + Math.random() * 2500;
      waitTimer = setTimeout(() => {
        if (cancelled) return;
        setIsNaturalBlinking(true);
        openTimer = setTimeout(() => {
          if (cancelled) return;
          setIsNaturalBlinking(false);
          if (Math.random() < 0.18) {
            scheduleNext(240);
          } else {
            scheduleNext();
          }
        }, 110);
      }, delayMs);
    };

    scheduleNext(3400);
    return () => {
      cancelled = true;
      if (waitTimer) clearTimeout(waitTimer);
      if (openTimer) clearTimeout(openTimer);
      setIsNaturalBlinking(false);
    };
  }, [
    gazeState,
    isBlinkResting,
    isDistractedLock,
    isEyePoked,
    isForgivenessActive,
    isOledSleep,
    isPettingEye,
    joyfulMood,
    phase,
  ]);

  // Mode 1: Gyroscope/Accel loop; Modes 2 & 3: YOLO Eye-Focus loop (ignores phone motion!)
  useEffect(() => {
    if (
      phase !== 'focusing' ||
      isDistractedLock ||
      isDeskSettling ||
      isBlinkResting ||
      isForgivenessActive
    ) {
      return;
    }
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
        const trig = getTriggerKindForReason(analysis.reason);
        setActiveTrigger(trig);
        setIslandSpeech(
          getDynamicSpeechBubble(
            trig,
            1,
            statsRef.current.distractions,
            new Date().getHours(),
            userProfileRef.current.personalityId,
            taskTitleRef.current
          )
        );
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
        setReason(buildGoalReflectionReason(analysis.reason, taskTitleRef.current));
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
    isBlinkResting,
    isDeskSettling,
    isDistractedLock,
    isForgivenessActive,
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
        const elapsedMs = Math.max(0, Date.now() - distractedSinceMsRef.current);
        const elapsed = elapsedMs / 1000;
        if (
          isDeskMode &&
          activeTriggerRef.current === 'deskPickup' &&
          cur.isFlatResting &&
          cur.gyroPeakRadS <= 0.4 &&
          cur.accelDeltaG <= 0.12 &&
          peakAngerRef.current <= 1 &&
          elapsedMs <= 1500
        ) {
          cur.calibrateBaseline();
          Notifications.cancelAllScheduledNotificationsAsync().catch(() => { });
          statsRef.current.distractions = Math.max(0, statsRef.current.distractions - 1);
          setIsDistractedLock(false);
          setShowIslandAlert(false);
          setAngerLevel(1);
          setDistractedElapsedSec(0);
          setRecoverySeconds(0);
          distractedSinceMsRef.current = null;
          peakAngerRef.current = 1;
          setGazeState('FOCUSED');
          lastStateRef.current = 'FOCUSED';
          setJoyfulMood(true);
          setIsDeskSettling(true);
          const praise = getSelfRestraintPraise(userProfileRef.current.personalityId, taskTitleRef.current);
          setReason(praise);
          showTransientCalmMessage(praise, 2400);
          Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success).catch(() => { });
          setTimeout(() => setJoyfulMood(false), 1850);
          return;
        }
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

  const handleCameraFrameAnalyzed = useCallback(
    (res: CameraFrameTelemetry) => {
      setFaceDetected(res.faceDetected);
      setEyeCount(res.eyeCount);
      setCameraYawDeg(res.estimatedYawDeg);
      setCameraPitchDeg(res.estimatedPitchDeg);
      if (
        phase === 'focusing' &&
        res.faceDetected &&
        headResonanceDetectorRef.current.ingest(
          res.estimatedYawDeg,
          lastStateRef.current,
          isBlinkRestingRef.current,
          isDistractedLockRef.current
        )
      ) {
        setHeadResonanceTiltDeg(-5);
        showTransientCalmMessage(
          getNoteResonanceWhisper(userProfileRef.current.personalityId),
          1900
        );
        Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
        if (headResonanceTimerRef.current) clearTimeout(headResonanceTimerRef.current);
        headResonanceTimerRef.current = setTimeout(() => {
          setHeadResonanceTiltDeg(0);
        }, 1550);
      }
    },
    [phase, showTransientCalmMessage]
  );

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
        <AbyssEye
          gazeState="FOCUSED"
          yawDeg={0}
          pitchDeg={0}
          irisStyleId={userProfile.equippedIrisId}
          size={isLandscape ? 164 : 220}
          paused
        />
        <Text style={styles.calibratingTitle}>瞬間校正完成...</Text>
      </View>
    );
  }

  const renderCoFocusMembersGrid = () => {
    const peersPool =
      coFocusPeers.length > 0
        ? coFocusPeers
        : buildEightPeerSquad(userProfile.equippedIrisId, coFocusPeerDistracted).slice(0, 1);
    const isMultiGrid = peersPool.length >= 2;
    if (isMultiGrid) {
      const slots = [
        ...peersPool.map((p) => ({ kind: 'peer' as const, peer: p })),
        { kind: 'me' as const, peer: null },
      ];
      const rows: (typeof slots)[] = [];
      for (let r = 0; r < slots.length; r += 3) {
        rows.push(slots.slice(r, r + 3));
      }
      return (
        <View style={styles.eightMemberGridWrap}>
          {rows.map((row, rIdx) => (
            <View key={`row_${rIdx}`} style={styles.eightMemberGridRow}>
              {row.map((slot, cIdx) => {
                const idx = rIdx * 3 + cIdx;
                if (slot.kind === 'peer' && slot.peer) {
                  const peer = slot.peer;
                  const peerDist = peer.mood === 'ANGRY';
                  const peerMode: FocusMode = peer.focusMode ?? 'DESK_LOCK';
                  return (
                    <View
                      key={peer.memberId}
                      style={[
                        styles.eightMemberGridCard,
                        peerDist && { borderColor: '#DC2626', borderWidth: 1.5 },
                      ]}
                    >
                      <PupilPortalView
                        size={72}
                        cameraEnabled={peer.cameraEnabled}
                        remoteFrameBase64={idx === 0 ? coFocusPeerFrameB64 : null}
                        irisStyleId={peer.equippedIrisId}
                        isDistracted={peerDist}
                        angerLevel={Math.max(1, peer.angerLevel)}
                        focusMode={peerMode}
                        phaseOffset={idx * 0.95}
                        cadence={0.96 + idx * 0.05}
                      />
                      <Text style={styles.gridMemberName} numberOfLines={1}>
                        {peer.displayName}
                      </Text>
                      <Text style={[styles.gridMemberStatus, peerDist && { color: '#DC2626' }]} numberOfLines={1}>
                        {peerDist
                          ? `💢 ${peer.distractedSec}s · Lv.${peer.angerLevel}`
                          : peer.cameraEnabled
                            ? `👁️ 監視 ${peer.focusScore}%`
                            : peerMode === 'HANDHELD'
                              ? `📱 平板 ${peer.focusScore}%`
                              : `📖 專注 ${peer.focusScore}%`}
                      </Text>
                      <View style={{ flexDirection: 'row', gap: 5, marginTop: 2 }}>
                        <TouchableOpacity
                          onPress={() => handleNudgeCoFocusPeer(peer.displayName)}
                          style={[styles.gridMiniNudgeBtn, peerDist && { backgroundColor: '#DC2626' }]}
                        >
                          <Text style={styles.gridMiniBtnText}>催促⚡</Text>
                        </TouchableOpacity>
                        <TouchableOpacity
                          onPress={() => handleCheerCoFocusPeer(peer.memberId, peer.displayName)}
                          style={styles.gridMiniCheerBtn}
                        >
                          <Text style={styles.gridMiniCheerText}>❤️{peer.cheersCount}</Text>
                        </TouchableOpacity>
                      </View>
                    </View>
                  );
                }
                return (
                  <View key="self_seat" style={styles.eightMemberGridCard}>
                    <PupilPortalView
                      size={72}
                      cameraEnabled={coFocusCameraEnabled}
                      useLocalCamera={true}
                      remoteFrameBase64={coFocusMyFrameB64}
                      irisStyleId={userProfile.equippedIrisId}
                      isDistracted={false}
                      focusMode={selectedMode}
                      phaseOffset={2.63}
                      cadence={1.17}
                      onCaptureFrame={(b64) => pushCoFocusCameraHeartbeat(true, b64)}
                    />
                    <Text style={styles.gridMemberName} numberOfLines={1}>我 (自己)</Text>
                    <Text
                      style={[styles.gridMemberStatus, coFocusCameraEnabled && { color: '#D97706' }]}
                      numberOfLines={1}
                    >
                      {coFocusCameraEnabled
                        ? '📷 鏡頭互看中'
                        : selectedMode === 'HANDHELD'
                          ? '📱 眼靈看平板中'
                          : '📖 眼靈自己看書中'}
                    </Text>
                    <View style={styles.gridSelfStatusBadge}>
                      <Text style={styles.gridSelfStatusText}>👁️ 守護中</Text>
                    </View>
                  </View>
                );
              })}
            </View>
          ))}
        </View>
      );
    }

    return (
      <View style={{ flexDirection: 'row', gap: 8 }}>
        {peersPool.slice(0, 1).map((peer, idx) => {
          const peerDistracted = peer.mood === 'ANGRY';
          const peerMode: FocusMode = peer.focusMode ?? 'DESK_LOCK';
          return (
            <View
              key={peer.memberId}
              style={[styles.portalCardBig, { paddingTop: 14, paddingHorizontal: 10 }]}
            >
              <PupilPortalView
                size={152}
                cameraEnabled={peer.cameraEnabled}
                remoteFrameBase64={idx === 0 ? coFocusPeerFrameB64 : null}
                irisStyleId={peer.equippedIrisId}
                isDistracted={peerDistracted}
                angerLevel={Math.max(1, peer.angerLevel)}
                focusMode={peerMode}
                phaseOffset={0}
                cadence={1}
              />
              <Text style={styles.skinTitle} numberOfLines={1}>{peer.displayName}</Text>
              <Text style={[styles.skinReq, peerDistracted && { color: '#DC2626' }]} numberOfLines={1}>
                {peerDistracted
                  ? `💢 偷滑 ${peer.distractedSec}s · Lv.${peer.angerLevel}`
                  : peer.cameraEnabled
                    ? `👁️ 監視讀書 ${peer.focusScore}%`
                    : peerMode === 'HANDHELD'
                      ? `📱 平板 ${peer.focusScore}%`
                      : `專注 ${peer.focusScore}%`}
              </Text>
              <View style={{ flexDirection: 'row', gap: 5, marginTop: 2 }}>
                <TouchableOpacity
                  onPress={() => handleNudgeCoFocusPeer(peer.displayName)}
                  style={[styles.nudgeBtn, peerDistracted && { backgroundColor: '#DC2626' }]}
                >
                  <Text style={styles.nudgeBtnText}>隔空催促 ⚡</Text>
                </TouchableOpacity>
                <TouchableOpacity
                  onPress={() => handleCheerCoFocusPeer(peer.memberId, peer.displayName)}
                  style={styles.cheerBtn}
                >
                  <Text style={styles.cheerBtnText}>
                    {peer.cheersCount > 0 ? `❤️${peer.cheersCount}` : '+❤️'}
                  </Text>
                </TouchableOpacity>
              </View>
            </View>
          );
        })}

        <View style={[styles.portalCardSmall, { paddingTop: 14, paddingHorizontal: 10 }]}>
          <PupilPortalView
            size={108}
            cameraEnabled={coFocusCameraEnabled}
            useLocalCamera={true}
            remoteFrameBase64={coFocusMyFrameB64}
            irisStyleId={userProfile.equippedIrisId}
            isDistracted={false}
            focusMode={selectedMode}
            phaseOffset={2.63}
            cadence={1.17}
            onCaptureFrame={(b64) => pushCoFocusCameraHeartbeat(true, b64)}
          />
          <Text style={styles.skinTitle} numberOfLines={1}>我 (自己)</Text>
          <Text style={[styles.skinReq, coFocusCameraEnabled && { color: '#D97706' }]} numberOfLines={1}>
            {coFocusCameraEnabled
              ? '📷 鏡頭互看中'
              : selectedMode === 'HANDHELD'
                ? '📱 眼靈看平板中'
                : '📖 眼靈自己看書中'}
          </Text>
        </View>
      </View>
    );
  };

  // MARK: - Phase 3: Pure Fullscreen Living Eye / OLED Deep-Black Sleep
  if (phase === 'focusing') {
    const showHoldBar = isHoldingEnd && holdEndProgress >= 0.12;
    if (isOledSleep && !isDistractedLock && !isForgivenessActive) {
      return (
        <View
          {...stagePanResponder.panHandlers}
          style={styles.oledBlackoutStage}
        >
          <StatusBar hidden />
          {showHoldBar && (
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
                繼續按住以中斷契約 ({(HOLD_TO_END_SECONDS * (1 - holdEndProgress)).toFixed(1)}s)
              </Text>
            </View>
          )}
        </View>
      );
    }

    const mood: MascotMood = joyfulMood
      ? 'JOYFUL'
      : isBlinkResting
        ? 'RESTING'
        : moodFromGazeState(gazeState);
    const effectivePokedMood =
      isEyePoked && !isDistractedLock && !isBlinkResting && !joyfulMood && !isPettingEye;
    const moodTagText = isBlinkResting
      ? '[RESTING]'
      : isForgivenessActive
        ? '[EXEMPT]'
        : isDistractedLock
          ? '[ANGRY]'
          : isPettingEye
            ? '[PETTING]'
            : effectivePokedMood
              ? '[STARTLED]'
              : `[${mood}]`;
    const requiredUnlockSec = getPenaltyUnlockSeconds(peakAngerRef.current);
    const ringSize = isLandscape
      ? Math.min(252, Math.max(188, Math.round(windowHeight * 0.66)))
      : 284;
    const eyeSize = isLandscape ? Math.round(ringSize * 0.80) : 230;
    const ringHalf = ringSize / 2;
    const recRadius = Math.max(70, Math.round(ringSize * 0.465));
    const recCirc = 2 * Math.PI * recRadius;
    const recProgress = requiredUnlockSec > 0 ? Math.min(1, recoverySeconds / requiredUnlockSec) : 0;
    const contractProgress = contractTotalSec > 0
      ? Math.min(1, Math.max(0, (contractTotalSec - contractRemainingSec) / contractTotalSec))
      : 0;
    const contractRadius = recRadius;
    const contractCirc = 2 * Math.PI * contractRadius;
    const coolingLevel = getCoolingAngerLevel(peakAngerRef.current, recProgress);
    coolingAngerRef.current = coolingLevel;
    const ringStroke = coolingLevel >= 3 ? '#EF4444' : coolingLevel === 2 ? '#F59E0B' : '#10B981';
    const trembleIntensity = isDistractedLock
      ? Math.max(0.18, (coolingLevel / 4) * (1 - recProgress * 0.65))
      : 0;
    const cleanTaskLabel = taskTitle.trim() || `${targetMinutes}m 深淵契約`;
    const canBlinkNow = cameraEnabled && !isDistractedLock && !isBlinkResting && !isForgivenessActive;
    const canForgiveNow = !isForgivenessActive && userProfile.weeklyForgivenessPasses > 0;

    const orbRingSection = (
      <View style={styles.eyeStageCenter} pointerEvents="none">
        {isDistractedLock ? (
          <Svg width={ringSize} height={ringSize} style={styles.recoveryRingSvg}>
            <Circle
              cx={ringHalf}
              cy={ringHalf}
              r={recRadius}
              stroke="rgba(220, 38, 38, 0.20)"
              strokeWidth="7"
              fill="none"
            />
            <Circle
              cx={ringHalf}
              cy={ringHalf}
              r={recRadius}
              stroke={ringStroke}
              strokeWidth="7"
              fill="none"
              strokeDasharray={`${recCirc}`}
              strokeDashoffset={recCirc * (1 - recProgress)}
              strokeLinecap="round"
              rotation="-90"
              origin={`${ringHalf}, ${ringHalf}`}
            />
          </Svg>
        ) : (
          <Svg width={ringSize} height={ringSize} style={styles.recoveryRingSvg}>
            <Circle
              cx={ringHalf}
              cy={ringHalf}
              r={contractRadius}
              stroke="rgba(229, 223, 211, 0.72)"
              strokeWidth="4"
              fill="none"
            />
            <Circle
              cx={ringHalf}
              cy={ringHalf}
              r={contractRadius}
              stroke={isBlinkResting ? '#78716C' : '#D97706'}
              strokeWidth="4"
              fill="none"
              strokeDasharray={`${contractCirc}`}
              strokeDashoffset={contractCirc * (1 - contractProgress)}
              strokeLinecap="round"
              rotation="-90"
              origin={`${ringHalf}, ${ringHalf}`}
            />
          </Svg>
        )}

        <View style={{ zIndex: 1, elevation: 1 }}>
          <AbyssEye
            gazeState={gazeState}
            moodOverride={mood}
            irisStyleId={userProfile.equippedIrisId}
            yawDeg={eyeYaw}
            pitchDeg={eyePitch}
            angerLevel={coolingLevel}
            isPetting={isPettingEye}
            isPoked={isEyePoked}
            pokeDirection={eyePokeDirection}
            headResonanceTiltDeg={headResonanceTiltDeg}
            isBlinking={isNaturalBlinking}
            trembleIntensity={trembleIntensity}
            size={eyeSize}
          />
        </View>

        <View style={styles.guideLayerFront} pointerEvents="none">
          <PettingGuideOverlay
            visible={isDistractedLock && !isPettingEye}
            emphasized={requiresPettingToCalm(peakAngerRef.current)}
          />
        </View>
      </View>
    );

    const statusContent = (
      <>
        <Text
          style={[
            styles.fullscreenMoodTag,
            isLandscape && { marginTop: 4 },
            isDistractedLock && { color: '#991B1B' },
            effectivePokedMood && { color: '#C2410C' },
            isPettingEye && !isDistractedLock && { color: '#B45309' },
          ]}
        >
          {moodTagText}
        </Text>

        {isDistractedLock ? (
          <View style={[styles.distractNotice, isLandscape && { marginTop: 6 }]} pointerEvents="none">
            <Text style={styles.distractReason}>
              {calmInteractionMessage
                ? calmInteractionMessage
                : requiresPettingToCalm(peakAngerRef.current)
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
        ) : isBlinkResting ? (
          <Text style={[styles.safetyStatusText, isLandscape && { marginTop: 4 }]}>
            合眼護眼歇息中 · {blinkRestRemainingSec}s（視線暫停監控）
          </Text>
        ) : isForgivenessActive ? (
          <Text style={[styles.safetyStatusText, isLandscape && { marginTop: 4 }]}>
            🎟️ 豁免緊急暫離中 · 剩 {forgivenessRemainingSec}s（連勝受保護）
          </Text>
        ) : calmInteractionMessage ? (
          <View
            style={[
              styles.calmInteractionPill,
              effectivePokedMood ? styles.calmInteractionPillPoke : styles.calmInteractionPillPet,
            ]}
            pointerEvents="none"
          >
            <Text
              style={[
                styles.calmInteractionText,
                { color: effectivePokedMood ? '#C2410C' : '#B45309' },
              ]}
            >
              {calmInteractionMessage}
            </Text>
          </View>
        ) : reason ? (
          <Text style={styles.driftWhisper}>{reason}</Text>
        ) : null}
      </>
    );

    const exitHintContent = (
      <View
        style={isLandscape ? styles.exitHintInline : styles.exitHintContainer}
        pointerEvents="none"
      >
        {showHoldBar ? (
          <View style={styles.exitBarTrack}>
            <View style={[styles.exitBarFill, { width: `${holdEndProgress * 100}%` }]} />
          </View>
        ) : null}
        <Text style={styles.exitWhisper}>
          {showHoldBar
            ? `繼續按住以中斷契約 (${(HOLD_TO_END_SECONDS * (1 - holdEndProgress)).toFixed(1)}s)`
            : '長按螢幕任一處 2.5 秒中斷契約 · 輕戳/滑動摸摸眼靈'}
        </Text>
      </View>
    );

    const overlayActionButtons = (
      <View
        style={isLandscape ? styles.focusOverlayActionsInline : styles.focusOverlayActions}
        pointerEvents="box-none"
      >
        {isBlinkResting && (
          <TouchableOpacity onPress={endBlinkBreak} style={styles.safetyActionBtn}>
            <Text style={styles.safetyActionBtnText}>提前睜眼回歸專注</Text>
          </TouchableOpacity>
        )}
        {isForgivenessActive && (
          <TouchableOpacity onPress={endForgivenessPass} style={styles.safetyActionBtn}>
            <Text style={styles.safetyActionBtnText}>已處理完畢，恢復守護</Text>
          </TouchableOpacity>
        )}
        {canBlinkNow && (
          <View style={styles.blinkSlideTrack} {...blinkPanResponder.panHandlers}>
            <Text style={styles.blinkSlidePrompt}>右滑合眼歇息 60s ›</Text>
            <Animated.View
              style={[
                styles.blinkSlideKnob,
                { transform: [{ translateX: blinkKnobX }] },
              ]}
            >
              <Text style={styles.blinkSlideKnobIcon}>〰</Text>
            </Animated.View>
          </View>
        )}
        {canForgiveNow && (
          <TouchableOpacity onPress={activateForgivenessPass} style={styles.forgivenessBtn}>
            <Text style={styles.forgivenessBtnText}>
              🎟️ 有急事？用豁免券暫離 90s（剩 {userProfile.weeklyForgivenessPasses}）
            </Text>
          </TouchableOpacity>
        )}
      </View>
    );

    const isCoFocusActive = contractTrack === 'cofocus' && Boolean(coFocusRoomCode);
    const showingCoFocusGrid = isCoFocusActive && !isDistractedLock && coFocusActiveDisplay === 'grid';
    const totalActiveMembers = 1 + (coFocusPeers.length > 0 ? coFocusPeers.length : 1);

    const coFocusDisplaySwitcher = isCoFocusActive ? (
      <View style={styles.coFocusDisplaySwitcher}>
        <TouchableOpacity
          onPress={() => setCoFocusActiveDisplay('grid')}
          style={[
            styles.coFocusDisplayTab,
            coFocusActiveDisplay === 'grid' && styles.coFocusDisplayTabActive,
          ]}
        >
          <Text
            style={[
              styles.coFocusDisplayTabText,
              coFocusActiveDisplay === 'grid' && styles.coFocusDisplayTabTextActive,
            ]}
          >
            👥 {totalActiveMembers}人
          </Text>
        </TouchableOpacity>
        <TouchableOpacity
          onPress={() => setCoFocusActiveDisplay('eye')}
          style={[
            styles.coFocusDisplayTab,
            coFocusActiveDisplay === 'eye' && styles.coFocusDisplayTabActive,
          ]}
        >
          <Text
            style={[
              styles.coFocusDisplayTabText,
              coFocusActiveDisplay === 'eye' && styles.coFocusDisplayTabTextActive,
            ]}
          >
            👁️ 眼靈
          </Text>
        </TouchableOpacity>
      </View>
    ) : null;

    if (showingCoFocusGrid) {
      return (
        <SafeAreaView style={[styles.safeArea, { backgroundColor: '#FAF8F4' }]}>
          <StatusBar hidden />
          <View style={styles.activeCoFocusWrap}>
            {/* Top synced countdown + display switcher */}
            <View style={styles.activeCoFocusHeaderCard}>
              <View style={{ flex: 1 }}>
                <Text style={styles.contractTimerText} numberOfLines={1}>
                  {cleanTaskLabel} · 剩餘 {formatClockMMSS(contractRemainingSec)}
                </Text>
                <Text style={styles.modeSub} numberOfLines={1}>
                  #{coFocusRoomCode} ·{' '}
                  {FOCUS_MODES.find((m) => m.id === selectedMode)?.title ?? selectedMode} ·{' '}
                  {totalActiveMembers}/8 人共學中
                </Text>
              </View>
              {coFocusDisplaySwitcher}
            </View>

            {coFocusBanner ? (
              <View style={styles.summaryPill}>
                <Text style={[styles.summaryText, { color: '#D97706' }]} numberOfLines={1}>
                  {coFocusBanner}
                </Text>
              </View>
            ) : null}

            <FrontCameraMonitor
              enabled={cameraEnabled && !isBlinkResting && !isForgivenessActive}
              isSessionActive={true}
              headless={true}
              allowCloudFrameUpload={allowCloudFrameUpload}
              backendUrl={backendUrl}
              backendOnline={backendOnline}
              sessionId={sessionId}
              sessionToken={sessionToken}
              gyroMagRadS={motion.gyroPeakRadS}
              tiltDeltaDeg={motion.tiltDeltaDeg}
              accelDeltaG={motion.accelDeltaG}
              onFrameAnalyzed={handleCameraFrameAnalyzed}
              onBackendError={() => setBackendOnline(false)}
            />

            {renderCoFocusMembersGrid()}

            {coFocusPeers.length < 2 && <View style={{ flex: 1 }} />}

            <TouchableOpacity
              onPress={() => applyCoFocusCameraToggle(!coFocusCameraEnabled)}
              style={styles.whitelistCard}
            >
              <Text style={styles.whitelistTitle}>
                {coFocusCameraEnabled
                  ? '☑ 已開啟我的鏡頭：盟友正透過監控窗看我專注'
                  : '☐ 開啟我的鏡頭讓盟友透過監控窗互看'}
              </Text>
            </TouchableOpacity>

            <View style={styles.rowBetween}>
              {canBlinkNow ? (
                <TouchableOpacity onPress={startBlinkBreak} style={styles.healthBtn}>
                  <Text style={[styles.healthBtnText, { color: '#D97706' }]}>👁️ 合眼歇 60s</Text>
                </TouchableOpacity>
              ) : canForgiveNow ? (
                <TouchableOpacity onPress={activateForgivenessPass} style={styles.healthBtn}>
                  <Text style={styles.healthBtnText}>
                    🎟️ 豁免暫離 (剩{userProfile.weeklyForgivenessPasses})
                  </Text>
                </TouchableOpacity>
              ) : (
                <View />
              )}

              <TouchableOpacity
                activeOpacity={0.85}
                onPressIn={() => setIsHoldingEnd(true)}
                onPressOut={() => setIsHoldingEnd(false)}
                style={[
                  styles.healthBtn,
                  {
                    borderColor: '#FCA5A5',
                    backgroundColor: isHoldingEnd ? '#DC2626' : '#FFFFFF',
                  },
                ]}
              >
                <Text
                  style={[
                    styles.healthBtnText,
                    { color: isHoldingEnd ? '#FFFFFF' : '#DC2626' },
                  ]}
                >
                  {isHoldingEnd
                    ? `繼續按住退出中 ${Math.round(holdEndProgress * 100)}%`
                    : '按住 2.5s 退出共學'}
                </Text>
              </TouchableOpacity>
            </View>
          </View>
        </SafeAreaView>
      );
    }

    return (
      <View style={{ flex: 1 }}>
        <View
          {...stagePanResponder.panHandlers}
          style={[
            styles.fullscreenStage,
            isDistractedLock && styles.fullscreenAngryTint,
            isForgivenessActive && styles.fullscreenExemptTint,
          ]}
        >
          <StatusBar hidden />
          <DynamicIslandAlertDrop
            visible={showIslandAlert}
            speech={islandSpeech}
            trigger={activeTrigger}
            distractionCount={Math.max(1, statsRef.current.distractions)}
            yawDeg={motion.tiltYawDeg * 1.1}
            pitchDeg={motion.tiltPitchDeg * 1.1}
            angerLevel={angerLevel}
            distractedElapsedSec={distractedElapsedSec}
            personality={userProfile.personalityId}
            irisStyleId={userProfile.equippedIrisId}
          />

          {/* YOLO camera only runs in camera-enabled modes (OFF in DESK_LOCK / resting) */}
          <FrontCameraMonitor
            enabled={cameraEnabled && !isBlinkResting && !isForgivenessActive}
            isSessionActive={true}
            headless={true}
            allowCloudFrameUpload={allowCloudFrameUpload}
            backendUrl={backendUrl}
            backendOnline={backendOnline}
            sessionId={sessionId}
            sessionToken={sessionToken}
            gyroMagRadS={motion.gyroPeakRadS}
            tiltDeltaDeg={motion.tiltDeltaDeg}
            accelDeltaG={motion.accelDeltaG}
            onFrameAnalyzed={handleCameraFrameAnalyzed}
            onBackendError={() => setBackendOnline(false)}
          />

          {isLandscape ? (
            <View style={styles.fullscreenLandscapeRow} pointerEvents="box-none">
              <View style={styles.fullscreenLandscapeLeft} pointerEvents="none">
                {orbRingSection}
              </View>
              <View style={styles.fullscreenLandscapeRight} pointerEvents="box-none">
                {!isDistractedLock && (
                  <View style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}>
                    <View style={styles.contractTimerPillInline} pointerEvents="none">
                      <Text style={styles.contractTimerText}>
                        {cleanTaskLabel} · 剩餘 {formatClockMMSS(contractRemainingSec)}
                      </Text>
                    </View>
                    {coFocusDisplaySwitcher}
                  </View>
                )}
                {statusContent}
                {overlayActionButtons}
                {exitHintContent}
              </View>
            </View>
          ) : (
            <>
              {!isDistractedLock && (
                <View style={[styles.contractTimerPill, { flexDirection: 'row', alignItems: 'center', gap: 8 }]}>
                  <Text style={styles.contractTimerText}>
                    {cleanTaskLabel} · 剩餘 {formatClockMMSS(contractRemainingSec)}
                  </Text>
                  {coFocusDisplaySwitcher}
                </View>
              )}
              {orbRingSection}
              {statusContent}
              {exitHintContent}
            </>
          )}
        </View>

        {/* In Portrait, sibling overlay sits above stagePanResponder so controls never conflict */}
        {!isLandscape && overlayActionButtons}
      </View>
    );
  }

  // MARK: - Phase 4: Contract Completion Victory & Reward Petting Screen
  if (phase === 'victory') {
    const rec = victoryRecord;
    const avgInt = Math.round(rec?.averageFocusScore ?? 100);
    const distCount = rec?.distractionCount ?? 0;
    const totalXp = (rec?.xpEarned ?? 0) + victoryBonusXp;
    const resolvedTitle = rec?.taskTitle ?? '深淵專注契約';
    const resolvedMins = rec?.targetMinutes ?? targetMinutes;

    const victoryInner = (
      <View style={styles.victoryStage}>
        <View style={styles.victoryTopPill}>
          <Text style={styles.victoryTopPillText}>
            契約達成 · 完美守護 {resolvedMins} 分鐘
          </Text>
        </View>

        <View style={styles.victoryEyeTouchArea} {...victoryPanResponder.panHandlers}>
          <View style={styles.eyeStageCenter} pointerEvents="none">
            <View style={{ zIndex: 1, elevation: 1 }}>
              <AbyssEye
                gazeState="FOCUSED"
                moodOverride={victoryIsPetting ? 'JOYFUL' : undefined}
                irisStyleId={userProfile.equippedIrisId}
                yawDeg={0}
                pitchDeg={0}
                isPetting={victoryIsPetting}
                interactiveSquish
                size={isLandscape ? 164 : 206}
              />
            </View>
            <View style={styles.guideLayerFront} pointerEvents="none">
              <PettingGuideOverlay visible={true} emphasized={false} />
            </View>
          </View>
        </View>

        <Text style={[styles.victoryPetHint, victoryPetBonusCount > 0 && { color: '#B45309' }]}>
          {victoryPetBonusCount > 0
            ? `摸頭嘉獎成功！親密獎勵 +${victoryBonusXp} XP (${victoryPetBonusCount}/5)`
            : '左右滑動摸摸眼靈頭頂，給它滿滿嘉獎（最高 +25 XP）'}
        </Text>

        <View style={styles.narrativePill}>
          <Text style={styles.narrativePillText}>
            🕰️ {buildReflectiveNarrative(userProfile, victoryRecord)}
          </Text>
        </View>

        <View style={styles.victoryCard}>
          <View style={styles.victoryMetricsRow}>
            <View style={styles.victoryMetricCol}>
              <Text style={[styles.victoryMetricVal, { color: '#D97706' }]}>{avgInt}%</Text>
              <Text style={styles.victoryMetricLbl}>專注度</Text>
            </View>
            <View style={styles.victoryDivider} />
            <View style={styles.victoryMetricCol}>
              <Text style={styles.victoryMetricVal}>{distCount} 次</Text>
              <Text style={styles.victoryMetricLbl}>破戒抓包</Text>
            </View>
            <View style={styles.victoryDivider} />
            <View style={styles.victoryMetricCol}>
              <Text style={[styles.victoryMetricVal, { color: '#D97706' }]}>+{totalXp}</Text>
              <Text style={styles.victoryMetricLbl}>眼靈 XP</Text>
            </View>
          </View>
          <View style={styles.victoryCardSep} />
          <Text style={styles.victoryCardSub}>
            {resolvedTitle} · 連勝延續 {userProfile.streakDays} 天 🔥
          </Text>
        </View>

        <TouchableOpacity
          onPress={() => {
            Share.share({
              message: `👁️ AbyssGaze 契約達成：「${resolvedTitle}」完成 ${resolvedMins} 分鐘守護！專注度 ${avgInt}% · 抓包 ${distCount} 次 · 獲得 +${totalXp} XP（連勝 ${userProfile.streakDays} 天 🔥）`,
            }).catch(() => { });
          }}
          style={styles.victoryShareBtn}
        >
          <Text style={styles.victoryShareBtnText}>📤 分享深淵戰績卡</Text>
        </TouchableOpacity>

        <TouchableOpacity
          onPress={() => {
            setVictoryIsPetting(false);
            setVictoryRecord(null);
            setJoyfulMood(false);
            setSetupBanner('契約已順利結算並存入眼靈記憶');
            setFocusSetupStep('duration');
            setPhase('setup');
          }}
          style={styles.victoryDoneBtn}
        >
          <Text style={styles.startButtonText}>收下獎勵，回到契約大廳</Text>
        </TouchableOpacity>
      </View>
    );

    return (
      <SafeAreaView style={styles.safeArea}>
        <StatusBar style="dark" />
        {isLandscape ? (
          <ScrollView showsVerticalScrollIndicator={false} contentContainerStyle={{ paddingBottom: 16 }}>
            {victoryInner}
          </ScrollView>
        ) : (
          victoryInner
        )}
      </SafeAreaView>
    );
  }

  // MARK: - Phase 1: Contract Lobby Setup Screen + P1/P2 Tabs
  const isDrowsyNow = isProfileDrowsy(userProfile);
  const activeIrisTitle =
    IRIS_CATALOG.find((item) => item.id === userProfile.equippedIrisId)?.title ?? '經典琥珀';
  const previewSpeechText = getDynamicSpeechBubble(
    'appSwitch',
    2,
    1,
    22,
    userProfile.personalityId
  );

  return (
    <View style={styles.safeArea}>
      <StatusBar style="dark" />
      <SafeAreaView style={styles.setupTopSafeArea}>
        <View style={styles.setupFixedContent}>
          <View style={styles.retentionTopBar}>
            <View style={styles.metaPillGroup}>
              <View style={[styles.streakPill, userProfile.streakDays > 0 && styles.streakPillActive]}>
                <Text style={[styles.streakPillText, userProfile.streakDays > 0 && styles.streakPillTextActive]}>
                  🔥 {userProfile.streakDays}
                </Text>
              </View>
              <View style={styles.smallStatPill}>
                <Text style={styles.smallStatText}>
                  Lv.{getBondLevel(userProfile.bondXp)} · {userProfile.totalFocusMinutes}m
                </Text>
              </View>
            </View>
            <View style={styles.metaPillGroup}>
              {userProfile.sessionHistory.length > 0 && (
                <TouchableOpacity onPress={() => setShowHistory(true)} style={styles.smallIconBtn}>
                  <Text style={styles.smallStatText}>🕒</Text>
                </TouchableOpacity>
              )}
              <View style={styles.smallStatPill}>
                <Text style={[styles.smallStatText, userProfile.weeklyForgivenessPasses > 0 && { color: '#D97706' }]}>
                  🎟️ {userProfile.weeklyForgivenessPasses}
                </Text>
              </View>
              <TouchableOpacity onPress={() => setShowAdvanced(true)} style={styles.smallIconBtn}>
                <Text style={styles.smallStatText}>⚙️</Text>
              </TouchableOpacity>
            </View>
          </View>

          {(() => {
            const setupBody = (
              <>
                {setupTab === 'focus' && (
                  focusSetupStep === 'duration' ? (() => {
                    const isCoFocus = contractTrack === 'cofocus';
                    return (
                      <View style={{ flex: 1, gap: isCoFocus ? 8 : setupBanner ? 10 : 12 }}>
                        <View style={styles.trackSwitchWrap}>
                          <TouchableOpacity
                            onPress={() => setContractTrack('solo')}
                            style={[styles.trackSwitchBtn, contractTrack === 'solo' && styles.trackSwitchBtnActive]}
                          >
                            <Text style={[styles.trackSwitchText, contractTrack === 'solo' && styles.trackSwitchTextActive]}>
                              👤 單人專注
                            </Text>
                          </TouchableOpacity>
                          <TouchableOpacity
                            onPress={() => setContractTrack('cofocus')}
                            style={[styles.trackSwitchBtn, contractTrack === 'cofocus' && styles.trackSwitchBtnActive]}
                          >
                            <Text style={[styles.trackSwitchText, contractTrack === 'cofocus' && styles.trackSwitchTextActive]}>
                              👥 多人共學
                            </Text>
                          </TouchableOpacity>
                        </View>

                        <View style={styles.stepHeaderWrap}>
                          <Text style={styles.stepTitleText}>
                            {isCoFocus
                              ? 'Step 1 · 設定多人共學契約'
                              : isDrowsyNow
                                ? '眼靈待機 3 天了… 轉動輪盤喚醒 💤'
                                : 'Step 1 · 設定專注契約時長'}
                          </Text>
                          <Text style={styles.brandSubtitle}>
                            {isCoFocus
                              ? coFocusEntryIsJoin
                                ? '輸入 4 碼房號加入，將自動同步房主時長'
                                : '決定房間時長並自動生成 4 碼房號，下一步選守護模式'
                              : '一個步驟專注決定時間，下一步選擇守護姿勢'}
                          </Text>
                        </View>

                        {setupBanner ? (
                          <View style={styles.summaryPill}>
                            <Text style={[styles.summaryText, { color: '#EA580C' }]}>{setupBanner}</Text>
                          </View>
                        ) : null}

                        {isCoFocus && (
                          <View style={styles.trackSwitchWrap}>
                            <TouchableOpacity
                              onPress={() => setCoFocusEntryIsJoin(false)}
                              style={[styles.trackSwitchBtn, !coFocusEntryIsJoin && styles.trackSwitchBtnActive]}
                            >
                              <Text style={[styles.trackSwitchText, !coFocusEntryIsJoin && styles.trackSwitchTextActive]}>
                                ✨ 建立新房
                              </Text>
                            </TouchableOpacity>
                            <TouchableOpacity
                              onPress={() => setCoFocusEntryIsJoin(true)}
                              style={[styles.trackSwitchBtn, coFocusEntryIsJoin && styles.trackSwitchBtnActive]}
                            >
                              <Text style={[styles.trackSwitchText, coFocusEntryIsJoin && styles.trackSwitchTextActive]}>
                                🔗 輸入4碼加入
                              </Text>
                            </TouchableOpacity>
                          </View>
                        )}

                        {isCoFocus && coFocusEntryIsJoin ? (
                          coFocusRoomCode ? (
                            <View style={styles.whitelistCard}>
                              <Text style={styles.modeTitle}>已連線自習室 · #{coFocusRoomCode}</Text>
                              <Text style={styles.modeSub}>
                                {coFocusRoomTitle} · 目標 {targetMinutes} 分鐘（與房主同步鎖定）
                              </Text>
                              <Text style={styles.whitelistNote}>
                                席次 {1 + coFocusPeers.length}/8 · {coFocusSessionStatus === 'ACTIVE' ? '⚡ 同步開跑中' : '⏳ 等待房主同步啟動'}
                              </Text>
                              <TouchableOpacity
                                onPress={handleLeaveCoFocusRoom}
                                style={[styles.healthBtn, { borderColor: '#FCA5A5', alignSelf: 'flex-start' }]}
                              >
                                <Text style={[styles.healthBtnText, { color: '#DC2626' }]}>退出此房號</Text>
                              </TouchableOpacity>
                            </View>
                          ) : (
                            <View style={styles.whitelistCard}>
                              <Text style={styles.modeTitle}>輸入好友分享的 4 位數字房號</Text>
                              <Text style={styles.modeSub}>
                                加入後將自動對齊房主的專注時長與任務目標，並於下一步選擇你的現場守護模式。
                              </Text>
                              <TextInput
                                value={coFocusDisplayName}
                                onChangeText={setCoFocusDisplayName}
                                placeholder="我的暱稱（選填）"
                                placeholderTextColor="#A8A29E"
                                returnKeyType="done"
                                style={styles.taskInput}
                              />
                              <View style={styles.rowBetween}>
                                <TextInput
                                  value={coFocusInputCode}
                                  onChangeText={(txt) => setCoFocusInputCode(sanitizeRoomCodeInput(txt))}
                                  placeholder="輸入 4 碼房號 (如 8492)"
                                  placeholderTextColor="#A8A29E"
                                  keyboardType="number-pad"
                                  maxLength={4}
                                  returnKeyType="done"
                                  style={[styles.input, { flex: 1, marginRight: 8 }]}
                                />
                                <TouchableOpacity onPress={handleJoinCoFocusRoom} style={styles.joinBtn}>
                                  <Text style={styles.startButtonText}>加入</Text>
                                </TouchableOpacity>
                              </View>
                              {coFocusBanner ? (
                                <Text style={[styles.whitelistNote, { color: '#D97706' }]}>{coFocusBanner}</Text>
                              ) : null}
                            </View>
                          )
                        ) : (
                          <>
                            <View pointerEvents={isCoFocus && Boolean(coFocusRoomCode) && !coFocusIsHost ? 'none' : 'auto'}>
                              <DurationWheelDial
                                minutes={targetMinutes}
                                onChangeMinutes={setTargetMinutes}
                                irisStyleId={userProfile.equippedIrisId}
                                isDrowsy={isDrowsyNow}
                                compact={isCoFocus}
                              />
                            </View>

                            {isCoFocus ? (
                              <View style={{ flexDirection: 'row', gap: 8 }}>
                                <TextInput
                                  value={coFocusDisplayName}
                                  onChangeText={setCoFocusDisplayName}
                                  placeholder="暱稱"
                                  placeholderTextColor="#A8A29E"
                                  returnKeyType="done"
                                  style={[styles.taskInput, { width: 92 }]}
                                />
                                <TextInput
                                  value={taskTitle}
                                  onChangeText={setTaskTitle}
                                  placeholder="自習室目標（如：微積分第五章）"
                                  placeholderTextColor="#A8A29E"
                                  returnKeyType="done"
                                  style={[styles.taskInput, { flex: 1 }]}
                                />
                              </View>
                            ) : (
                              <TextInput
                                value={taskTitle}
                                onChangeText={setTaskTitle}
                                placeholder="本次任務意圖（選填，如：寫作論文第二章）"
                                placeholderTextColor="#A8A29E"
                                returnKeyType="done"
                                style={styles.taskInput}
                              />
                            )}
                          </>
                        )}

                        <View style={{ flex: 1 }} />

                        <TouchableOpacity
                          onPress={() => {
                            if (isCoFocus && !coFocusRoomCode && !coFocusEntryIsJoin) {
                              handleCreateCoFocusRoom();
                            }
                            setFocusSetupStep('mode');
                          }}
                          style={styles.startButton}
                        >
                          <Text style={styles.startButtonText}>
                            {isCoFocus ? '下一步 · 選擇共學守護模式 →' : '下一步 · 選擇守護模式 →'}
                          </Text>
                        </TouchableOpacity>
                      </View>
                    );
                  })() : (() => {
                    const isCoFocus = contractTrack === 'cofocus';
                    return (
                      <View style={{ flex: 1, gap: setupBanner ? 8 : 10 }}>
                        <View style={styles.rowBetween}>
                          <TouchableOpacity
                            onPress={() => setFocusSetupStep('duration')}
                            style={styles.backStepPill}
                          >
                            <Text style={styles.backStepText}>‹ ⏱ {formatDurationTitle(targetMinutes)}</Text>
                          </TouchableOpacity>
                          {isCoFocus && (
                            <View style={[styles.smallStatPill, { backgroundColor: '#FEF3C7' }]}>
                              <Text style={[styles.smallStatText, { color: '#B45309' }]}>
                                {coFocusRoomCode
                                  ? `👥 #${coFocusRoomCode} ${coFocusIsHost ? '· 房主' : '· 隊友'}`
                                  : '👥 新共學契約'}
                              </Text>
                            </View>
                          )}
                          {taskTitle.trim().length > 0 && (
                            <View style={[styles.smallStatPill, { backgroundColor: '#FEF3C7' }]}>
                              <Text style={[styles.smallStatText, { color: '#B45309' }]} numberOfLines={1}>
                                {taskTitle.trim()}
                              </Text>
                            </View>
                          )}
                        </View>

                        <View style={styles.stepHeaderWrap}>
                          <Text style={styles.stepTitleText}>
                            {isCoFocus ? 'Step 2 · 選擇共學現場守護模式' : 'Step 2 · 選擇現場守護模式'}
                          </Text>
                          <Text style={styles.brandSubtitle}>
                            {isCoFocus
                              ? '共學依然開啟防分心監控；關閉鏡頭則由眼靈替你看書陪讀'
                              : '啟動後即進入無干擾全螢幕或省電黑屏監控'}
                          </Text>
                        </View>

                        <ScrollView style={{ flex: 1 }} contentContainerStyle={{ gap: 10 }} showsVerticalScrollIndicator={false}>
                          <View style={styles.modeList}>
                            {FOCUS_MODES.map((mode) => {
                              const active = selectedMode === mode.id;
                              return (
                                <TouchableOpacity
                                  key={mode.id}
                                  onPress={() => setSelectedMode(mode.id)}
                                  style={[styles.modeCard, { padding: 13 }, active && styles.modeCardActive]}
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

                          {selectedMode === 'HANDHELD' && (
                            <View style={[styles.whitelistCard, { padding: 12 }]}>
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
                                    ? '☑ 允許暫時切換閱讀 App（註：未接原生 Screen Time 時無法辨識他廠 App）'
                                    : '☐ 嚴格鎖定於本畫面（預設：切離立即亮出生氣眼球）'}
                                </Text>
                              </TouchableOpacity>
                            </View>
                          )}

                          {isCoFocus && (
                            <TouchableOpacity
                              onPress={() => applyCoFocusCameraToggle(!coFocusCameraEnabled)}
                              style={[styles.whitelistCard, { padding: 12 }]}
                            >
                              <Text style={styles.whitelistTitle}>
                                {coFocusCameraEnabled
                                  ? '☑ 已開啟我的鏡頭：盟友正透過監控窗互看'
                                  : '☐ 開啟我的鏡頭讓盟友透過監控窗互看'}
                              </Text>
                              <Text style={styles.whitelistNote}>
                                {selectedMode === 'DESK_LOCK'
                                  ? '🔒 桌面防拿已省電關閉鏡頭；若開啟鏡頭將自動切至「立架視線陪伴」'
                                  : coFocusCameraEnabled
                                    ? '📷 開啟＝方格顯示實景與左上角眼靈'
                                    : selectedMode === 'HANDHELD'
                                      ? '📱 關閉鏡頭：眼靈將抱著平板陪讀'
                                      : '📖 關閉鏡頭：眼靈將安心看書陪讀'}
                              </Text>
                            </TouchableOpacity>
                          )}
                        </ScrollView>

                        <TouchableOpacity onPress={() => beginFocusFlow()} style={styles.startButton}>
                          <Text style={styles.startButtonText}>
                            {isCoFocus
                              ? '立下共學契約 · 同步開跑 ⚡'
                              : `立下 ${formatDurationTitle(targetMinutes)} 專注契約`}
                          </Text>
                        </TouchableOpacity>
                      </View>
                    );
                  })()
                )}

                {setupTab === 'sanctuary' && (
                  <View style={{ flex: 1, gap: 10 }}>
                    <View style={styles.sanctuaryHeroCard}>
                      <AbyssEye
                        gazeState="FOCUSED"
                        moodOverride={isDrowsyNow ? 'DROWSY' : undefined}
                        irisStyleId={userProfile.equippedIrisId}
                        yawDeg={0}
                        pitchDeg={0}
                        interactiveSquish
                        size={82}
                      />
                      <View style={{ flex: 1, gap: 4 }}>
                        <Text style={styles.sanctuaryTitle}>眼靈聖殿 · {activeIrisTitle}</Text>
                        <Text style={styles.sanctuarySub}>
                          Lv.{getBondLevel(userProfile.bondXp)} · {userProfile.bondXp % 150}/150 XP · {userProfile.totalFocusMinutes}m
                        </Text>
                      </View>
                    </View>

                    <Text style={styles.sectionHeading}>進化虹膜圖鑑</Text>
                    {IRIS_CATALOG.map((skin) => {
                      const unlocked = userProfile.unlockedIrisIds.includes(skin.id);
                      const equipped = userProfile.equippedIrisId === skin.id;
                      return (
                        <TouchableOpacity
                          key={skin.id}
                          onPress={() => selectIrisSkin(skin.id)}
                          style={[styles.skinCard, equipped && styles.skinCardActive]}
                        >
                          <AbyssEye
                            gazeState="FOCUSED"
                            irisStyleId={skin.id}
                            yawDeg={0}
                            pitchDeg={0}
                            size={42}
                            paused
                          />
                          <View style={{ flex: 1 }}>
                            <Text style={styles.skinTitle}>{skin.title}</Text>
                            <Text style={[styles.skinReq, unlocked && { color: '#D97706' }]}>
                              {unlocked ? '已解鎖' : `條件：${skin.requirementText}`}
                            </Text>
                          </View>
                          <View style={[styles.skinBadge, equipped && { backgroundColor: '#2B2623' }]}>
                            <Text style={[styles.skinBadgeText, equipped && { color: '#FFFFFF' }]}>
                              {equipped ? '裝備中 ✓' : unlocked ? '換裝' : '🔒 未解鎖'}
                            </Text>
                          </View>
                        </TouchableOpacity>
                      );
                    })}

                    <Text style={styles.sectionHeading}>眼靈性格聲線</Text>
                    <View style={styles.personalityRow}>
                      {PERSONALITY_OPTIONS.map((tone) => {
                        const picked = userProfile.personalityId === tone.id;
                        return (
                          <TouchableOpacity
                            key={tone.id}
                            onPress={() => selectPersonality(tone.id)}
                            style={[styles.personalityBtn, picked && styles.personalityBtnActive]}
                          >
                            <Text style={[styles.personalityText, picked && styles.personalityTextActive]}>
                              {tone.title}
                            </Text>
                          </TouchableOpacity>
                        );
                      })}
                    </View>
                    <View style={styles.voicePreviewBox}>
                      <Text style={styles.voicePreviewText} numberOfLines={1}>語氣預覽：「{previewSpeechText}」</Text>
                    </View>
                  </View>
                )}

                {setupTab === 'cofocus' && (
                  <View style={{ flex: 1, gap: 9 }}>
                    {coFocusBanner ? (
                      <View style={styles.summaryPill}>
                        <Text style={[styles.summaryText, { color: '#D97706' }]} numberOfLines={1}>
                          {coFocusBanner}
                        </Text>
                      </View>
                    ) : null}

                    {pendingCoFocusSyncInvite ? (
                      <View style={[styles.whitelistCard, { backgroundColor: '#FEF3C7', borderColor: '#F59E0B' }]}>
                        <Text style={styles.modeTitle}>
                          ⚡ 房主 {pendingCoFocusSyncInvite.hostName} 發起同步專注（{pendingCoFocusSyncInvite.targetMinutes}m）
                        </Text>
                        <Text style={styles.modeSub}>
                          開始後將鎖定螢幕休眠並啟動感測監控，請確認是否接受本次同步契約。
                        </Text>
                        <View style={{ flexDirection: 'row', gap: 8, marginTop: 6 }}>
                          <TouchableOpacity
                            onPress={acceptPendingCoFocusSyncInvite}
                            style={[styles.joinBtn, { flex: 1, backgroundColor: '#2B2623' }]}
                          >
                            <Text style={styles.startButtonText}>接受並開始</Text>
                          </TouchableOpacity>
                          <TouchableOpacity
                            onPress={declinePendingCoFocusSyncInvite}
                            style={[styles.healthBtn, { borderColor: '#FCA5A5' }]}
                          >
                            <Text style={[styles.healthBtnText, { color: '#DC2626' }]}>略過離開</Text>
                          </TouchableOpacity>
                        </View>
                      </View>
                    ) : null}

                    {coFocusRoomCode ? (() => {
                      const peersPool =
                        coFocusPeers.length > 0
                          ? coFocusPeers
                          : buildEightPeerSquad(userProfile.equippedIrisId, coFocusPeerDistracted).slice(0, 1);
                      const isMultiGrid = peersPool.length >= 2;
                      const totalMembers = 1 + peersPool.length;
                      return (
                        <View style={{ flex: 1, gap: 8 }}>
                          <View style={[styles.whitelistCard, styles.rowBetween]}>
                            <View style={{ flex: 1, gap: 2 }}>
                              <Text style={styles.modeTitle} numberOfLines={1}>
                                {coFocusRoomTitle} · #{coFocusRoomCode}
                              </Text>
                              <Text style={styles.modeSub} numberOfLines={1}>
                                {coFocusSessionStatus === 'ACTIVE' ? '⚡ 同步倒數中' : '⏳ 等待開跑'} · 目標 {targetMinutes}m · 席次 {totalMembers}/8
                              </Text>
                            </View>
                            {totalMembers < 8 && (
                              <TouchableOpacity onPress={handleExpandEightSquad} style={styles.expandEightBtn}>
                                <Text style={styles.expandEightBtnText}>載入8人班底</Text>
                              </TouchableOpacity>
                            )}
                          </View>

                          {renderCoFocusMembersGrid()}

                          {!isMultiGrid && <View style={{ flex: 1 }} />}

                          <View style={styles.coFocusModeQuickRow}>
                            <Text style={styles.gridMemberStatus}>守護模式</Text>
                            <View style={{ flexDirection: 'row', gap: 6 }}>
                              {(['DESK_LOCK', 'STAND_GAZE', 'HANDHELD'] as FocusMode[]).map((m) => {
                                const active = selectedMode === m;
                                const label = m === 'DESK_LOCK' ? '🔒 桌鎖' : m === 'STAND_GAZE' ? '📱 立架' : '📖 手持';
                                return (
                                  <TouchableOpacity
                                    key={m}
                                    onPress={() => setSelectedMode(m)}
                                    style={[
                                      styles.chip,
                                      { paddingVertical: 4, paddingHorizontal: 10 },
                                      active && { backgroundColor: '#2B2623', borderColor: '#2B2623' },
                                    ]}
                                  >
                                    <Text style={[styles.chipText, active && { color: '#FFFFFF' }]}>{label}</Text>
                                  </TouchableOpacity>
                                );
                              })}
                            </View>
                          </View>

                          <TouchableOpacity
                            onPress={() => applyCoFocusCameraToggle(!coFocusCameraEnabled)}
                            style={[styles.whitelistCard, { paddingVertical: 9 }]}
                          >
                            <Text style={styles.whitelistTitle}>
                              {coFocusCameraEnabled
                                ? '☑ 已開啟我的鏡頭：盟友正透過監控窗看我專注'
                                : '☐ 開啟我的鏡頭讓盟友透過監控窗互看'}
                            </Text>
                          </TouchableOpacity>

                          <TouchableOpacity
                            onPress={() => beginFocusFlow({ forceCoFocus: true })}
                            style={[styles.startButton, { paddingVertical: 13 }]}
                          >
                            <Text style={styles.startButtonText}>
                              🚀 立下契約 · 同步開始專注 ({formatDurationTitle(targetMinutes)})
                            </Text>
                          </TouchableOpacity>

                          <View style={styles.rowBetween}>
                            <TouchableOpacity
                              onPress={() => {
                                const next = !coFocusPeerDistracted;
                                setCoFocusPeerDistracted(next);
                                setCoFocusPeers((prev) =>
                                  prev.map((p, i) => {
                                    const targetIdx = prev.length > 2 ? Math.min(4, prev.length - 1) : 0;
                                    if (i !== targetIdx) return p;
                                    return {
                                      ...p,
                                      mood: next ? 'ANGRY' : 'IDLE',
                                      angerLevel: next ? 3 : 1,
                                      distractedSec: next ? 14 : 0,
                                      focusScore: next ? 76 : 97,
                                    };
                                  })
                                );
                              }}
                              style={styles.healthBtn}
                            >
                              <Text style={styles.healthBtnText}>
                                {coFocusPeerDistracted ? '恢復隊友專注態' : '模擬隊友分心預覽'}
                              </Text>
                            </TouchableOpacity>
                            <TouchableOpacity
                              onPress={handleLeaveCoFocusRoom}
                              style={[styles.healthBtn, { borderColor: '#FCA5A5' }]}
                            >
                              <Text style={[styles.healthBtnText, { color: '#DC2626' }]}>離開自習室</Text>
                            </TouchableOpacity>
                          </View>
                        </View>
                      );
                    })() : (
                      <View style={{ flex: 1, gap: setupBanner ? 10 : 12 }}>
                        <View style={styles.whitelistCard}>
                          <Text style={styles.modeTitle}>同儕共視監控室 · 開鏡頭互相監督</Text>
                          <Text style={styles.modeSub}>
                            開啟相機時以方形視窗互看，眼靈在左上角左右盯場；關閉相機則跳進位置自己看書伴讀！
                          </Text>
                          <View style={{ flexDirection: 'row', gap: 6, marginTop: 4, alignItems: 'center' }}>
                            <Text style={styles.gridMemberStatus}>預設守護：</Text>
                            {(['DESK_LOCK', 'STAND_GAZE', 'HANDHELD'] as FocusMode[]).map((m) => {
                              const active = selectedMode === m;
                              const label = m === 'DESK_LOCK' ? '🔒 桌鎖' : m === 'STAND_GAZE' ? '📱 立架' : '📖 手持';
                              return (
                                <TouchableOpacity
                                  key={m}
                                  onPress={() => setSelectedMode(m)}
                                  style={[
                                    styles.chip,
                                    { paddingVertical: 4, paddingHorizontal: 8 },
                                    active && { backgroundColor: '#2B2623', borderColor: '#2B2623' },
                                  ]}
                                >
                                  <Text style={[styles.chipText, active && { color: '#FFFFFF' }]}>{label}</Text>
                                </TouchableOpacity>
                              );
                            })}
                          </View>
                        </View>

                        <View style={{ alignItems: 'center', paddingVertical: 6 }}>
                          <PupilPortalView
                            size={166}
                            cameraEnabled={true}
                            irisStyleId={userProfile.equippedIrisId}
                            isDistracted={false}
                            focusMode={selectedMode}
                            phaseOffset={1.1}
                            cadence={1}
                          />
                        </View>

                        <View style={{ flex: 1 }} />

                        <View style={{ gap: 10 }}>
                          <TouchableOpacity onPress={handleCreateCoFocusRoom} style={styles.startButton}>
                            <Text style={styles.startButtonText}>
                              建立「深夜衝刺自習室」({formatDurationTitle(targetMinutes)})
                            </Text>
                          </TouchableOpacity>
                          <View style={styles.rowBetween}>
                            <TextInput
                              value={coFocusInputCode}
                              onChangeText={(txt) => setCoFocusInputCode(sanitizeRoomCodeInput(txt))}
                              placeholder="輸入 4 碼房號 (如 8492)"
                              placeholderTextColor="#A8A29E"
                              keyboardType="number-pad"
                              maxLength={4}
                              returnKeyType="done"
                              style={[styles.input, { flex: 1, marginRight: 8 }]}
                            />
                            <TouchableOpacity onPress={handleJoinCoFocusRoom} style={styles.joinBtn}>
                              <Text style={styles.startButtonText}>加入</Text>
                            </TouchableOpacity>
                          </View>
                        </View>
                      </View>
                    )}
                  </View>
                )}
              </>
            );
            return isLandscape ? (
              <ScrollView style={{ flex: 1 }} contentContainerStyle={{ paddingBottom: 14 }} showsVerticalScrollIndicator={false}>
                {setupBody}
              </ScrollView>
            ) : (
              setupBody
            );
          })()}
        </View>
      </SafeAreaView>

      <SafeAreaView style={styles.bottomTabSafeWrap}>
        <View style={styles.bottomTabBar}>
          {[
            { id: 'focus' as const, label: '專注' },
            { id: 'sanctuary' as const, label: '眼靈' },
            { id: 'cofocus' as const, label: '共學' },
          ].map((tab) => {
            const active = setupTab === tab.id;
            return (
              <TouchableOpacity
                key={tab.id}
                onPress={() => setSetupTab(tab.id)}
                style={[styles.bottomTabBtn, active && styles.bottomTabBtnActive]}
              >
                <Text style={[styles.bottomTabText, active && styles.bottomTabTextActive]}>
                  {tab.label}
                </Text>
              </TouchableOpacity>
            );
          })}
        </View>
      </SafeAreaView>

      <Modal visible={showHistory} animationType="slide" presentationStyle="pageSheet" onRequestClose={() => setShowHistory(false)}>
        <SafeAreaView style={styles.safeArea}>
          <View style={styles.modalHeader}>
            <Text style={styles.modalTitle}>專注足跡紀錄</Text>
            <TouchableOpacity onPress={() => setShowHistory(false)}>
              <Text style={styles.modalCloseText}>完成</Text>
            </TouchableOpacity>
          </View>
          <ScrollView contentContainerStyle={styles.setupContent} alwaysBounceVertical={false}>
            {userProfile.sessionHistory.map((rec) => (
              <View key={rec.id} style={styles.historyRowCard}>
                <Text style={styles.historyIcon}>
                  {rec.completionStatus === 'COMPLETED' ? '✅' : '⛔️'}
                </Text>
                <View style={{ flex: 1 }}>
                  <Text style={styles.historyTitle} numberOfLines={1}>
                    {rec.taskTitle} · {rec.modeTitle}
                  </Text>
                  <Text style={styles.historySub}>
                    目標 {rec.targetMinutes}m · 平均 {Math.round(rec.averageFocusScore)} 分 · 抓包 {rec.distractionCount} 次
                  </Text>
                </View>
                {rec.xpEarned > 0 && (
                  <Text style={styles.historyXp}>+{rec.xpEarned} XP</Text>
                )}
              </View>
            ))}
          </ScrollView>
        </SafeAreaView>
      </Modal>

      <Modal visible={showAdvanced} animationType="slide" presentationStyle="pageSheet" onRequestClose={() => setShowAdvanced(false)}>
        <SafeAreaView style={styles.safeArea}>
          <View style={styles.modalHeader}>
            <Text style={styles.modalTitle}>YOLO 後端與感測設定</Text>
            <TouchableOpacity onPress={() => setShowAdvanced(false)}>
              <Text style={styles.modalCloseText}>完成</Text>
            </TouchableOpacity>
          </View>
          <View style={styles.setupContent}>
            <View style={styles.advancedCard}>
              <Text style={styles.advLabel}>
                陀螺儀峰值：{motion.gyroPeakRadS.toFixed(2)} rad/s · 傾角：{motion.tiltDeltaDeg.toFixed(1)}°
              </Text>
              <TouchableOpacity
                onPress={() => setAllowCloudFrameUpload((v) => !v)}
                style={styles.switchRow}
              >
                <Text style={styles.whitelistNote}>
                  {allowCloudFrameUpload
                    ? '⚠️ 已手動開啟：允許上傳鏡頭影像影格至個人 FastAPI CV'
                    : '🔒 隱私防線（預設）：影像與視線僅在端側判斷，不傳送至雲端'}
                </Text>
              </TouchableOpacity>
              <FrontCameraMonitor
                enabled={cameraEnabled}
                isSessionActive={false}
                allowCloudFrameUpload={allowCloudFrameUpload}
                backendUrl={backendUrl}
                backendOnline={backendOnline}
                sessionId={sessionId}
                sessionToken={sessionToken}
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
                placeholder="https://api.abyssgaze.example"
                placeholderTextColor="#A8A29E"
              />
              {!safeBackendUrl && (
                <Text style={{ color: '#DC2626', fontSize: 11 }}>
                  僅允許 https:// 伺服器網址（開發模式僅限 127.0.0.1 / localhost）
                </Text>
              )}
              <View style={styles.rowBetween}>
                <TouchableOpacity onPress={checkHealth} style={styles.healthBtn}>
                  <Text style={styles.healthBtnText}>測試 YOLO 後端連線</Text>
                </TouchableOpacity>
                <Text style={{ color: backendOnline ? '#16A34A' : '#78716C', fontSize: 12 }}>
                  {backendOnline ? 'YOLO 後端已連線' : '端側陀螺儀待命'}
                </Text>
              </View>
            </View>
          </View>
        </SafeAreaView>
      </Modal>
    </View>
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
  setupFixedContent: {
    flex: 1,
    paddingHorizontal: 18,
    paddingTop: 10,
    paddingBottom: 12,
    gap: 12,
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
  fullscreenLandscapeRow: {
    flex: 1,
    width: '100%',
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-evenly',
    gap: 20,
    paddingVertical: 8,
  },
  fullscreenLandscapeLeft: {
    alignItems: 'center',
    justifyContent: 'center',
  },
  fullscreenLandscapeRight: {
    flex: 1,
    maxWidth: 380,
    alignItems: 'center',
    justifyContent: 'center',
    gap: 8,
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
  calmInteractionPill: {
    marginTop: 8,
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 14,
    paddingVertical: 6,
  },
  calmInteractionPillPet: {
    backgroundColor: 'rgba(254, 243, 199, 0.92)',
  },
  calmInteractionPillPoke: {
    backgroundColor: 'rgba(255, 237, 213, 0.92)',
  },
  calmInteractionText: {
    fontSize: 12,
    fontWeight: '700',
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
  exitHintInline: {
    alignItems: 'center',
    gap: 6,
    marginTop: 4,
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
  retentionTopBar: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    gap: 8,
  },
  streakPill: {
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#E5DFD3',
    borderRadius: 999,
    paddingHorizontal: 10,
    paddingVertical: 5,
  },
  streakPillActive: {
    backgroundColor: '#FEF3C7',
    borderColor: '#F59E0B',
  },
  streakPillText: {
    color: '#78716C',
    fontSize: 11,
    fontWeight: '700',
  },
  streakPillTextActive: {
    color: '#B45309',
  },
  metaPillGroup: {
    flexDirection: 'row',
    gap: 6,
  },
  smallStatPill: {
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#E5DFD3',
    borderRadius: 999,
    paddingHorizontal: 9,
    paddingVertical: 5,
  },
  smallStatText: {
    color: '#2B2623',
    fontSize: 11,
    fontWeight: '700',
  },
  contractBox: {
    gap: 8,
  },
  durationRow: {
    flexDirection: 'row',
    gap: 8,
  },
  durationPill: {
    flex: 1,
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#E5DFD3',
    borderRadius: 999,
    paddingVertical: 9,
    alignItems: 'center',
  },
  durationPillActive: {
    backgroundColor: '#2B2623',
    borderColor: '#2B2623',
  },
  durationText: {
    color: '#2B2623',
    fontSize: 13,
    fontWeight: '700',
  },
  durationTextActive: {
    color: '#FFFFFF',
  },
  taskInput: {
    backgroundColor: '#FFFFFF',
    borderRadius: 14,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 14,
    paddingVertical: 11,
    fontSize: 14,
    color: '#2B2623',
  },
  historyRow: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 8,
    paddingVertical: 4,
  },
  historyIcon: {
    fontSize: 14,
  },
  historyTitle: {
    color: '#2B2623',
    fontSize: 12,
    fontWeight: '700',
  },
  historySub: {
    color: '#78716C',
    fontSize: 11,
  },
  historyXp: {
    color: '#D97706',
    fontSize: 12,
    fontWeight: '800',
  },
  fullscreenExemptTint: {
    backgroundColor: '#FEF3C7',
  },
  contractTimerPill: {
    position: 'absolute',
    top: 56,
    backgroundColor: 'rgba(255, 255, 255, 0.88)',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 14,
    paddingVertical: 6,
  },
  contractTimerPillInline: {
    backgroundColor: 'rgba(255, 255, 255, 0.88)',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 14,
    paddingVertical: 6,
  },
  contractTimerText: {
    color: '#2B2623',
    fontSize: 12,
    fontWeight: '700',
    fontFamily: 'Courier',
  },
  safetyStatusText: {
    marginTop: 12,
    color: '#B45309',
    fontSize: 13,
    fontWeight: '700',
    textAlign: 'center',
  },
  focusOverlayActions: {
    position: 'absolute',
    bottom: 84,
    left: 24,
    right: 24,
    alignItems: 'center',
    gap: 10,
    zIndex: 300,
    elevation: 30,
  },
  focusOverlayActionsInline: {
    alignItems: 'center',
    gap: 8,
    marginTop: 4,
    zIndex: 300,
    elevation: 30,
  },
  blinkSlideTrack: {
    width: 224,
    height: 42,
    borderRadius: 999,
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#E5DFD3',
    justifyContent: 'center',
    alignItems: 'center',
  },
  blinkSlidePrompt: {
    color: '#57534E',
    fontSize: 12,
    fontWeight: '700',
    paddingLeft: 26,
  },
  blinkSlideKnob: {
    position: 'absolute',
    left: 4,
    width: 34,
    height: 34,
    borderRadius: 999,
    backgroundColor: '#D97706',
    alignItems: 'center',
    justifyContent: 'center',
  },
  blinkSlideKnobIcon: {
    color: '#FFFFFF',
    fontSize: 14,
    fontWeight: '800',
  },
  safetyActionBtn: {
    backgroundColor: '#FFFFFF',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 16,
    paddingVertical: 8,
  },
  safetyActionBtnText: {
    color: '#D97706',
    fontSize: 12,
    fontWeight: '700',
  },
  forgivenessBtn: {
    backgroundColor: 'rgba(255, 255, 255, 0.92)',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 14,
    paddingVertical: 7,
  },
  forgivenessBtnText: {
    color: '#2B2623',
    fontSize: 11,
    fontWeight: '700',
  },
  victoryStage: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: 20,
    paddingVertical: 20,
  },
  victoryTopPill: {
    backgroundColor: '#FEF3C7',
    borderRadius: 999,
    paddingHorizontal: 14,
    paddingVertical: 7,
    marginTop: 8,
  },
  victoryTopPillText: {
    color: '#B45309',
    fontSize: 12,
    fontWeight: '800',
  },
  victoryEyeTouchArea: {
    alignItems: 'center',
    justifyContent: 'center',
    paddingVertical: 10,
  },
  victoryPetHint: {
    color: '#78716C',
    fontSize: 12,
    fontWeight: '600',
    textAlign: 'center',
  },
  victoryCard: {
    width: '100%',
    backgroundColor: '#FFFFFF',
    borderRadius: 22,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 18,
    gap: 12,
  },
  victoryMetricsRow: {
    flexDirection: 'row',
    alignItems: 'center',
  },
  victoryMetricCol: {
    flex: 1,
    alignItems: 'center',
    gap: 4,
  },
  victoryMetricVal: {
    fontSize: 20,
    fontWeight: '800',
    fontFamily: 'Courier',
    color: '#2B2623',
  },
  victoryMetricLbl: {
    fontSize: 11,
    color: '#78716C',
  },
  victoryDivider: {
    width: 1,
    height: 36,
    backgroundColor: '#E5DFD3',
  },
  victoryCardSep: {
    height: 1,
    backgroundColor: '#E5DFD3',
  },
  victoryCardSub: {
    textAlign: 'center',
    fontSize: 12,
    fontWeight: '700',
    color: '#2B2623',
  },
  victoryDoneBtn: {
    width: '100%',
    backgroundColor: '#2B2623',
    borderRadius: 20,
    paddingVertical: 16,
    alignItems: 'center',
    marginBottom: 8,
  },
  victoryShareBtn: {
    width: '100%',
    backgroundColor: '#FFFFFF',
    borderRadius: 18,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingVertical: 13,
    alignItems: 'center',
  },
  victoryShareBtnText: {
    color: '#2B2623',
    fontSize: 14,
    fontWeight: '700',
  },
  bottomTabSafeWrap: {
    backgroundColor: '#FFFFFF',
    borderTopWidth: 1,
    borderTopColor: '#E5DFD3',
  },
  setupTopSafeArea: {
    flex: 1,
    backgroundColor: '#F3F1EC',
  },
  bottomTabBar: {
    flexDirection: 'row',
    backgroundColor: '#FFFFFF',
    paddingHorizontal: 16,
    paddingTop: 8,
    paddingBottom: 6,
    gap: 8,
  },
  bottomTabBtn: {
    flex: 1,
    alignItems: 'center',
    paddingVertical: 9,
    borderRadius: 14,
  },
  bottomTabBtnActive: {
    backgroundColor: '#2B2623',
  },
  bottomTabText: {
    color: '#78716C',
    fontSize: 13,
    fontWeight: '700',
  },
  bottomTabTextActive: {
    color: '#FFFFFF',
  },
  sanctuaryHeroCard: {
    flexDirection: 'row',
    backgroundColor: '#FFFFFF',
    borderRadius: 20,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 12,
    alignItems: 'center',
    gap: 14,
  },
  sanctuaryTitle: {
    color: '#2B2623',
    fontSize: 16,
    fontWeight: '800',
  },
  sanctuarySub: {
    color: '#78716C',
    fontSize: 12,
  },
  sectionHeading: {
    color: '#2B2623',
    fontSize: 14,
    fontWeight: '800',
    marginTop: 4,
  },
  skinCard: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 12,
    backgroundColor: '#FFFFFF',
    borderRadius: 18,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 12,
  },
  skinCardActive: {
    borderColor: '#D97706',
    backgroundColor: '#FFFDF8',
  },
  skinTitle: {
    color: '#2B2623',
    fontSize: 14,
    fontWeight: '700',
  },
  skinReq: {
    color: '#78716C',
    fontSize: 12,
  },
  skinBadge: {
    backgroundColor: '#F3F1EC',
    paddingHorizontal: 10,
    paddingVertical: 6,
    borderRadius: 999,
  },
  skinBadgeText: {
    color: '#2B2623',
    fontSize: 11,
    fontWeight: '700',
  },
  personalityRow: {
    flexDirection: 'row',
    gap: 8,
  },
  personalityBtn: {
    flex: 1,
    backgroundColor: '#FFFFFF',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingVertical: 10,
    alignItems: 'center',
  },
  personalityBtnActive: {
    backgroundColor: '#2B2623',
    borderColor: '#2B2623',
  },
  personalityText: {
    color: '#2B2623',
    fontSize: 12,
    fontWeight: '700',
  },
  personalityTextActive: {
    color: '#FFFFFF',
  },
  voicePreviewBox: {
    backgroundColor: '#FFFFFF',
    borderRadius: 14,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 12,
  },
  voicePreviewText: {
    color: '#78716C',
    fontSize: 12,
  },
  peerRowCard: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 12,
    backgroundColor: '#FFFFFF',
    borderRadius: 18,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 12,
  },
  nudgeBtn: {
    backgroundColor: '#2B2623',
    borderRadius: 999,
    paddingHorizontal: 12,
    paddingVertical: 8,
  },
  nudgeBtnText: {
    color: '#FFFFFF',
    fontSize: 11,
    fontWeight: '700',
  },
  joinBtn: {
    backgroundColor: '#D97706',
    borderRadius: 12,
    paddingHorizontal: 18,
    paddingVertical: 11,
    alignItems: 'center',
    justifyContent: 'center',
  },
  smallIconBtn: {
    backgroundColor: '#FFFFFF',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    width: 30,
    height: 30,
    alignItems: 'center',
    justifyContent: 'center',
  },
  stepHeaderWrap: {
    alignItems: 'center',
    gap: 2,
  },
  stepTitleText: {
    color: '#2B2623',
    fontSize: 17,
    fontWeight: '800',
  },
  backStepPill: {
    backgroundColor: '#FFFFFF',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 12,
    paddingVertical: 7,
  },
  backStepText: {
    color: '#2B2623',
    fontSize: 12,
    fontWeight: '700',
  },
  modalHeader: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: 20,
    paddingVertical: 14,
    borderBottomWidth: 1,
    borderBottomColor: '#E5DFD3',
  },
  modalTitle: {
    color: '#2B2623',
    fontSize: 16,
    fontWeight: '800',
  },
  modalCloseText: {
    color: '#D97706',
    fontSize: 15,
    fontWeight: '700',
  },
  historyRowCard: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 10,
    backgroundColor: '#FFFFFF',
    borderRadius: 16,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 12,
  },
  portalCardBig: {
    flex: 1.25,
    backgroundColor: '#FFFFFF',
    borderRadius: 22,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingVertical: 12,
    paddingHorizontal: 8,
    alignItems: 'center',
    gap: 6,
  },
  portalCardSmall: {
    flex: 1,
    backgroundColor: '#FFFFFF',
    borderRadius: 22,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingVertical: 12,
    paddingHorizontal: 8,
    alignItems: 'center',
    gap: 6,
  },
  narrativePill: {
    width: '100%',
    backgroundColor: '#FFFFFF',
    borderRadius: 12,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 12,
    paddingVertical: 8,
  },
  narrativePillText: {
    color: '#44403C',
    fontSize: 11,
    fontWeight: '600',
    lineHeight: 16,
  },
  cheerBtn: {
    backgroundColor: '#FFF1F2',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#FECDD3',
    paddingHorizontal: 9,
    paddingVertical: 6,
  },
  cheerBtnText: {
    color: '#BE123C',
    fontSize: 11,
    fontWeight: '800',
  },
  expandEightBtn: {
    backgroundColor: '#FEF3C7',
    borderRadius: 999,
    paddingHorizontal: 10,
    paddingVertical: 5,
  },
  expandEightBtnText: {
    color: '#B45309',
    fontSize: 11,
    fontWeight: '800',
  },
  satellitePill: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 6,
    backgroundColor: '#FFFFFF',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 10,
    paddingVertical: 5,
  },
  eightMemberGridWrap: {
    flex: 1,
    justifyContent: 'space-evenly',
    gap: 8,
  },
  eightMemberGridRow: {
    flex: 1,
    flexDirection: 'row',
    justifyContent: 'center',
    gap: 8,
  },
  eightMemberGridCard: {
    width: '31.5%',
    backgroundColor: '#FFFFFF',
    borderRadius: 16,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingVertical: 10,
    paddingHorizontal: 6,
    alignItems: 'center',
    justifyContent: 'center',
    gap: 4,
  },
  gridMemberName: {
    color: '#2B2623',
    fontSize: 11,
    fontWeight: '700',
  },
  gridMemberStatus: {
    color: '#78716C',
    fontSize: 10,
    fontWeight: '600',
  },
  gridMiniNudgeBtn: {
    backgroundColor: '#2B2623',
    borderRadius: 999,
    paddingHorizontal: 8,
    paddingVertical: 4,
  },
  gridMiniBtnText: {
    color: '#FFFFFF',
    fontSize: 10,
    fontWeight: '800',
  },
  gridMiniCheerBtn: {
    backgroundColor: '#FFF1F2',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#FECDD3',
    paddingHorizontal: 8,
    paddingVertical: 4,
  },
  gridMiniCheerText: {
    color: '#BE123C',
    fontSize: 10,
    fontWeight: '800',
  },
  gridSelfStatusBadge: {
    backgroundColor: '#F3F1EC',
    borderRadius: 999,
    paddingHorizontal: 9,
    paddingVertical: 4,
    marginTop: 2,
  },
  gridSelfStatusText: {
    color: '#D97706',
    fontSize: 10,
    fontWeight: '700',
  },
  trackSwitchWrap: {
    flexDirection: 'row',
    backgroundColor: '#FFFFFF',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 3,
    gap: 4,
  },
  trackSwitchBtn: {
    flex: 1,
    borderRadius: 999,
    paddingVertical: 7,
    alignItems: 'center',
  },
  trackSwitchBtnActive: {
    backgroundColor: '#2B2623',
  },
  trackSwitchText: {
    color: '#78716C',
    fontSize: 12,
    fontWeight: '700',
  },
  trackSwitchTextActive: {
    color: '#FFFFFF',
  },
  coFocusModeQuickRow: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    backgroundColor: '#FFFFFF',
    borderRadius: 14,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 12,
    paddingVertical: 8,
  },
  activeCoFocusWrap: {
    flex: 1,
    paddingHorizontal: 16,
    paddingVertical: 10,
    gap: 9,
  },
  activeCoFocusHeaderCard: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: 8,
    backgroundColor: '#FFFFFF',
    borderRadius: 16,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingHorizontal: 12,
    paddingVertical: 9,
  },
  coFocusDisplaySwitcher: {
    flexDirection: 'row',
    backgroundColor: '#F3F1EC',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 2,
    gap: 2,
  },
  coFocusDisplayTab: {
    borderRadius: 999,
    paddingHorizontal: 9,
    paddingVertical: 4,
  },
  coFocusDisplayTabActive: {
    backgroundColor: '#2B2623',
  },
  coFocusDisplayTabText: {
    color: '#78716C',
    fontSize: 11,
    fontWeight: '700',
  },
  coFocusDisplayTabTextActive: {
    color: '#FFFFFF',
  },
});
