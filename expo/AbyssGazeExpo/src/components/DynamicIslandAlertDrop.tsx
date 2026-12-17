import React, { useEffect, useRef } from 'react';
import { Animated, Easing, StyleSheet, Text, View } from 'react-native';
import {
  DistractionTrigger,
  getDynamicSpeechBubble,
  getPenaltyUnlockSeconds,
  IrisSkinId,
  PersonalityId,
  requiresPettingToCalm,
} from '../engine/gazeEngine';
import { AbyssEye } from './AbyssEye';

interface DynamicIslandAlertDropProps {
  visible: boolean;
  speech: string;
  trigger?: DistractionTrigger;
  distractionCount?: number;
  yawDeg?: number;
  pitchDeg?: number;
  angerLevel?: number;
  distractedElapsedSec?: number;
  personality?: PersonalityId;
  irisStyleId?: IrisSkinId;
}

/**
 * Rounded-square drop-down card featuring a large left-aligned angry Living Eye
 * that escalates and bounces faster while rotating with the phone, plus a
 * hopping comic speech bubble and bottom-right live penalty countdown readout.
 */
export const DynamicIslandAlertDrop: React.FC<DynamicIslandAlertDropProps> = ({
  visible,
  speech,
  trigger = 'appSwitch',
  distractionCount = 1,
  yawDeg = 0,
  pitchDeg = 0,
  angerLevel = 1,
  distractedElapsedSec = 0,
  personality = 'tsundere_supervisor',
  irisStyleId = 'classic_amber',
}) => {
  const clampedAnger = Math.min(4, Math.max(1, angerLevel));
  const slideAnim = useRef(new Animated.Value(-200)).current;
  const scaleAnim = useRef(new Animated.Value(0.86)).current;
  const bounceYAnim = useRef(new Animated.Value(0)).current;
  const bounceScaleAnim = useRef(new Animated.Value(1)).current;

  useEffect(() => {
    Animated.parallel([
      Animated.spring(slideAnim, {
        toValue: visible ? 14 : -210,
        damping: 15,
        stiffness: 180,
        useNativeDriver: true,
      }),
      Animated.timing(scaleAnim, {
        toValue: visible ? 1 : 0.86,
        duration: 220,
        easing: Easing.out(Easing.cubic),
        useNativeDriver: true,
      }),
    ]).start();
  }, [scaleAnim, slideAnim, visible]);

  useEffect(() => {
    if (!visible) {
      bounceYAnim.setValue(0);
      bounceScaleAnim.setValue(1);
      return;
    }

    const upMs = [240, 190, 150, 115][clampedAnger - 1];
    const downMs = [250, 190, 150, 115][clampedAnger - 1];
    const restMs = [210, 120, 60, 20][clampedAnger - 1];
    const jumpY = -(6 + clampedAnger * 2);

    const loop = Animated.loop(
      Animated.sequence([
        Animated.parallel([
          Animated.timing(bounceYAnim, {
            toValue: jumpY,
            duration: upMs,
            easing: Easing.out(Easing.back(1.8)),
            useNativeDriver: true,
          }),
          Animated.timing(bounceScaleAnim, {
            toValue: 1.04 + clampedAnger * 0.015,
            duration: upMs,
            easing: Easing.out(Easing.quad),
            useNativeDriver: true,
          }),
        ]),
        Animated.parallel([
          Animated.timing(bounceYAnim, {
            toValue: 0,
            duration: downMs,
            easing: Easing.bounce,
            useNativeDriver: true,
          }),
          Animated.timing(bounceScaleAnim, {
            toValue: 1,
            duration: downMs,
            easing: Easing.out(Easing.quad),
            useNativeDriver: true,
          }),
        ]),
        Animated.delay(restMs),
      ])
    );

    loop.start();
    return () => loop.stop();
  }, [bounceScaleAnim, bounceYAnim, clampedAnger, visible]);

  if (!visible) return null;

  const stageSpeech = getDynamicSpeechBubble(
    trigger,
    clampedAnger,
    distractionCount,
    new Date().getHours(),
    personality
  );
  const rawBase = clampedAnger > 1 ? stageSpeech : (speech || stageSpeech);
  const escalatedSpeech =
    rawBase.replace(/[！!]+$/, '') + '！'.repeat(clampedAnger >= 3 ? 3 : clampedAnger);
  const mins = Math.floor(Math.max(0, distractedElapsedSec) / 60);
  const secs = Math.floor(Math.max(0, distractedElapsedSec) % 60);
  const timerStr = `${mins}:${secs.toString().padStart(2, '0')}`;
  const penaltySec = getPenaltyUnlockSeconds(clampedAnger);
  const needsPet = requiresPettingToCalm(clampedAnger);

  return (
    <Animated.View
      pointerEvents="none"
      style={[
        styles.container,
        {
          transform: [{ translateY: slideAnim }, { scale: scaleAnim }],
        },
      ]}
    >
      <View
        style={[
          styles.islandCard,
          { borderColor: clampedAnger >= 3 ? '#EF4444' : 'rgba(239, 68, 68, 0.72)' },
        ]}
      >
        <View style={styles.eyeLeft}>
          <AbyssEye
            gazeState="DISTRACTED"
            moodOverride="ANGRY"
            yawDeg={yawDeg}
            pitchDeg={pitchDeg}
            angerLevel={clampedAnger}
            irisStyleId={irisStyleId}
            size={84}
          />
        </View>

        <View style={styles.rightCol}>
          <Animated.View
            style={[
              styles.bubbleWrap,
              {
                transform: [{ translateY: bounceYAnim }, { scale: bounceScaleAnim }],
              },
            ]}
          >
            <View style={styles.tailOuter} />
            <View style={styles.tailInner} />
            <View style={[styles.speechBubble, { borderWidth: 1.8 + clampedAnger * 0.35 }]}>
              <Text style={styles.speechText} numberOfLines={2}>
                {escalatedSpeech}
              </Text>
            </View>
          </Animated.View>

          <View style={styles.timerPill}>
            <Text style={styles.timerLabel}>偷看 </Text>
            <Text style={styles.timerValue}>{timerStr}</Text>
            <Text style={styles.timerPenalty}>
              {needsPet ? ` · 需撫摸${penaltySec}s` : ` · 懲罰${penaltySec}s`}
            </Text>
          </View>
        </View>
      </View>
    </Animated.View>
  );
};

