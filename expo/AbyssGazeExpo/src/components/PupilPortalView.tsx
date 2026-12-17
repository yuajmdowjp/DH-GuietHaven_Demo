import { CameraView, useCameraPermissions } from 'expo-camera';
import * as Haptics from 'expo-haptics';
import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Animated, Image, StyleSheet, TouchableWithoutFeedback, View } from 'react-native';
import Svg, {
  Circle,
  Defs,
  Ellipse,
  LinearGradient,
  Path,
  RadialGradient,
  Rect,
  Stop,
} from 'react-native-svg';
import { FocusMode, IrisSkinId, sanitizeCoFocusJpegBase64 } from '../engine/gazeEngine';
import { AbyssEye, MascotMood } from './AbyssEye';

interface PupilPortalViewProps {
  size: number;
  cameraEnabled: boolean;
  useLocalCamera?: boolean;
  remoteFrameBase64?: string | null;
  irisStyleId?: IrisSkinId;
  isDistracted?: boolean;
  angerLevel?: number;
  focusMode?: FocusMode;
  phaseOffset?: number;
  cadence?: number;
  onCaptureFrame?: (base64: string) => void;
}

export const PupilPortalView: React.FC<PupilPortalViewProps> = ({
  size,
  cameraEnabled,
  useLocalCamera = false,
  remoteFrameBase64 = null,
  irisStyleId = 'classic_amber',
  isDistracted = false,
  angerLevel = 1,
  focusMode = 'DESK_LOCK',
  phaseOffset = 0,
  cadence = 1,
  onCaptureFrame,
}) => {
  const [permission, requestPermission] = useCameraPermissions();
  const [cameraReady, setCameraReady] = useState(false);
  const [tSec, setTSec] = useState(() => Date.now() / 1000);
  const [portalTapSquished, setPortalTapSquished] = useState(false);
  const portalSquishTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const cameraRef = useRef<CameraView | null>(null);
  const busyRef = useRef(false);
  const onCaptureRef = useRef(onCaptureFrame);
  onCaptureRef.current = onCaptureFrame;

  // 0 = corner sentry monitor mode (camera ON), 1 = jumped down center reading book (camera OFF)
  const hopAnim = useRef(new Animated.Value(cameraEnabled ? 0 : 1)).current;

  useEffect(() => {
    Animated.spring(hopAnim, {
      toValue: cameraEnabled ? 0 : 1,
      friction: 6,
      tension: 66,
      useNativeDriver: true,
    }).start();
  }, [cameraEnabled, hopAnim]);

  useEffect(() => {
    const ticker = setInterval(() => {
      setTSec(Date.now() / 1000);
    }, 90);
    return () => {
      clearInterval(ticker);
      if (portalSquishTimerRef.current) clearTimeout(portalSquishTimerRef.current);
    };
  }, []);

  const handlePortalTapSquish = () => {
    if (isDistracted) return;
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => { });
    setPortalTapSquished(true);
    if (portalSquishTimerRef.current) clearTimeout(portalSquishTimerRef.current);
    portalSquishTimerRef.current = setTimeout(() => {
      setPortalTapSquished(false);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => { });
    }, 600);
  };

  useEffect(() => {
    if (cameraEnabled && useLocalCamera && permission && !permission.granted && permission.canAskAgain) {
      requestPermission().catch(() => { });
    }
  }, [cameraEnabled, permission, requestPermission, useLocalCamera]);

  useEffect(() => {
    if (!cameraEnabled || !useLocalCamera || !cameraReady || !permission?.granted || !onCaptureRef.current) {
      return;
    }
    const timer = setInterval(async () => {
      if (busyRef.current || !cameraRef.current) return;
      busyRef.current = true;
      try {
        const pic = await cameraRef.current.takePictureAsync({
          quality: 0.2,
          base64: true,
          shutterSound: false,
        });
        if (pic?.base64 && pic.base64.length <= 200_000) {
          onCaptureRef.current?.(pic.base64);
        }
      } catch {
        // Ignore transient camera frame failures
      } finally {
        busyRef.current = false;
      }
    }, 1500);
    return () => clearInterval(timer);
  }, [cameraEnabled, cameraReady, permission?.granted, useLocalCamera]);

  const irisColor = isDistracted
    ? '#DC2626'
    : irisStyleId === 'cosmic_nebula'
      ? '#4F46E5'
      : irisStyleId === 'mecha_gold'
        ? '#EAB308'
        : '#D97706';

  const outerRimColor = isDistracted
    ? '#7F1D1D'
    : irisStyleId === 'cosmic_nebula'
      ? '#1E1B4B'
      : irisStyleId === 'mecha_gold'
        ? '#854D0E'
        : '#7C2D12';

  const sanitizedRemoteUri = useMemo(() => {
    const cleanB64 = sanitizeCoFocusJpegBase64(remoteFrameBase64);
    return cleanB64 ? `data:image/jpeg;base64,${cleanB64}` : null;
  }, [remoteFrameBase64]);

  const portalWidth = size;
  const portalHeight = Math.round(size * 0.88);
  const cornerRadius = Math.max(10, Math.min(20, Math.round(size * 0.12)));
  const sentinelEyeSize = Math.max(16, Math.min(40, Math.round(size * 0.26)));
  const readingEyeSize = Math.max(34, Math.min(110, Math.round(portalHeight * 0.66)));

  const safeCadence = Math.max(0.75, cadence);
  const lt = (tSec + phaseOffset) * safeCadence;
  const blinkInterval = 6.2 + (Math.abs(phaseOffset) % 1.7);
  const blinkWindow = (tSec + phaseOffset * 1.9) % blinkInterval;
  const eyeBlinking = !isDistracted && blinkWindow < 0.09;

  const bookCycle = 3.0 / safeCadence;
  const bookNorm = ((tSec + phaseOffset) % bookCycle) / bookCycle;
  const bookFlipProgress = bookNorm > 0.45 ? Math.min(1, (bookNorm - 0.45) / 0.55) : 0;

  let eyeYaw = 0;
  let eyePitch = -10;
  let eyeMood: MascotMood = 'IDLE';
  let eyeTremble = 0;

  if (isDistracted) {
    eyeMood = 'ANGRY';
    eyeTremble = 0.72;
    eyeYaw = 8 + Math.sin(tSec * 5.0) * 16;
    eyePitch = -3 + Math.cos(tSec * 3.8) * 6;
  } else if (portalTapSquished) {
    eyeMood = 'JOYFUL';
    eyeYaw = 0;
    eyePitch = cameraEnabled ? -8 : -20;
  } else if (cameraEnabled) {
    const peekCycle = lt % 6.8;
    if (peekCycle < 1.35) {
      // Deliberate down-right glance checking whether user is focused in the monitor box
      eyeYaw = 29;
      eyePitch = -25;
      eyeMood = 'CURIOUS';
    } else if (peekCycle >= 3.7 && peekCycle < 4.75) {
      eyeYaw = 24;
      eyePitch = -21;
      eyeMood = 'IDLE';
    } else {
      eyeYaw = 2 + Math.sin(lt * 1.5) * 19;
      eyePitch = -9.5 + Math.cos(lt * 2.1) * 4.5;
      eyeMood = 'IDLE';
    }
  } else {
    const phase = (lt * 0.58) % 1;
    eyeYaw =
      phase < 0.8
        ? -19 + (phase / 0.8) * 38
        : 19 - ((phase - 0.8) / 0.2) * 38;
    eyePitch = -34 + Math.sin(lt * 2.2) * 2.5;
    eyeMood = 'IDLE';
  }

  const cornerOffsetX = sentinelEyeSize * 0.5 - 4 - portalWidth / 2;
  const cornerOffsetY = sentinelEyeSize * 0.5 - 4 - portalHeight / 2;
  const centerRestY = -portalHeight * 0.14;
  const arcPeakY = Math.min(cornerOffsetY, centerRestY) - 24;

  const translateX = hopAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [cornerOffsetX, 0],
  });
  const translateY = hopAnim.interpolate({
    inputRange: [0, 0.5, 1],
    outputRange: [cornerOffsetY, arcPeakY, centerRestY],
  });
  const eyeScale = hopAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [sentinelEyeSize / readingEyeSize, 1],
  });
  const boxOpacity = hopAnim.interpolate({
    inputRange: [0, 0.55, 1],
    outputRange: [1, 0, 0],
  });
  const boxScale = hopAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [1, 0.84],
  });
  const bookOpacity = hopAnim.interpolate({
    inputRange: [0.35, 1],
    outputRange: [0, 1],
  });
  const collarOpacity = hopAnim.interpolate({
    inputRange: [0, 0.45],
    outputRange: [0.68, 0],
  });

  const propWidth = Math.round(readingEyeSize * 1.02);
  const bookHeight = Math.round(propWidth * 0.44);
  const tabletHeight = Math.round(propWidth * 0.50);
  const tabletGlowOpacity = Number((0.24 + 0.14 * Math.abs(Math.sin((tSec + phaseOffset) * 0.55))).toFixed(2));
  const flipTipX = 92 - bookFlipProgress * 84;
  const flipLiftY = 10 - Math.sin(bookFlipProgress * Math.PI) * 14;
  const isTabletMode = focusMode === 'HANDHELD';

  return (
    <TouchableWithoutFeedback onPress={handlePortalTapSquish}>
      <View style={[styles.wrap, { width: portalWidth, height: portalHeight }]}>
        {/* Rectangular camera viewport (disappears completely when cameraEnabled is false) */}
        <Animated.View
          pointerEvents={cameraEnabled ? 'auto' : 'none'}
          style={[
            styles.portalClip,
            {
              width: portalWidth,
              height: portalHeight,
              borderRadius: cornerRadius,
              borderWidth: 1.5,
              borderColor: isDistracted ? 'rgba(220,38,38,0.75)' : `${irisColor}6B`,
              opacity: boxOpacity,
              transform: [{ scale: boxScale }],
            },
          ]}
        >
          {cameraEnabled && (
            <>
              {sanitizedRemoteUri ? (
                <>
                  <Image
                    source={{ uri: sanitizedRemoteUri }}
                    style={StyleSheet.absoluteFill}
                    resizeMode="cover"
                  />
                  <Image
                    source={{ uri: sanitizedRemoteUri }}
                    blurRadius={4}
                    style={[StyleSheet.absoluteFill, { opacity: 0.14 }]}
                    resizeMode="cover"
                  />
                </>
              ) : useLocalCamera && permission?.granted ? (
                <CameraView
                  ref={cameraRef}
                  style={StyleSheet.absoluteFill}
                  facing="front"
                  onCameraReady={() => setCameraReady(true)}
                />
              ) : (
                <Svg
                  width={portalWidth}
                  height={portalHeight}
                  viewBox="0 0 160 140"
                  style={StyleSheet.absoluteFill}
                >
                  <Defs>
                    <LinearGradient id="roomBg" x1="0%" y1="0%" x2="0%" y2="100%">
                      <Stop offset="0%" stopColor={isDistracted ? '#2D1215' : '#3E3228'} />
                      <Stop offset="60%" stopColor={isDistracted ? '#451A22' : '#5A4738'} />
                      <Stop offset="100%" stopColor={isDistracted ? '#180A0D' : '#1E1916'} />
                    </LinearGradient>
                    <RadialGradient id="lampGlow" cx="35%" cy="32%" r="45%">
                      <Stop offset="0%" stopColor="#FDE68A" stopOpacity={isDistracted ? '0.40' : '0.80'} />
                      <Stop offset="100%" stopColor="#FDE68A" stopOpacity="0" />
                    </RadialGradient>
                  </Defs>
                  <Rect x="0" y="0" width="160" height="140" fill="url(#roomBg)" />
                  <Circle cx="52" cy="46" r="42" fill="url(#lampGlow)" />
                  <Ellipse cx="80" cy="114" rx="44" ry="13" fill={isDistracted ? '#EF4444' : '#FEF3C7'} fillOpacity="0.62" />
                  <Circle cx={isDistracted ? '86' : '80'} cy={isDistracted ? '70' : '64'} r="16" fill="#231B16" />
                  <Ellipse cx="80" cy="96" rx="34" ry="17" fill="#231B16" />
                  {isDistracted && (
                    <Rect x="94" y="76" width="14" height="21" rx="4" fill="#60A5FA" fillOpacity="0.88" />
                  )}
                </Svg>
              )}

              {/* Shallow subtle peripheral edge soft-vignette (center stays crisp) */}
              <Svg
                width={portalWidth}
                height={portalHeight}
                viewBox="0 0 160 140"
                style={StyleSheet.absoluteFill}
                pointerEvents="none"
              >
                <Defs>
                  <RadialGradient id="edgeSoftRim" cx="50%" cy="50%" r="64%">
                    <Stop offset="0%" stopColor={irisColor} stopOpacity="0" />
                    <Stop offset="65%" stopColor={irisColor} stopOpacity="0" />
                    <Stop offset="85%" stopColor={irisColor} stopOpacity={isDistracted ? '0.22' : '0.11'} />
                    <Stop offset="100%" stopColor={outerRimColor} stopOpacity={isDistracted ? '0.40' : '0.24'} />
                  </RadialGradient>
                  <LinearGradient id="cornerSheen" x1="0%" y1="0%" x2="55%" y2="55%">
                    <Stop offset="0%" stopColor="#FFFFFF" stopOpacity="0.14" />
                    <Stop offset="100%" stopColor="#FFFFFF" stopOpacity="0" />
                  </LinearGradient>
                </Defs>
                <Rect x="0" y="0" width="160" height="140" fill="url(#edgeSoftRim)" />
                <Rect x="0" y="0" width="160" height="140" fill="url(#cornerSheen)" />
              </Svg>
            </>
          )}
        </Animated.View>

        {/* Single animated living AbyssGaze eyeball hopping smoothly between corner and reading prop */}
        <Animated.View
          pointerEvents="none"
          style={[
            styles.eyeHost,
            {
              width: readingEyeSize,
              height: readingEyeSize,
              transform: [
                { translateX },
                { translateY },
                { scale: eyeScale },
              ],
            },
          ]}
        >
          <Animated.View
            style={[
              styles.cornerCollar,
              {
                width: readingEyeSize + 10,
                height: readingEyeSize + 10,
                borderRadius: (readingEyeSize + 10) / 2,
                opacity: collarOpacity,
              },
            ]}
          />
          <AbyssEye
            gazeState={eyeMood === 'ANGRY' ? 'DISTRACTED' : eyeMood === 'CURIOUS' ? 'DRIFTING' : 'FOCUSED'}
            moodOverride={eyeMood}
            yawDeg={eyeYaw}
            pitchDeg={eyePitch}
            size={readingEyeSize}
            irisStyleId={irisStyleId}
            angerLevel={isDistracted ? Math.max(2, angerLevel) : Math.max(1, angerLevel)}
            trembleIntensity={eyeTremble}
            isBlinking={eyeBlinking}
          />
        </Animated.View>

        {/* Raised Book (with turning page) or Tablet IN FRONT of lower eyeball when camera is OFF */}
        <Animated.View
          pointerEvents="none"
          style={[
            styles.bookContainer,
            {
              top: Math.round(portalHeight * 0.51),
              opacity: bookOpacity,
            },
          ]}
        >
          {isTabletMode ? (
            <Svg width={propWidth} height={tabletHeight} viewBox="0 0 100 52">
              <Ellipse cx="50" cy="46" rx="44" ry="4.5" fill="#786C5C" fillOpacity="0.22" />
              {/* Upward screen backlight glow illuminating reading eyeball */}
              <Ellipse cx="50" cy="9" rx="38" ry="8" fill={irisColor} fillOpacity={String(tabletGlowOpacity)} />
              {/* Brushed metallic silver-slate tablet back shell facing viewer, tilted toward eyeball */}
              <Rect x="7" y="9" width="86" height="36" rx="7" fill="#CBD5E1" stroke="#64748B" strokeWidth="1.6" />
              <Rect x="10" y="7" width="80" height="3.2" rx="1.6" fill="#FFFFFF" fillOpacity="0.92" />
              {/* Rear camera bump + center subtle logo */}
              <Rect x="13" y="13" width="11" height="11" rx="3" fill="#334155" />
              <Circle cx="18.5" cy="18.5" r="2.6" fill="#0F172A" />
              <Circle cx="50" cy="27" r="5" fill="#64748B" fillOpacity="0.45" />
            </Svg>
          ) : (
            <Svg width={propWidth} height={bookHeight} viewBox="0 0 100 48">
              <Ellipse cx="50" cy="43" rx="46" ry="4.5" fill="#786C5C" fillOpacity="0.22" />
              {/* Open cream paper fans visible along the top opening facing the eyeball */}
              <Path
                d="M9 11 Q28 4 49 12 L49 34 Q28 28 9 33 Z"
                fill="#FFFDF7"
                stroke="#D6CEC0"
                strokeWidth="1.6"
              />
              <Path
                d="M91 11 Q72 4 51 12 L51 34 Q72 28 91 33 Z"
                fill="#EFE8DA"
                stroke="#D6CEC0"
                strokeWidth="1.6"
              />
              <Rect x="16" y="11" width="24" height="1.5" rx="0.75" fill="#CFC6B6" />
              <Rect x="60" y="11" width="24" height="1.5" rx="0.75" fill="#CFC6B6" />
              {/* Page flips arcing inward on the eyeball side above top V fan */}
              {bookFlipProgress > 0.01 && bookFlipProgress < 0.99 && (
                <Path
                  d={`M 50 12 Q ${(50 + flipTipX) / 2} ${Math.max(1, flipLiftY - 5)} ${flipTipX} ${8 - Math.sin(bookFlipProgress * Math.PI) * 7
                    } L ${flipTipX} ${28 - Math.sin(bookFlipProgress * Math.PI) * 5} Q ${(50 + flipTipX) / 2} ${flipLiftY + 13
                    } 50 32 Z`}
                  fill={bookFlipProgress > 0.5 ? '#EFE7D6' : '#FFFFFF'}
                  stroke="#A89E8B"
                  strokeWidth="1.5"
                />
              )}
              {/* Outer kraft-leather covers facing viewer & opening away in V toward eyeball */}
              <Path
                d="M7 16 L48.5 21 L48.5 41 L7 36 Z"
                fill="#7C5A43"
                stroke="#442B1D"
                strokeWidth="1.6"
              />
              <Path
                d="M93 16 L51.5 21 L51.5 41 L93 36 Z"
                fill="#654632"
                stroke="#442B1D"
                strokeWidth="1.6"
              />
              <Circle cx="73" cy="29" r="4.5" fill="none" stroke="#D6B08C" strokeOpacity="0.6" strokeWidth="1.2" />
              {/* Spine crease + dangling bookmark ribbon */}
              <Rect x="48" y="19" width="4" height="23" rx="1.6" fill="#3E2B1E" />
              <Rect x="48.8" y="34" width="2.4" height="11" rx="1.2" fill={irisColor} />
            </Svg>
          )}
        </Animated.View>
      </View>
    </TouchableWithoutFeedback>
  );
};

const styles = StyleSheet.create({
  wrap: {
    position: 'relative',
    alignItems: 'center',
    justifyContent: 'center',
  },
  portalClip: {
    position: 'absolute',
    overflow: 'hidden',
    backgroundColor: '#231B16',
    alignItems: 'center',
    justifyContent: 'center',
  },
  bookContainer: {
    position: 'absolute',
    alignItems: 'center',
    justifyContent: 'center',
  },
  eyeHost: {
    position: 'absolute',
    alignItems: 'center',
    justifyContent: 'center',
  },
  cornerCollar: {
    position: 'absolute',
    backgroundColor: '#181512',
  },
});
