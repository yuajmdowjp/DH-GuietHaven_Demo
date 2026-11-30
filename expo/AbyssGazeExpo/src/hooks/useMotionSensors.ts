import { Accelerometer, Gyroscope } from 'expo-sensors';
import { useCallback, useEffect, useRef, useState } from 'react';
import {
  computeGravityDirectionalDeg,
  computeGravityTiltDeg,
  computeGyroMagnitude,
  isFlatOnDesk,
  Vector3D,
} from '../engine/gazeEngine';

export interface MotionTelemetry {
  gyroAvailable: boolean;
  accelAvailable: boolean;
  gyroPeakRadS: number;
  tiltDeltaDeg: number;
  accelDeltaG: number;
  tiltYawDeg: number;
  tiltPitchDeg: number;
  isFlatResting: boolean;
  calibrateBaseline: () => void;
}

/**
 * Always-warm Accelerometer + Gyroscope hook with optional low-power interval
 * plus flat-desk detection so putting the phone flat down always registers as steady rest.
 */
export function useMotionSensors(enabled: boolean, lowPowerMode = false): MotionTelemetry {
  const [gyroAvailable, setGyroAvailable] = useState(false);
  const [accelAvailable, setAccelAvailable] = useState(false);
  const [gyroPeakRadS, setGyroPeakRadS] = useState(0);
  const [tiltDeltaDeg, setTiltDeltaDeg] = useState(0);
  const [accelDeltaG, setAccelDeltaG] = useState(0);
  const [tiltYawDeg, setTiltYawDeg] = useState(0);
  const [tiltPitchDeg, setTiltPitchDeg] = useState(0);
  const [isFlatResting, setIsFlatResting] = useState(false);

  const baselineGRef = useRef<Vector3D | null>(null);
  const latestGRef = useRef<Vector3D | null>(null);
  const peakGyroRef = useRef<{ value: number; timestamp: number }>({ value: 0, timestamp: 0 });

  const calibrateBaseline = useCallback(() => {
    if (latestGRef.current) {
      baselineGRef.current = { ...latestGRef.current };
    } else {
      baselineGRef.current = null;
    }
    peakGyroRef.current = { value: 0, timestamp: Date.now() };
    setGyroPeakRadS(0);
    setTiltDeltaDeg(0);
    setAccelDeltaG(0);
    setTiltYawDeg(0);
    setTiltPitchDeg(0);
  }, []);

  useEffect(() => {
    const intervalMs = lowPowerMode ? 260 : 90;
    if (gyroAvailable) Gyroscope.setUpdateInterval(intervalMs);
    if (accelAvailable) Accelerometer.setUpdateInterval(intervalMs);
  }, [accelAvailable, gyroAvailable, lowPowerMode]);

  useEffect(() => {
    if (!enabled) {
      setGyroPeakRadS(0);
      setTiltDeltaDeg(0);
      setAccelDeltaG(0);
      setTiltYawDeg(0);
      setTiltPitchDeg(0);
      setIsFlatResting(false);
      return;
    }

    let mounted = true;
    let gyroSub: { remove: () => void } | null = null;
    let accelSub: { remove: () => void } | null = null;

    (async () => {
      try {
        const [gAvail, aAvail] = await Promise.all([
          Gyroscope.isAvailableAsync(),
          Accelerometer.isAvailableAsync(),
        ]);
        if (!mounted) return;
        setGyroAvailable(gAvail);
        setAccelAvailable(aAvail);

        const initInterval = lowPowerMode ? 260 : 90;

        if (gAvail) {
          Gyroscope.setUpdateInterval(initInterval);
          gyroSub = Gyroscope.addListener(({ x, y, z }) => {
            const mag = computeGyroMagnitude(x, y, z);
            const now = Date.now();
              if (mag >= peakGyroRef.current.value || now - peakGyroRef.current.timestamp > 900) {
                peakGyroRef.current = { value: mag, timestamp: now };
              } else {
                peakGyroRef.current.value = Math.max(mag, peakGyroRef.current.value * 0.85);
              }
              setGyroPeakRadS(Number(peakGyroRef.current.value.toFixed(2)));
            });
        }

        if (aAvail) {
          Accelerometer.setUpdateInterval(initInterval);
          accelSub = Accelerometer.addListener(({ x, y, z }) => {
            const current: Vector3D = { x, y, z };
            latestGRef.current = current;
            if (!baselineGRef.current) {
              baselineGRef.current = { ...current };
            }
            const base = baselineGRef.current;
            const tilt = computeGravityTiltDeg(current, base);
            const curNorm = Math.sqrt(x * x + y * y + z * z);
            const baseNorm = Math.sqrt(base.x * base.x + base.y * base.y + base.z * base.z);
            const linearSpike = Math.abs(curNorm - baseNorm);
            const dir = computeGravityDirectionalDeg(current, base);

            setTiltDeltaDeg(Number(tilt.toFixed(1)));
            setAccelDeltaG(Number(linearSpike.toFixed(2)));
            setTiltYawDeg(Number(dir.tiltYawDeg.toFixed(1)));
            setTiltPitchDeg(Number(dir.tiltPitchDeg.toFixed(1)));
            setIsFlatResting(isFlatOnDesk(current));
          });
        }
      } catch {
        if (mounted) {
          setGyroAvailable(false);
          setAccelAvailable(false);
        }
      }
    })();

    return () => {
      mounted = false;
      gyroSub?.remove();
      accelSub?.remove();
    };
  }, [enabled, lowPowerMode]);

  return {
    gyroAvailable,
    accelAvailable,
    gyroPeakRadS,
    tiltDeltaDeg,
    accelDeltaG,
    tiltYawDeg,
    tiltPitchDeg,
    isFlatResting,
    calibrateBaseline,
  };
}
