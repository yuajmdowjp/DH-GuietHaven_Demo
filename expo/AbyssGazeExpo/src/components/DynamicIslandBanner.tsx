import React from 'react';
import { StyleSheet, Text, View } from 'react-native';
import { DynamicIslandStatus, GazeState } from '../engine/gazeEngine';

interface DynamicIslandBannerProps {
  status: DynamicIslandStatus;
  gazeState: GazeState;
  focusScore: number;
}

const LABELS: Record<DynamicIslandStatus, string> = {
  FOCUSING: '[IDLE] · 專注凝視中',
  GAZE_DRIFT_WARN: '[CURIOUS] · 視線飄移',
  SHIELD_LOCKED: '[SURPRISED] · 護盾鎖定',
};

const PILL_ACCENTS: Record<GazeState, string> = {
  FOCUSED: '#D97706',
  DRIFTING: '#EA580C',
  DISTRACTED: '#DC2626',
};

export const DynamicIslandBanner: React.FC<DynamicIslandBannerProps> = ({
  status,
  gazeState,
  focusScore,
}) => {
  const accent = PILL_ACCENTS[gazeState];

  return (
    <View style={[styles.pill, { borderColor: `${accent}33` }]}>
      <View style={[styles.dot, { backgroundColor: accent }]} />
      <Text style={styles.label} numberOfLines={1}>
        {LABELS[status]}
      </Text>
      <Text style={[styles.score, { color: accent }]}>{focusScore}%</Text>
    </View>
  );
};

const styles = StyleSheet.create({
  pill: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderRadius: 999,
    paddingHorizontal: 14,
    paddingVertical: 10,
    gap: 10,
    shadowColor: '#8C7E6A',
    shadowOffset: { width: 0, height: 4 },
    shadowOpacity: 0.12,
    shadowRadius: 10,
    elevation: 3,
  },
  dot: {
    width: 8,
    height: 8,
    borderRadius: 4,
  },
  label: {
    flex: 1,
    color: '#2B2623',
    fontSize: 12,
    fontWeight: '700',
    fontFamily: 'Courier',
  },
  score: {
    fontSize: 13,
    fontWeight: '800',
    fontFamily: 'Courier',
  },
});
