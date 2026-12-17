import * as Haptics from 'expo-haptics';
import React, { useEffect, useRef, useState } from 'react';
import { Animated, Easing, StyleSheet, TouchableWithoutFeedback, View } from 'react-native';
import Svg, {
  Circle,
  Defs,
  Ellipse,
  LinearGradient,
  Path,
  RadialGradient,
  Stop,
} from 'react-native-svg';
import { GazeState, IrisSkinId } from '../engine/gazeEngine';

export type MascotMood = 'IDLE' | 'JOYFUL' | 'RESTING' | 'DROWSY' | 'CURIOUS' | 'ANGRY';

interface AbyssEyeProps {
  gazeState: GazeState;
  yawDeg: number;
  pitchDeg: number;
  size?: number;
  moodOverride?: MascotMood;
  irisStyleId?: IrisSkinId;
  paused?: boolean;
  angerLevel?: number;
  isPetting?: boolean;
  isPoked?: boolean;
  pokeDirection?: number;
  headResonanceTiltDeg?: number;
  trembleIntensity?: number;
  isBlinking?: boolean;
  interactiveSquish?: boolean;
}

const clamp = (v: number, min: number, max: number) => Math.min(Math.max(v, min), max);

export function moodFromGazeState(gazeState: GazeState): MascotMood {
  switch (gazeState) {
    case 'FOCUSED':
      return 'IDLE';
    case 'DRIFTING':
      return 'CURIOUS';
    case 'DISTRACTED':
      return 'ANGRY';
  }
}

