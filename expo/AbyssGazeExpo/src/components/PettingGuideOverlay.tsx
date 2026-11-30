import React, { useEffect, useRef } from 'react';
import { Animated, Easing, StyleSheet, Text, View } from 'react-native';
import Svg, { G, Path, Polygon } from 'react-native-svg';

interface PettingGuideOverlayProps {
  visible: boolean;
  emphasized?: boolean;
}

/**
 * Text-free finger-sliding demonstration featuring a semi-transparent
 * thick double-headed curved arrow rotated CCW 225 degrees near the top head
 * of the eyeball, with an upright finger cue gliding along the rotated arc.
 */
export const PettingGuideOverlay: React.FC<PettingGuideOverlayProps> = ({
  visible,
  emphasized = false,
}) => {
  const glideAnim = useRef(new Animated.Value(0)).current;

  useEffect(() => {
    if (!visible) {
      glideAnim.setValue(0);
      return;
    }
    const loop = Animated.loop(
      Animated.sequence([
        Animated.timing(glideAnim, {
          toValue: 1,
          duration: 850,
          easing: Easing.inOut(Easing.sin),
          useNativeDriver: true,
        }),
        Animated.timing(glideAnim, {
          toValue: 0,
          duration: 850,
          easing: Easing.inOut(Easing.sin),
          useNativeDriver: true,
        }),
      ])
    );
    loop.start();
    return () => loop.stop();
  }, [glideAnim, visible]);

  if (!visible) return null;

  // Bezier samples rotated -225 deg around (100, 42)
  const fingerX = glideAnim.interpolate({
    inputRange: [0, 0.25, 0.5, 0.75, 1],
    outputRange: [35.0, 12.7, -5.7, -19.9, -30.2],
  });
  const fingerY = glideAnim.interpolate({
    inputRange: [0, 0.25, 0.5, 0.75, 1],
    outputRange: [-30.2, -19.9, -5.7, 12.7, 35.0],
  });

  return (
    <View style={styles.overlay} pointerEvents="none">
      <Svg width={200} height={200} viewBox="0 0 200 200">
        <G opacity={emphasized ? 0.58 : 0.46} transform="translate(0, 58) rotate(-225 100 42)">
          <Path
            d="M 36 28 Q 100 72 164 28"
            fill="none"
            stroke="#DC2626"
            strokeWidth={12}
            strokeLinecap="butt"
          />
          <Polygon points="19.5,16.7 46.1,16.7 29.1,41.5" fill="#DC2626" />
          <Polygon points="180.5,16.7 153.9,16.7 170.9,41.5" fill="#DC2626" />
        </G>
      </Svg>

      <Animated.View
        style={[
          styles.fingerWrap,
          {
            transform: [{ translateX: fingerX }, { translateY: fingerY }],
          },
        ]}
      >
        <View style={styles.rippleDot} />
        <Text style={styles.fingerEmoji}>👆</Text>
      </Animated.View>
    </View>
  );
};

const styles = StyleSheet.create({
  overlay: {
    position: 'absolute',
    width: 200,
    height: 200,
    transform: [{ translateX: -26 }, { translateY: -88 }],
    alignItems: 'center',
    justifyContent: 'center',
    zIndex: 200,
    elevation: 24,
  },
  fingerWrap: {
    position: 'absolute',
    marginTop: 8,
    alignItems: 'center',
    justifyContent: 'center',
  },
  rippleDot: {
    position: 'absolute',
    top: -4,
    width: 22,
    height: 22,
    borderRadius: 11,
    backgroundColor: 'rgba(253, 224, 71, 0.45)',
    borderWidth: 1.5,
    borderColor: '#FEF08A',
  },
  fingerEmoji: {
    fontSize: 30,
    textShadowColor: 'rgba(0, 0, 0, 0.4)',
    textShadowOffset: { width: 0, height: 2 },
    textShadowRadius: 4,
  },
});
