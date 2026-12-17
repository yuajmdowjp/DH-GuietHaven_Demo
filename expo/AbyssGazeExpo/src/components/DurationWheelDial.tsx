import * as Haptics from 'expo-haptics';
import React, { useEffect, useRef, useState } from 'react';
import { PanResponder, StyleSheet, Text, View } from 'react-native';
import Svg, {
  Circle,
  Defs,
  G,
  Line,
  LinearGradient,
  Path,
  Stop,
  Text as SvgText,
} from 'react-native-svg';
import {
  DIAL_MAX_MINUTES,
  formatDurationTitle,
  getClockwiseDialDegrees,
  getDialAngleForMinutes,
  IrisSkinId,
  snapDialMinutesForDegrees,
} from '../engine/gazeEngine';
import { AbyssEye } from './AbyssEye';

interface DurationWheelDialProps {
  minutes: number;
  onChangeMinutes: (next: number) => void;
  irisStyleId: IrisSkinId;
  isDrowsy: boolean;
  compact?: boolean;
}

const DIAL_SIZE = 236;
const CENTER = DIAL_SIZE / 2;
const RING_RADIUS = 100;
const CIRCUMFERENCE = 2 * Math.PI * RING_RADIUS;

function formatClockHHmm(date: Date): string {
  const hh = String(date.getHours()).padStart(2, '0');
  const mm = String(date.getMinutes()).padStart(2, '0');
  return `${hh}:${mm}`;
}