export const AbyssEye: React.FC<AbyssEyeProps> = ({
  gazeState,
  yawDeg,
  pitchDeg,
  size = 180,
  moodOverride,
  irisStyleId = 'classic_amber',
  paused = false,
  angerLevel = 1,
  isPetting = false,
  isPoked = false,
  pokeDirection = 0,
  headResonanceTiltDeg = 0,
  trembleIntensity = 0,
  isBlinking = false,
  interactiveSquish = false,
}) => {
  const [isUserSquished, setIsUserSquished] = useState(false);
  const squishTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const rawMood = moodOverride ?? moodFromGazeState(gazeState);
  const isCalmPetting = isPetting && rawMood !== 'ANGRY' && rawMood !== 'RESTING';
  const mood: MascotMood =
    (isUserSquished || isCalmPetting) && rawMood !== 'ANGRY' && rawMood !== 'RESTING'
      ? 'JOYFUL'
      : rawMood;
  const effectivePoked =
    Boolean(isPoked) && mood !== 'JOYFUL' && mood !== 'ANGRY' && mood !== 'RESTING';
  const clampedAnger = clamp(angerLevel, 1, 4);
  const floatAnim = useRef(new Animated.Value(0)).current;
  const shakeAnim = useRef(new Animated.Value(0)).current;
  const squishAnim = useRef(new Animated.Value(0)).current;
  const pokeAnim = useRef(new Animated.Value(0)).current;

  useEffect(() => {
    Animated.spring(squishAnim, {
      toValue: mood === 'JOYFUL' ? 1 : 0,
      friction: 5,
      tension: 120,
      useNativeDriver: true,
    }).start();
  }, [mood, squishAnim]);

  useEffect(() => {
    Animated.spring(pokeAnim, {
      toValue: effectivePoked ? 1 : 0,
      friction: 4,
      tension: 180,
      useNativeDriver: true,
    }).start();
  }, [effectivePoked, pokeAnim]);

  useEffect(() => {
    return () => {
      if (squishTimerRef.current) clearTimeout(squishTimerRef.current);
    };
  }, []);

  const handleTapSquish = () => {
    if (!interactiveSquish || rawMood === 'ANGRY' || rawMood === 'RESTING') return;
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => {});
    setIsUserSquished(true);
    if (squishTimerRef.current) clearTimeout(squishTimerRef.current);
    squishTimerRef.current = setTimeout(() => {
      setIsUserSquished(false);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => {});
    }, 600);
  };

  useEffect(() => {
    if (paused) {
      floatAnim.stopAnimation();
      return;
    }
    const angryMs = [320, 235, 175, 130][clampedAnger - 1];
    const loop = Animated.loop(
      Animated.sequence([
        Animated.timing(floatAnim, {
          toValue: 1,
          duration: mood === 'ANGRY' ? angryMs : 1600,
          easing: Easing.inOut(Easing.sin),
          useNativeDriver: true,
        }),
        Animated.timing(floatAnim, {
          toValue: 0,
          duration: mood === 'ANGRY' ? angryMs : 1600,
          easing: Easing.inOut(Easing.sin),
          useNativeDriver: true,
        }),
      ])
    );
    loop.start();
    return () => loop.stop();
  }, [clampedAnger, floatAnim, mood, paused]);

  useEffect(() => {
    if (paused || mood !== 'ANGRY' || trembleIntensity <= 0.01) {
      shakeAnim.setValue(0);
      return;
    }
    const loop = Animated.loop(
      Animated.sequence([
        Animated.timing(shakeAnim, {
          toValue: 1,
          duration: 42,
          easing: Easing.linear,
          useNativeDriver: true,
        }),
        Animated.timing(shakeAnim, {
          toValue: -1,
          duration: 42,
          easing: Easing.linear,
          useNativeDriver: true,
        }),
        Animated.timing(shakeAnim, {
          toValue: 0.7,
          duration: 36,
          easing: Easing.linear,
          useNativeDriver: true,
        }),
        Animated.timing(shakeAnim, {
          toValue: -0.7,
          duration: 36,
          easing: Easing.linear,
          useNativeDriver: true,
        }),
      ])
    );
    loop.start();
    return () => loop.stop();
  }, [mood, paused, shakeAnim, trembleIntensity]);

  const translateY = floatAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [0, mood === 'ANGRY' ? -(4 + clampedAnger * 2) : -10],
  });

  const shakeAmp =
    mood === 'ANGRY' && trembleIntensity > 0.01
      ? (1.5 + trembleIntensity * 6.5) * (isPetting ? 0.55 : 1)
      : 0;
  const trembleX = shakeAnim.interpolate({
    inputRange: [-1, 1],
    outputRange: [-shakeAmp, shakeAmp],
  });
  const trembleRotate = shakeAnim.interpolate({
    inputRange: [-1, 1],
    outputRange: [`${-shakeAmp * 0.6}deg`, `${shakeAmp * 0.6}deg`],
  });

  const shadowScale = floatAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [1, 0.86],
  });

  const clampedYaw = clamp(effectivePoked ? yawDeg + pokeDirection * 14 : yawDeg, -45, 45);
  const clampedPitch = clamp(effectivePoked ? pitchDeg + 8 : pitchDeg, -45, 45);
  const yawNorm = clampedYaw / 45;
  const pitchNorm = clampedPitch / 45;

  const sphereShiftX = yawNorm * (size * 0.16);
  const sphereShiftY = -pitchNorm * (size * 0.15);

  const foreshortenX = Math.max(0.76, Math.cos((clampedYaw * Math.PI) / 180));
  const foreshortenY = Math.max(0.78, Math.cos((clampedPitch * Math.PI) / 180));

  const lightCx = `${35 - yawNorm * 12}%`;
  const lightCy = `${26 + pitchNorm * 10}%`;
  const sheenX = 84 - yawNorm * 16;
  const sheenY = 56 + pitchNorm * 12;

  const squashX = squishAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [
      effectivePoked ? 0.89 : mood === 'ANGRY' ? 1.04 : mood === 'RESTING' ? 1.03 : 1,
      isUserSquished ? 1.2 : 1.15,
    ],
  });
  const squashY = squishAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [
      effectivePoked ? 1.11 : mood === 'ANGRY' || mood === 'RESTING' ? 0.96 : 1,
      isUserSquished ? 0.76 : 0.84,
    ],
  });
  const squishDropY = squishAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [0, isUserSquished ? size * 0.045 : 0],
  });
  const pokeJumpY = pokeAnim.interpolate({
    inputRange: [0, 1],
    outputRange: [0, -size * 0.04],
  });

  const pokeTiltDeg = pokeDirection >= 0 ? '-9deg' : '9deg';
  const squashTransform = [
    { scaleX: squashX },
    { scaleY: squashY },
    ...(effectivePoked
      ? [{ rotate: pokeTiltDeg }]
      : mood === 'CURIOUS'
      ? [{ rotate: '-5deg' }]
      : Math.abs(headResonanceTiltDeg) > 0.1
      ? [{ rotate: `${headResonanceTiltDeg.toFixed(1)}deg` }]
      : []),
  ];

  const angrySclera = [
    ['#FFF5F5', '#FEE2E2', '#FECACA', '#FCA5A5', '#EF4444'],
    ['#FFE8E8', '#FECACA', '#FCA5A5', '#F87171', '#DC2626'],
    ['#FFD6D6', '#FCA5A5', '#F87171', '#EF4444', '#B91C1C'],
    ['#FFC2C2', '#F87171', '#EF4444', '#DC2626', '#991B1B'],
  ][clampedAnger - 1];

  const content = (
    <View style={[styles.container, { width: size * 1.28, height: size * 1.32 }]}>
      <Animated.View
        style={[
          styles.orbWrapper,
          {
            transform: [
              { perspective: 540 },
              { translateX: trembleX },
              { translateY: Animated.add(Animated.add(translateY, squishDropY), pokeJumpY) },
              { rotate: trembleRotate },
              { rotateY: `${clampedYaw * 0.58}deg` },
              { rotateX: `${-clampedPitch * 0.58}deg` },
              ...squashTransform,
            ],
          },
        ]}
      >
        <Svg width={size * 1.2} height={size * 1.15} viewBox="0 0 220 210">
          <Defs>
            {/* 3D Porcelain Ceramic Sclera */}
            <RadialGradient id="clayBody" cx={lightCx} cy={lightCy} r="72%">
              <Stop offset="0%" stopColor={mood === 'ANGRY' ? angrySclera[0] : '#FFFFFF'} />
              <Stop offset="34%" stopColor={mood === 'ANGRY' ? angrySclera[1] : '#FCF9F2'} />
              <Stop offset="68%" stopColor={mood === 'ANGRY' ? angrySclera[2] : '#EFE7D8'} />
              <Stop offset="90%" stopColor={mood === 'ANGRY' ? angrySclera[3] : '#DDD0BC'} />
              <Stop offset="100%" stopColor={mood === 'ANGRY' ? angrySclera[4] : '#CBBBA3'} />
            </RadialGradient>

            <LinearGradient id="rimBounce" x1="0%" y1="0%" x2="0%" y2="100%">
              <Stop offset="65%" stopColor="#FFFDF8" stopOpacity="0" />
              <Stop offset="100%" stopColor="#FFFDF8" stopOpacity="0.45" />
            </LinearGradient>

            <RadialGradient id="domeSheen" cx="50%" cy="50%" r="50%">
              <Stop offset="0%" stopColor="#FFFFFF" stopOpacity="0.72" />
              <Stop offset="100%" stopColor="#FFFFFF" stopOpacity="0" />
            </RadialGradient>

            <RadialGradient id="socketAO" cx="50%" cy="46%" r="54%">
              <Stop offset="68%" stopColor="#9C8B75" stopOpacity="0" />
              <Stop offset="90%" stopColor="#8A7963" stopOpacity="0.38" />
              <Stop offset="100%" stopColor="#6E5E4B" stopOpacity="0.55" />
            </RadialGradient>

            <RadialGradient id="amberIris" cx="48%" cy="52%" r="52%">
              <Stop offset="0%" stopColor="#3B1A08" />
              <Stop offset="36%" stopColor="#92400E" />
              <Stop offset="64%" stopColor="#D97706" />
              <Stop offset="84%" stopColor="#FBBF24" />
              <Stop offset="94%" stopColor="#9A3412" />
              <Stop offset="100%" stopColor="#431407" />
            </RadialGradient>

            <RadialGradient id="cosmicNebulaIris" cx="48%" cy="52%" r="52%">
              <Stop offset="0%" stopColor="#0F172A" />
              <Stop offset="36%" stopColor="#312E81" />
              <Stop offset="64%" stopColor="#4F46E5" />
              <Stop offset="84%" stopColor="#38BDF8" />
              <Stop offset="95%" stopColor="#1E1B4B" />
              <Stop offset="100%" stopColor="#020617" />
            </RadialGradient>

            <RadialGradient id="mechaGoldIris" cx="48%" cy="52%" r="52%">
              <Stop offset="0%" stopColor="#1C1917" />
              <Stop offset="36%" stopColor="#78350F" />
              <Stop offset="64%" stopColor="#EAB308" />
              <Stop offset="84%" stopColor="#FEF08A" />
              <Stop offset="95%" stopColor="#854D0E" />
              <Stop offset="100%" stopColor="#292524" />
            </RadialGradient>

            <RadialGradient id="angryIris" cx="50%" cy="50%" r="52%">
              <Stop offset="0%" stopColor="#1F0404" />
              <Stop offset="32%" stopColor="#7F1D1D" />
              <Stop offset="62%" stopColor="#DC2626" />
              <Stop offset="85%" stopColor="#F97316" />
              <Stop offset="100%" stopColor="#450A0A" />
            </RadialGradient>

            <LinearGradient id="corneaGloss" x1="20%" y1="0%" x2="80%" y2="100%">
              <Stop offset="0%" stopColor="#FFFFFF" stopOpacity="0.58" />
              <Stop offset="45%" stopColor="#FFFFFF" stopOpacity="0.06" />
              <Stop offset="100%" stopColor="#FDE68A" stopOpacity="0.20" />
            </LinearGradient>

            <RadialGradient id="blush" cx="50%" cy="50%" r="50%">
              <Stop offset="0%" stopColor="#FCA5A5" stopOpacity="0.72" />
              <Stop offset="100%" stopColor="#FCA5A5" stopOpacity="0" />
            </RadialGradient>
          </Defs>

          {isPetting && (
            <Circle cx="110" cy="105" r="89" fill="#FCD34D" fillOpacity={0.3} />
          )}
          {effectivePoked && (
            <Circle cx="110" cy="105" r="87" fill="#FB923C" fillOpacity={0.22} />
          )}

          {mood === 'CURIOUS' && !effectivePoked && (
            <Path
              d="M34 28 L38 38 L48 40 L40 46 L42 56 L34 50 L26 56 L28 46 L20 40 L30 38 Z"
              fill="#FDE047"
            />
          )}

          {effectivePoked && (
            <>
              <Path
                d="M178 20 L174 42"
                fill="none"
                stroke="#EA580C"
                strokeWidth="5.5"
                strokeLinecap="round"
              />
              <Circle cx="173" cy="52" r="3.4" fill="#EA580C" />
            </>
          )}

          {/* Comic Anger Vein Mark(s) */}
          {mood === 'ANGRY' && (
            <>
              <Path
                d="M174 30 Q180 38 172 44 M188 30 Q182 38 190 44 M172 24 Q180 32 188 24 M172 50 Q180 42 188 50"
                fill="none"
                stroke="#DC2626"
                strokeWidth={3.5 + clampedAnger * 0.6}
                strokeLinecap="round"
              />
              {clampedAnger >= 3 && (
                <Path
                  d="M34 32 Q40 40 32 46 M48 32 Q42 40 50 46 M32 26 Q40 34 48 26 M32 52 Q40 44 48 52"
                  fill="none"
                  stroke="#B91C1C"
                  strokeWidth={3.5 + clampedAnger * 0.5}
                  strokeLinecap="round"
                />
              )}
            </>
          )}

          {/* White / Angry-Flushed Sclera Orb */}
          <Circle cx="110" cy="105" r="78" fill="url(#clayBody)" />
          <Circle cx="110" cy="105" r="77" fill="url(#rimBounce)" />

          <Ellipse
            cx={sheenX}
            cy={sheenY}
            rx="34"
            ry="18"
            rotation="-22"
            origin={`${sheenX}, ${sheenY}`}
            fill="url(#domeSheen)"
          />

          {mood === 'JOYFUL' && isPetting && (
            <Path
              d="M36 44 C36 36 47 36 47 44 C47 52 36 59 36 59 C36 59 25 52 25 44 C25 36 36 36 36 44 Z"
              fill="#F59E0B"
            />
          )}

          {mood === 'JOYFUL' ? (
            <>
              <Ellipse cx={62 + sphereShiftX * 0.4} cy={126 + sphereShiftY * 0.4} rx="17" ry="10" fill="url(#blush)" />
              <Ellipse cx={158 + sphereShiftX * 0.4} cy={126 + sphereShiftY * 0.4} rx="17" ry="10" fill="url(#blush)" />

              <Path
                d="M70 98 Q110 132 150 98"
                fill="none"
                stroke="#6E3B16"
                strokeWidth="13"
                strokeLinecap="round"
              />
              <Path
                d="M72 98 Q110 130 148 98"
                fill="none"
                stroke="#F59E0B"
                strokeWidth="7"
                strokeLinecap="round"
              />
              <Path
                d="M76 97 Q110 125 144 97"
                fill="none"
                stroke="#FEF08A"
                strokeWidth="2.4"
                strokeLinecap="round"
              />

              <Path
                d="M96 134 Q110 146 124 134 Q110 156 96 134 Z"
                fill="#7F1D1D"
              />
              <Ellipse cx="110" cy="144" rx="8" ry="3.5" fill="#F87171" />
            </>
          ) : mood === 'RESTING' || (isBlinking && mood !== 'ANGRY' && !effectivePoked) ? (
            <>
              <Path
                d={isBlinking ? 'M74 104 Q110 118 146 104' : 'M74 100 Q110 124 146 100'}
                fill="none"
                stroke="#57483F"
                strokeWidth="10"
                strokeLinecap="round"
              />
              {mood === 'RESTING' ? (
                <Path
                  d="M100 148 L120 148"
                  fill="none"
                  stroke="#78716C"
                  strokeWidth="3.2"
                  strokeLinecap="round"
                />
              ) : (
                <Path
                  d="M100 145 Q110 154 120 145"
                  fill="none"
                  stroke="#57483F"
                  strokeWidth="3.6"
                  strokeLinecap="round"
                />
              )}
            </>
          ) : (
            <>
              <Ellipse
                cx={110 + sphereShiftX}
                cy={98 + sphereShiftY}
                rx={41 * foreshortenX}
                ry={41 * foreshortenY}
                fill="url(#socketAO)"
              />

              <Ellipse
                cx={110 + sphereShiftX}
                cy={98 + sphereShiftY}
                rx={36.5 * foreshortenX}
                ry={36.5 * foreshortenY}
                fill={
                  mood === 'ANGRY'
                    ? 'url(#angryIris)'
                    : irisStyleId === 'cosmic_nebula'
                    ? 'url(#cosmicNebulaIris)'
                    : irisStyleId === 'mecha_gold'
                    ? 'url(#mechaGoldIris)'
                    : 'url(#amberIris)'
                }
              />
              {irisStyleId === 'mecha_gold' && mood !== 'ANGRY' && (
                <Path
                  d={`M${78 + sphereShiftX} ${98 + sphereShiftY} H${142 + sphereShiftX} M${110 + sphereShiftX} ${66 + sphereShiftY} V${130 + sphereShiftY}`}
                  stroke="#FEF08A"
                  strokeOpacity={0.45}
                  strokeWidth="1.2"
                />
              )}
              {irisStyleId === 'cosmic_nebula' && mood !== 'ANGRY' && (
                <Circle
                  cx={96 + sphereShiftX}
                  cy={88 + sphereShiftY}
                  r="2.2"
                  fill="#BAE6FD"
                  fillOpacity={0.85}
                />
              )}
              <Ellipse
                cx={110 + sphereShiftX}
                cy={98 + sphereShiftY}
                rx={28 * foreshortenX}
                ry={28 * foreshortenY}
                fill="none"
                stroke={
                  mood === 'ANGRY'
                    ? '#FCA5A5'
                    : irisStyleId === 'cosmic_nebula'
                    ? '#7DD3FC'
                    : '#FDE68A'
                }
                strokeOpacity={0.32}
                strokeWidth="1.5"
              />
              <Ellipse
                cx={110 + sphereShiftX}
                cy={98 + sphereShiftY}
                rx={(mood === 'ANGRY' ? 14 : effectivePoked ? 10.5 : 18.5) * foreshortenX}
                ry={(mood === 'ANGRY' ? 16 : effectivePoked ? 10.5 : 18.5) * foreshortenY}
                fill="#180D06"
              />

              <Ellipse
                cx={110 + sphereShiftX}
                cy={98 + sphereShiftY}
                rx={36.5 * foreshortenX}
                ry={36.5 * foreshortenY}
                fill="url(#corneaGloss)"
              />

              <Ellipse
                cx={124 + sphereShiftX * 0.92}
                cy={83 + sphereShiftY * 0.92}
                rx={8.5 * foreshortenX}
                ry={6.5 * foreshortenY}
                rotation="-28"
                origin={`${124 + sphereShiftX * 0.92}, ${83 + sphereShiftY * 0.92}`}
                fill="#FFFFFF"
                fillOpacity={0.96}
              />
              <Circle
                cx={97 + sphereShiftX * 0.92}
                cy={113 + sphereShiftY * 0.92}
                r="3.2"
                fill="#FFFFFF"
                fillOpacity={0.78}
              />

              {/* Angry Furrowed Ceramic Brow Ridges */}
              {mood === 'ANGRY' && (
                <>
                  <Path
                    d={`M${68 + sphereShiftX * 0.8} ${66 - clampedAnger * 1.5 + sphereShiftY * 0.7} L${106 + sphereShiftX * 0.8} ${83 + clampedAnger * 1.2 + sphereShiftY * 0.7}`}
                    stroke="#7F1D1D"
                    strokeWidth={8.5 + clampedAnger * 1.2}
                    strokeLinecap="round"
                  />
                  <Path
                    d={`M${152 + sphereShiftX * 0.8} ${66 - clampedAnger * 1.5 + sphereShiftY * 0.7} L${114 + sphereShiftX * 0.8} ${83 + clampedAnger * 1.2 + sphereShiftY * 0.7}`}
                    stroke="#7F1D1D"
                    strokeWidth={8.5 + clampedAnger * 1.2}
                    strokeLinecap="round"
                  />
                </>
              )}

              {/* Drowsy Half-Closed Lid */}
              {mood === 'DROWSY' && (
                <>
                  <Path
                    d="M52 94 Q110 74 168 94 L168 58 Q110 38 52 58 Z"
                    fill="#DFD5C5"
                    fillOpacity={0.94}
                  />
                  <Path
                    d="M64 94 Q110 82 156 94"
                    fill="none"
                    stroke="#6E5E4B"
                    strokeWidth="4.5"
                    strokeLinecap="round"
                  />
                  <Path
                    d="M168 42 H180 L168 54 H181 M184 26 H194 L184 36 H195"
                    fill="none"
                    stroke="#78716C"
                    strokeWidth="2.4"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />
                </>
              )}

              {effectivePoked && (
                <>
                  <Ellipse cx={62 + sphereShiftX * 0.45} cy={128 + sphereShiftY * 0.4} rx="14" ry="8.5" fill="url(#blush)" />
                  <Ellipse cx={158 + sphereShiftX * 0.45} cy={128 + sphereShiftY * 0.4} rx="14" ry="8.5" fill="url(#blush)" />
                  <Path
                    d={`M${78 + sphereShiftX * 0.72} ${58 + sphereShiftY * 0.6} Q${110 + sphereShiftX * 0.72} ${43 + sphereShiftY * 0.6} ${142 + sphereShiftX * 0.72} ${58 + sphereShiftY * 0.6}`}
                    fill="none"
                    stroke="#78350F"
                    strokeWidth="5"
                    strokeLinecap="round"
                  />
                </>
              )}

              {/* Mouth Expressions */}
              {mood === 'DROWSY' && !effectivePoked && (
                <Ellipse
                  cx={110 + sphereShiftX * 0.6}
                  cy={152 + sphereShiftY * 0.5}
                  rx="5.5"
                  ry="4"
                  fill="#78716C"
                  fillOpacity={0.55}
                />
              )}
              {effectivePoked && (
                <Ellipse
                  cx={110 + sphereShiftX * 0.75}
                  cy={152 + sphereShiftY * 0.65}
                  rx="7.5"
                  ry="9.5"
                  fill="none"
                  stroke="#57483F"
                  strokeWidth="3.6"
                />
              )}
              {mood === 'IDLE' && !effectivePoked && (
                <Path
                  d={`M${101 + sphereShiftX * 0.72} ${150 + sphereShiftY * 0.65} Q${110 + sphereShiftX * 0.72} ${156 + sphereShiftY * 0.65} ${119 + sphereShiftX * 0.72} ${150 + sphereShiftY * 0.65}`}
                  fill="none"
                  stroke="#57483F"
                  strokeWidth="3.2"
                  strokeLinecap="round"
                />
              )}
              {mood === 'CURIOUS' && !effectivePoked && (
                <Path
                  d={`M${98 + sphereShiftX * 0.72} ${148 + sphereShiftY * 0.65} Q${104 + sphereShiftX * 0.72} ${155 + sphereShiftY * 0.65} ${110 + sphereShiftX * 0.72} ${149 + sphereShiftY * 0.65} Q${116 + sphereShiftX * 0.72} ${155 + sphereShiftY * 0.65} ${122 + sphereShiftX * 0.72} ${148 + sphereShiftY * 0.65}`}
                  fill="none"
                  stroke="#57483F"
                  strokeWidth="3.2"
                  strokeLinecap="round"
                />
              )}
              {mood === 'ANGRY' && (
                <Path
                  d={`M${94 + sphereShiftX * 0.72} ${156 + sphereShiftY * 0.65} L${103 + sphereShiftX * 0.72} ${149 + sphereShiftY * 0.65} L${110 + sphereShiftX * 0.72} ${155 + sphereShiftY * 0.65} L${117 + sphereShiftX * 0.72} ${149 + sphereShiftY * 0.65} L${126 + sphereShiftX * 0.72} ${156 + sphereShiftY * 0.65}`}
                  fill="none"
                  stroke="#7F1D1D"
                  strokeWidth="4"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
              )}
            </>
          )}
        </Svg>
      </Animated.View>

      <Animated.View
        style={[
          styles.groundShadow,
          {
            width: size * 0.65,
            transform: [{ scaleX: shadowScale }],
          },
        ]}
      />
    </View>
  );

  if (!interactiveSquish) {
    return content;
  }

  return (
    <TouchableWithoutFeedback onPress={handleTapSquish}>
      {content}
    </TouchableWithoutFeedback>
  );
};

const styles = StyleSheet.create({
  container: {
    alignItems: 'center',
    justifyContent: 'center',
  },
  orbWrapper: {
    alignItems: 'center',
    justifyContent: 'center',
  },
  groundShadow: {
    height: 14,
    borderRadius: 999,
    backgroundColor: 'rgba(120, 108, 92, 0.18)',
    marginTop: -6,
  },
});
