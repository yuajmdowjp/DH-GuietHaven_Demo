import React, { useEffect, useRef } from 'react';
import { Animated, Easing, StyleSheet, View } from 'react-native';
import Svg, {
  Circle,
  Defs,
  Ellipse,
  LinearGradient,
  Path,
  RadialGradient,
  Stop,
} from 'react-native-svg';
import { GazeState } from '../engine/gazeEngine';

export type MascotMood = 'IDLE' | 'JOYFUL' | 'CURIOUS' | 'ANGRY';

interface AbyssEyeProps {
  gazeState: GazeState;
  yawDeg: number;
  pitchDeg: number;
  size?: number;
  moodOverride?: MascotMood;
  paused?: boolean;
  angerLevel?: number;
  isPetting?: boolean;
  trembleIntensity?: number;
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
  paused = false,
  angerLevel = 1,
  isPetting = false,
  trembleIntensity = 0,
}) => {
  const mood = moodOverride ?? moodFromGazeState(gazeState);
  const clampedAnger = clamp(angerLevel, 1, 4);
  const floatAnim = useRef(new Animated.Value(0)).current;
  const shakeAnim = useRef(new Animated.Value(0)).current;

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

  const clampedYaw = clamp(yawDeg, -45, 45);
  const clampedPitch = clamp(pitchDeg, -45, 45);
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

  const squashTransform =
    mood === 'JOYFUL'
      ? [{ scaleX: 1.16 }, { scaleY: 0.82 }]
      : mood === 'ANGRY'
      ? [{ scaleX: 1.04 }, { scaleY: 0.96 }]
      : mood === 'CURIOUS'
      ? [{ rotate: '-5deg' }]
      : [];

  const angrySclera = [
    ['#FFF5F5', '#FEE2E2', '#FECACA', '#FCA5A5', '#EF4444'],
    ['#FFE8E8', '#FECACA', '#FCA5A5', '#F87171', '#DC2626'],
    ['#FFD6D6', '#FCA5A5', '#F87171', '#EF4444', '#B91C1C'],
    ['#FFC2C2', '#F87171', '#EF4444', '#DC2626', '#991B1B'],
  ][clampedAnger - 1];

  return (
    <View style={[styles.container, { width: size * 1.28, height: size * 1.32 }]}>
      <Animated.View
        style={[
          styles.orbWrapper,
          {
            transform: [
              { perspective: 540 },
              { translateX: trembleX },
              { translateY },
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

          {mood === 'CURIOUS' && (
            <Path
              d="M34 28 L38 38 L48 40 L40 46 L42 56 L34 50 L26 56 L28 46 L20 40 L30 38 Z"
              fill="#FDE047"
            />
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
                fill={mood === 'ANGRY' ? 'url(#angryIris)' : 'url(#amberIris)'}
              />
              <Ellipse
                cx={110 + sphereShiftX}
                cy={98 + sphereShiftY}
                rx={28 * foreshortenX}
                ry={28 * foreshortenY}
                fill="none"
                stroke={mood === 'ANGRY' ? '#FCA5A5' : '#FDE68A'}
                strokeOpacity={0.32}
                strokeWidth="1.5"
              />
              <Ellipse
                cx={110 + sphereShiftX}
                cy={98 + sphereShiftY}
                rx={(mood === 'ANGRY' ? 14 : 18.5) * foreshortenX}
                ry={(mood === 'ANGRY' ? 16 : 18.5) * foreshortenY}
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

              {/* Mouth Expressions */}
              {mood === 'IDLE' && (
                <Path
                  d={`M${101 + sphereShiftX * 0.72} ${150 + sphereShiftY * 0.65} Q${110 + sphereShiftX * 0.72} ${156 + sphereShiftY * 0.65} ${119 + sphereShiftX * 0.72} ${150 + sphereShiftY * 0.65}`}
                  fill="none"
                  stroke="#57483F"
                  strokeWidth="3.2"
                  strokeLinecap="round"
                />
              )}
              {mood === 'CURIOUS' && (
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
