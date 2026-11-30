import React from 'react';
import { Modal, Pressable, StyleSheet, Text, View } from 'react-native';
import Svg, { Circle } from 'react-native-svg';
import { AbyssEye } from './AbyssEye';

interface ShieldOverlayProps {
  visible: boolean;
  reason: string;
  unlockMessage: string;
  sustainedSeconds: number;
  requiredSeconds: number;
  isVerifying: boolean;
  autoTrackingActive: boolean;
  onHoldStart: () => void;
  onHoldEnd: () => void;
}

export const ShieldOverlay: React.FC<ShieldOverlayProps> = ({
  visible,
  reason,
  unlockMessage,
  sustainedSeconds,
  requiredSeconds,
  isVerifying,
  autoTrackingActive,
  onHoldStart,
  onHoldEnd,
}) => {
  const progress = requiredSeconds > 0 ? Math.min(1, sustainedSeconds / requiredSeconds) : 0;
  const radius = 96;
  const circumference = 2 * Math.PI * radius;
  const strokeDashoffset = circumference * (1 - progress);

  return (
    <Modal visible={visible} transparent animationType="fade" statusBarTranslucent>
      <View style={styles.backdrop}>
        <View style={styles.card}>
          <View style={styles.badge}>
            <Text style={styles.badgeText}>[SURPRISED] · SCREEN TIME SHIELD</Text>
          </View>

          <Text style={styles.title}>小眼睛偵測到你分心了！</Text>
          <Text style={styles.reason}>{reason}</Text>

          <View style={styles.ringWrapper}>
            <Svg width={212} height={212} style={styles.ringSvg}>
              <Circle
                cx="106"
                cy="106"
                r={radius}
                stroke="#EAE4D9"
                strokeWidth="8"
                fill="none"
              />
              <Circle
                cx="106"
                cy="106"
                r={radius}
                stroke="#D97706"
                strokeWidth="8"
                fill="none"
                strokeDasharray={`${circumference}`}
                strokeDashoffset={strokeDashoffset}
                strokeLinecap="round"
                rotation="-90"
                origin="106, 106"
              />
            </Svg>
            <View style={styles.eyeCenter}>
              <AbyssEye
                gazeState={isVerifying ? 'FOCUSED' : 'DISTRACTED'}
                moodOverride={isVerifying ? 'JOYFUL' : 'ANGRY'}
                yawDeg={0}
                pitchDeg={0}
                size={132}
              />
            </View>
          </View>

          <Text style={[styles.timer, { color: isVerifying ? '#D97706' : '#DC2626' }]}>
            {sustainedSeconds.toFixed(1)} / {requiredSeconds.toFixed(1)} 秒
          </Text>
          <Text style={styles.message}>{unlockMessage}</Text>

          <Pressable
            onPressIn={onHoldStart}
            onPressOut={onHoldEnd}
            style={[
              styles.holdButton,
              { backgroundColor: isVerifying ? '#D97706' : '#2B2623' },
            ]}
          >
            <Text style={styles.holdButtonText}>
              {autoTrackingActive
                ? '請將手機放回基準姿態並直視鏡頭（或按住此鈕驗證）'
                : isVerifying
                ? '正在驗證裝置穩定歸位...'
                : `將手機放回基準角度並按住滿 ${requiredSeconds.toFixed(0)} 秒解鎖`}
            </Text>
          </Pressable>
        </View>
      </View>
    </Modal>
  );
};

const styles = StyleSheet.create({
  backdrop: {
    flex: 1,
    backgroundColor: 'rgba(243, 241, 236, 0.94)',
    justifyContent: 'center',
    padding: 20,
  },
  card: {
    backgroundColor: '#FFFFFF',
    borderRadius: 32,
    borderWidth: 1,
    borderColor: '#E5DFD3',
    padding: 24,
    alignItems: 'center',
    gap: 12,
    shadowColor: '#8C7E6A',
    shadowOffset: { width: 0, height: 14 },
    shadowOpacity: 0.16,
    shadowRadius: 24,
    elevation: 10,
  },
  badge: {
    backgroundColor: '#FEF2F2',
    borderColor: '#FECACA',
    borderWidth: 1,
    borderRadius: 999,
    paddingHorizontal: 12,
    paddingVertical: 5,
  },
  badgeText: {
    color: '#DC2626',
    fontSize: 11,
    fontWeight: '700',
    fontFamily: 'Courier',
  },
  title: {
    color: '#2B2623',
    fontSize: 21,
    fontWeight: '800',
  },
  reason: {
    color: '#78716C',
    fontSize: 12,
    textAlign: 'center',
    lineHeight: 18,
  },
  ringWrapper: {
    width: 212,
    height: 212,
    alignItems: 'center',
    justifyContent: 'center',
    marginVertical: 4,
  },
  ringSvg: {
    position: 'absolute',
  },
  eyeCenter: {
    alignItems: 'center',
    justifyContent: 'center',
  },
  timer: {
    fontSize: 20,
    fontWeight: '800',
    fontFamily: 'Courier',
  },
  message: {
    color: '#78716C',
    fontSize: 12,
    textAlign: 'center',
  },
  holdButton: {
    width: '100%',
    borderRadius: 18,
    paddingVertical: 15,
    paddingHorizontal: 14,
    alignItems: 'center',
    marginTop: 6,
  },
  holdButtonText: {
    color: '#FFFFFF',
    fontSize: 13,
    fontWeight: '700',
    textAlign: 'center',
  },
});
