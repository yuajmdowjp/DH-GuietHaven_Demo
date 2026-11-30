import assert from 'node:assert/strict';
import test from 'node:test';
import {
  analyzeGazeMetrics,
  buildInterventionCommand,
  computeGravityTiltDeg,
  computeGyroMagnitude,
  DEFAULT_BLOCKED_APPS,
  evaluateUnlockChallenge,
  getAngerLevelForElapsedSec,
  getCoolingAngerLevel,
  getPenaltyUnlockSeconds,
  isFlatOnDesk,
  isIncrementalSlideMotion,
  requiresPettingToCalm,
} from './gazeEngine.ts';

test('FOCUSED state when yaw, pitch, and IMU are stable', () => {
  const res = analyzeGazeMetrics(4, -2, null, DEFAULT_BLOCKED_APPS, 0.2, 2.0, true, 0.02, 'DESK_LOCK');
  assert.equal(res.gazeState, 'FOCUSED');
  assert.equal(res.oppressionLevel, 0);
  assert.ok(res.focusScore >= 90);
});

test('DESK_LOCK catches gentle pickup at 13 deg tilt', () => {
  const res = analyzeGazeMetrics(0, 0, null, DEFAULT_BLOCKED_APPS, 0.3, 13.0, true, 0.05, 'DESK_LOCK');
  assert.equal(res.gazeState, 'DISTRACTED');
  assert.equal(res.oppressionLevel, 3);
  const cmd = buildInterventionCommand('IOS', res.gazeState, 5.0, res.reason);
  assert.equal(cmd.action, 'IOS_SCREEN_TIME_SHIELD');
});

test('DESK_LOCK catches straight-up lift impulse via accelDeltaG', () => {
  const res = analyzeGazeMetrics(0, 0, null, DEFAULT_BLOCKED_APPS, 0.1, 2.0, true, 0.32, 'DESK_LOCK');
  assert.equal(res.gazeState, 'DISTRACTED');
  assert.equal(res.oppressionLevel, 3);
});

test('STAND_GAZE and HANDHELD ignore phone motion and use YOLO eyes only', () => {
  // Violent phone movement in hand while eyes stay centered -> FOCUSED!
  const handheld = analyzeGazeMetrics(3, -8, null, DEFAULT_BLOCKED_APPS, 4.5, 42.0, true, 0.9, 'HANDHELD', [], 2);
  assert.equal(handheld.gazeState, 'FOCUSED');

  // Reading a book slightly looking down (-26 deg) in STAND_GAZE -> FOCUSED!
  const readingBook = analyzeGazeMetrics(2, -26, null, DEFAULT_BLOCKED_APPS, 2.0, 25.0, true, 0.5, 'STAND_GAZE', [], 2);
  assert.equal(readingBook.gazeState, 'FOCUSED');

  // Looking away sideways (yaw 35 deg) -> DISTRACTED!
  const turnedAway = analyzeGazeMetrics(35, -5, null, DEFAULT_BLOCKED_APPS, 0.0, 0.0, true, 0.0, 'STAND_GAZE', [], 1);
  assert.equal(turnedAway.gazeState, 'DISTRACTED');
});

test('3D gravity vector tilt angle math (flat on desk -> 45 deg handheld)', () => {
  const flat = { x: 0, y: 0, z: -1 };
  const tilted45 = { x: 0, y: -Math.SQRT1_2, z: -Math.SQRT1_2 };
  const deg = computeGravityTiltDeg(tilted45, flat);
  assert.ok(Math.abs(deg - 45) < 0.1);
  assert.ok(Math.abs(computeGyroMagnitude(3, 4, 0) - 5) < 1e-6);
});

test('Unlock challenge requires verified steady gaze for full duration', () => {
  assert.equal(evaluateUnlockChallenge(5.0, 5.0, false).unlocked, false);
  assert.equal(evaluateUnlockChallenge(3.2, 5.0, true).unlocked, false);
  assert.equal(evaluateUnlockChallenge(5.0, 5.0, true).unlocked, true);
});

test('HANDHELD reading whitelist allows reading apps and blocks social apps', () => {
  const allowed = ['com.apple.iBooks', 'com.amazon.Lassen'];
  const ok = analyzeGazeMetrics(2, -2, 'com.apple.iBooks', DEFAULT_BLOCKED_APPS, 0.1, 2, true, 0, 'HANDHELD', allowed);
  assert.equal(ok.gazeState, 'FOCUSED');
  const bad = analyzeGazeMetrics(2, -2, 'com.burbn.instagram', DEFAULT_BLOCKED_APPS, 0.1, 2, true, 0, 'HANDHELD', allowed);
  assert.equal(bad.gazeState, 'DISTRACTED');
});

test('APP_SWITCHED_AWAY triggers immediate distraction', () => {
  const res = analyzeGazeMetrics(0, 0, 'APP_SWITCHED_AWAY', DEFAULT_BLOCKED_APPS, 0, 0, true, 0, 'DESK_LOCK');
  assert.equal(res.gazeState, 'DISTRACTED');
  assert.equal(res.oppressionLevel, 3);
});

test('DESK_LOCK skips DRIFTING and jumps straight to DISTRACTED (ANGRY) on pickup, and isFlatOnDesk detects flat rest', () => {
  const pickup = analyzeGazeMetrics(0, 0, null, DEFAULT_BLOCKED_APPS, 1.0, 10.5, true, 0, 'DESK_LOCK');
  assert.equal(pickup.gazeState, 'DISTRACTED');
  assert.equal(isFlatOnDesk({ x: 0.05, y: 0.04, z: -0.99 }), true);
  assert.equal(isFlatOnDesk({ x: 0.0, y: -0.71, z: -0.71 }), false);
});

test('Escalating penalty curve scales from 3s (Lv.1) to 15s (Lv.4) and cools gradually', () => {
  assert.equal(getAngerLevelForElapsedSec(2.0), 1);
  assert.equal(getAngerLevelForElapsedSec(7.0), 2);
  assert.equal(getAngerLevelForElapsedSec(11.0), 3);
  assert.equal(getAngerLevelForElapsedSec(15.0), 4);

  assert.equal(getPenaltyUnlockSeconds(1), 3.0);
  assert.equal(getPenaltyUnlockSeconds(2), 6.0);
  assert.equal(getPenaltyUnlockSeconds(3), 10.0);
  assert.equal(getPenaltyUnlockSeconds(4), 15.0);

  assert.equal(requiresPettingToCalm(1), false);
  assert.equal(requiresPettingToCalm(2), false);
  assert.equal(requiresPettingToCalm(3), true);
  assert.equal(requiresPettingToCalm(4), true);

  assert.equal(getCoolingAngerLevel(4, 0.0), 4);
  assert.equal(getCoolingAngerLevel(4, 0.35), 3);
  assert.equal(getCoolingAngerLevel(4, 0.6), 2);
  assert.equal(getCoolingAngerLevel(4, 0.9), 1);

  assert.equal(isIncrementalSlideMotion(null, { x: 100, y: 100 }), false);
  assert.equal(isIncrementalSlideMotion({ x: 100, y: 100 }, { x: 102, y: 101 }), false);
  assert.equal(isIncrementalSlideMotion({ x: 100, y: 100 }, { x: 112, y: 103 }), true);
});