const styles = StyleSheet.create({
  container: {
    position: 'absolute',
    top: 8,
    left: 16,
    right: 16,
    zIndex: 50,
    alignItems: 'center',
  },
  islandCard: {
    width: '100%',
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: '#110707',
    borderRadius: 34,
    borderWidth: 1.5,
    borderColor: 'rgba(239, 68, 68, 0.72)',
    paddingVertical: 14,
    paddingLeft: 20,
    paddingRight: 16,
    gap: 10,
    shadowColor: '#000000',
    shadowOffset: { width: 0, height: 12 },
    shadowOpacity: 0.35,
    shadowRadius: 18,
    elevation: 14,
  },
  eyeLeft: {
    marginRight: 2,
  },
  rightCol: {
    flex: 1,
    alignItems: 'flex-end',
    gap: 6,
  },
  bubbleWrap: {
    width: '100%',
    flexDirection: 'row',
    alignItems: 'center',
  },
  timerPill: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: 'rgba(69, 10, 10, 0.92)',
    borderRadius: 999,
    borderWidth: 1,
    borderColor: 'rgba(239, 68, 68, 0.65)',
    paddingHorizontal: 10,
    paddingVertical: 3,
  },
  timerLabel: {
    color: '#FECACA',
    fontSize: 10,
    fontWeight: '700',
  },
  timerValue: {
    color: '#F87171',
    fontSize: 12,
    fontWeight: '900',
    fontVariant: ['tabular-nums'],
  },
  timerPenalty: {
    color: '#FFFFFF',
    fontSize: 10,
    fontWeight: '800',
  },
  tailOuter: {
    width: 0,
    height: 0,
    borderTopWidth: 8,
    borderBottomWidth: 8,
    borderRightWidth: 11,
    borderTopColor: 'transparent',
    borderBottomColor: 'transparent',
    borderRightColor: '#EF4444',
    marginRight: -10,
    zIndex: 1,
  },
  tailInner: {
    width: 0,
    height: 0,
    borderTopWidth: 6,
    borderBottomWidth: 6,
    borderRightWidth: 9,
    borderTopColor: 'transparent',
    borderBottomColor: 'transparent',
    borderRightColor: '#FFF5F5',
    marginRight: -2,
    zIndex: 3,
  },
  speechBubble: {
    flex: 1,
    backgroundColor: '#FFF5F5',
    borderRadius: 18,
    borderWidth: 2,
    borderColor: '#EF4444',
    paddingVertical: 11,
    paddingHorizontal: 14,
    zIndex: 2,
  },
  speechText: {
    color: '#B91C1C',
    fontSize: 17,
    fontWeight: '900',
    letterSpacing: 0.4,
    textAlign: 'center',
  },
});