export const DurationWheelDial: React.FC<DurationWheelDialProps> = ({
  minutes,
  onChangeMinutes,
  irisStyleId,
  isDrowsy,
  compact = false,
}) => {
  const [now, setNow] = useState(() => new Date());
  const [isDragging, setIsDragging] = useState(false);
  const [dragEyeYaw, setDragEyeYaw] = useState(0);
  const [dragEyePitch, setDragEyePitch] = useState(0);
  const [centerSquished, setCenterSquished] = useState(false);
  const squishTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const minutesRef = useRef(minutes);
  minutesRef.current = minutes;
  const dragPrevRef = useRef<number | null>(null);
  const onChangeRef = useRef(onChangeMinutes);
  onChangeRef.current = onChangeMinutes;

  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), 30000);
    return () => {
      clearInterval(timer);
      if (squishTimerRef.current) clearTimeout(squishTimerRef.current);
    };
  }, []);

  const updateFromLocation = (x: number, y: number, isStart: boolean) => {
    const dx = x - CENTER;
    const dy = y - CENTER;
    const dist = Math.hypot(dx, dy);
    if (dist < 38) {
      if (isStart) {
        Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => {});
        setCenterSquished(true);
        if (squishTimerRef.current) clearTimeout(squishTimerRef.current);
        squishTimerRef.current = setTimeout(() => setCenterSquished(false), 680);
      }
      return;
    }
    if (dist < 26) return;

    setIsDragging(true);
    const deg = getClockwiseDialDegrees(dx, dy);
    const rad = (deg * Math.PI) / 180;
    setDragEyeYaw(Math.sin(rad) * 18);
    setDragEyePitch(-Math.cos(rad) * 14);

    const prev = dragPrevRef.current ?? minutesRef.current;
    const next = snapDialMinutesForDegrees(deg, prev, !isStart && dragPrevRef.current !== null);
    dragPrevRef.current = next;
    if (next !== minutesRef.current) {
      onChangeRef.current(next);
      Haptics.selectionAsync().catch(() => {});
    }
  };

  const panResponder = useRef(
    PanResponder.create({
      onStartShouldSetPanResponder: () => true,
      onMoveShouldSetPanResponder: () => true,
      onPanResponderGrant: (e) => {
        dragPrevRef.current = null;
        updateFromLocation(e.nativeEvent.locationX, e.nativeEvent.locationY, true);
      },
      onPanResponderMove: (e) => {
        updateFromLocation(e.nativeEvent.locationX, e.nativeEvent.locationY, false);
      },
      onPanResponderRelease: () => {
        dragPrevRef.current = null;
        setIsDragging(false);
        setDragEyeYaw(0);
        setDragEyePitch(0);
      },
      onPanResponderTerminate: () => {
        dragPrevRef.current = null;
        setIsDragging(false);
        setDragEyeYaw(0);
        setDragEyePitch(0);
      },
    })
  ).current;

  const end = new Date(now.getTime() + minutes * 60000);
  const sameDay =
    now.getFullYear() === end.getFullYear() &&
    now.getMonth() === end.getMonth() &&
    now.getDate() === end.getDate();

  const fraction = Math.min(1, Math.max(5 / DIAL_MAX_MINUTES, minutes / DIAL_MAX_MINUTES));
  const strokeDashoffset = CIRCUMFERENCE * (1 - fraction);
  const knobDeg = getDialAngleForMinutes(minutes);
  const knobRad = (knobDeg * Math.PI) / 180;
  const knobX = CENTER + RING_RADIUS * Math.sin(knobRad);
  const knobY = CENTER - RING_RADIUS * Math.cos(knobRad);

  return (
    <View style={[styles.card, compact && { paddingVertical: 10, gap: 6 }]}>
      <View style={styles.clockHeaderRow}>
        <View style={styles.clockCol}>
          <Text style={styles.clockLabel}>▶ 開始</Text>
          <Text style={[styles.clockTime, compact && { fontSize: 19 }]}>{formatClockHHmm(now)}</Text>
          <Text style={styles.clockSub}>現在</Text>
        </View>
        <View style={styles.clockCol}>
          <Text style={[styles.clockLabel, { color: '#EA580C' }]}>🏁 預計完成</Text>
          <Text style={[styles.clockTime, compact && { fontSize: 19 }]}>{formatClockHHmm(end)}</Text>
          <Text style={[styles.clockSub, !sameDay && { color: '#D97706' }]}>
            {sameDay ? '今天' : '明天'}
          </Text>
        </View>
      </View>

      <View
        style={[
          styles.dialBox,
          compact && { height: 200, transform: [{ scale: 0.85 }] },
        ]}
        {...panResponder.panHandlers}
      >
        <Svg width={DIAL_SIZE} height={DIAL_SIZE} viewBox={`0 0 ${DIAL_SIZE} ${DIAL_SIZE}`}>
          <Defs>
            <LinearGradient id="amberArc" x1="0%" y1="0%" x2="100%" y2="100%">
              <Stop offset="0%" stopColor="#D97706" />
              <Stop offset="60%" stopColor="#F59E0B" />
              <Stop offset="100%" stopColor="#EA580C" />
            </LinearGradient>
          </Defs>

          {/* Warm Inner Dial Disc */}
          <Circle cx={CENTER} cy={CENTER} r={85} fill="#FAF7F2" />

          {/* Perimeter Ticks */}
          {Array.from({ length: 48 }).map((_, idx) => {
            const angle = (idx * 7.5 * Math.PI) / 180;
            const isQuarter = idx % 12 === 0;
            const isFiveMin = idx % 2 === 0;
            const rOuter = 82;
            const rInner = isQuarter ? 75 : 78;
            return (
              <Line
                key={`tick-${idx}`}
                x1={CENTER + rInner * Math.sin(angle)}
                y1={CENTER - rInner * Math.cos(angle)}
                x2={CENTER + rOuter * Math.sin(angle)}
                y2={CENTER - rOuter * Math.cos(angle)}
                stroke="#2B2623"
                strokeOpacity={isQuarter ? 0.65 : isFiveMin ? 0.28 : 0.14}
                strokeWidth={isQuarter ? 2.2 : 1.2}
              />
            );
          })}

          {/* Quarter Minute Numerals */}
          <SvgText x={CENTER} y={CENTER - 60} textAnchor="middle" fontSize="10" fontWeight="700" fill="#78716C">
            120
          </SvgText>
          <SvgText x={CENTER + 62} y={CENTER + 4} textAnchor="middle" fontSize="10" fontWeight="700" fill="#78716C">
            30
          </SvgText>
          <SvgText x={CENTER} y={CENTER + 66} textAnchor="middle" fontSize="10" fontWeight="700" fill="#78716C">
            60
          </SvgText>
          <SvgText x={CENTER - 62} y={CENTER + 4} textAnchor="middle" fontSize="10" fontWeight="700" fill="#78716C">
            90
          </SvgText>

          {/* Outer Contrasting Track */}
          <Circle
            cx={CENTER}
            cy={CENTER}
            r={RING_RADIUS}
            stroke="#231F1D"
            strokeWidth={30}
            fill="none"
          />

          {/* Active Amber Arc */}
          <G rotation="-90" origin={`${CENTER}, ${CENTER}`}>
            <Circle
              cx={CENTER}
              cy={CENTER}
              r={RING_RADIUS}
              stroke="url(#amberArc)"
              strokeWidth={24}
              strokeDasharray={`${CIRCUMFERENCE}`}
              strokeDashoffset={strokeDashoffset}
              strokeLinecap="round"
              fill="none"
            />
          </G>

          {/* Tactile Ridges inside Active Arc */}
          {Array.from({ length: 48 }).map((_, idx) => {
            const frac = idx / 48;
            if (frac <= 0.02 || frac >= fraction - 0.02) return null;
            const rad = (idx * 7.5 * Math.PI) / 180;
            return (
              <Line
                key={`ridge-${idx}`}
                x1={CENTER + (RING_RADIUS - 5) * Math.sin(rad)}
                y1={CENTER - (RING_RADIUS - 5) * Math.cos(rad)}
                x2={CENTER + (RING_RADIUS + 5) * Math.sin(rad)}
                y2={CENTER - (RING_RADIUS + 5) * Math.cos(rad)}
                stroke="#78350F"
                strokeOpacity={0.28}
                strokeWidth={2}
                strokeLinecap="round"
              />
            );
          })}

          {/* Fixed Start Marker at 12 o'clock */}
          <Circle cx={CENTER} cy={CENTER - RING_RADIUS} r={11} fill="#FEF3C7" />
          <Path
            d={`M${CENTER - 3} ${CENTER - RING_RADIUS - 4} L${CENTER + 4} ${CENTER - RING_RADIUS} L${CENTER - 3} ${CENTER - RING_RADIUS + 4} Z`}
            fill="#231F1D"
          />

          {/* Draggable End Thumb */}
          <Circle cx={knobX} cy={knobY} r={13} fill="#FFFFFF" stroke="#E5DFD3" strokeWidth={1.5} />
          <Circle cx={knobX} cy={knobY} r={5} fill="#B45309" />
        </Svg>

        {/* Center Living Eye Watching Finger Rotation */}
        <View style={styles.centerEyeOverlay} pointerEvents="none">
          <AbyssEye
            gazeState="FOCUSED"
            moodOverride={isDrowsy ? 'DROWSY' : centerSquished ? 'JOYFUL' : undefined}
            irisStyleId={irisStyleId}
            yawDeg={isDragging ? dragEyeYaw : 0}
            pitchDeg={isDragging ? dragEyePitch : 0}
            paused={isDragging}
            size={72}
          />
        </View>
      </View>

      <Text style={styles.durationValue}>{formatDurationTitle(minutes)}</Text>
      <Text style={styles.durationHint}>拖曳橘色圓環調整專注時長（5～120 分鐘）</Text>
    </View>
  );
};

const styles = StyleSheet.create({
  card: {
    backgroundColor: '#FFFFFF',
    borderRadius: 26,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    paddingVertical: 16,
    paddingHorizontal: 16,
    alignItems: 'center',
    gap: 10,
  },
  clockHeaderRow: {
    flexDirection: 'row',
    width: '100%',
  },
  clockCol: {
    flex: 1,
    alignItems: 'center',
    gap: 2,
  },
  clockLabel: {
    color: '#D97706',
    fontSize: 11,
    fontWeight: '700',
  },
  clockTime: {
    color: '#2B2623',
    fontSize: 21,
    fontWeight: '800',
    fontVariant: ['tabular-nums'],
  },
  clockSub: {
    color: '#78716C',
    fontSize: 11,
  },
  dialBox: {
    width: DIAL_SIZE,
    height: DIAL_SIZE,
    alignItems: 'center',
    justifyContent: 'center',
  },
  centerEyeOverlay: {
    position: 'absolute',
    alignItems: 'center',
    justifyContent: 'center',
  },
  durationValue: {
    color: '#2B2623',
    fontSize: 24,
    fontWeight: '800',
    fontVariant: ['tabular-nums'],
  },
  durationHint: {
    color: '#78716C',
    fontSize: 11,
  },
});
