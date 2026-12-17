import assert from 'node:assert/strict';
import test from 'node:test';
import {
  analyzeGazeMetrics,
  applySessionOutcome,
  applyVictoryRewardStroke,
  buildInterventionCommand,
  computeGravityTiltDeg,
  computeGyroMagnitude,
  consumeForgivenessPass,
  createDefaultProfile,
  DEFAULT_BLOCKED_APPS,
  evaluateUnlockChallenge,
  formatClockMMSS,
  getAngerLevelForElapsedSec,
  getBondLevel,
  getCoolingAngerLevel,
  getDynamicSpeechBubble,
  getPenaltyUnlockSeconds,
  isFlatOnDesk,
  isIncrementalSlideMotion,
  replenishProfilePasses,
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

test('P0 dynamic speech bubble varies by anger level, time of day, and repeat count', () => {
  const dayMild = getDynamicSpeechBubble('appSwitch', 1, 1, 14);
  const nightMild = getDynamicSpeechBubble('appSwitch', 1, 1, 2);
  const repeatLv3 = getDynamicSpeechBubble('appSwitch', 3, 3, 14);
  const furyLv4 = getDynamicSpeechBubble('deskPickup', 4, 3, 16);

  assert.notEqual(dayMild, nightMild);
  assert.ok(repeatLv3.includes('3'));
  assert.ok(furyLv4.includes('消氣'));
});

test('P0 contract completion awards streak, XP, victory reward petting cap, while abort preserves clean boundary', () => {
  const day1 = new Date('2026-11-29T10:00:00Z');
  const day2 = new Date('2026-11-30T10:00:00Z');
  const nextWeek = new Date('2026-12-08T10:00:00Z');

  let profile = createDefaultProfile(day1);
  assert.equal(profile.weeklyForgivenessPasses, 2);

  // Completed session on Day 1
  const out1 = applySessionOutcome(
    profile,
    {
      taskTitle: '論文第二章',
      modeId: 'STAND_GAZE',
      modeTitle: '立架視線陪伴',
      targetMinutes: 45,
      actualElapsedSeconds: 2700,
      completed: true,
      averageFocusScore: 96,
      distractionCount: 0,
    },
    day1
  );
  profile = out1.profile;
  assert.equal(out1.record.completionStatus, 'COMPLETED');
  assert.equal(profile.streakDays, 1);
  assert.equal(profile.totalFocusMinutes, 45);
  assert.equal(out1.record.xpEarned, 140);

  // Victory petting reward bonus (max 5 strokes * 5 XP = +25 XP)
  let count = 0;
  for (let i = 0; i < 6; i++) {
    const r = applyVictoryRewardStroke(profile, count, day1);
    profile = r.profile;
    if (r.xpAdded > 0) count++;
  }
  assert.equal(count, 5);
  assert.equal(profile.bondXp, 165);
  assert.equal(getBondLevel(profile.bondXp), 2);

  // Consecutive day 2 completion -> streak increments to 2
  const out2 = applySessionOutcome(
    profile,
    {
      taskTitle: '',
      modeId: 'DESK_LOCK',
      modeTitle: '桌面防拿模式',
      targetMinutes: 25,
      actualElapsedSeconds: 1500,
      completed: true,
      averageFocusScore: 88,
      distractionCount: 1,
    },
    day2
  );
  profile = out2.profile;
  assert.equal(profile.streakDays, 2);
  assert.equal(out2.record.taskTitle, '深淵專注契約');

  // Consume forgiveness passes -> 2 -> 1 -> 0 -> denied -> next ISO week replenishes to 2
  const p1 = consumeForgivenessPass(profile, day2);
  assert.equal(p1.granted, true);
  assert.equal(p1.profile.weeklyForgivenessPasses, 1);
  const p2 = consumeForgivenessPass(p1.profile, day2);
  assert.equal(p2.granted, true);
  assert.equal(p2.profile.weeklyForgivenessPasses, 0);
  const p3 = consumeForgivenessPass(p2.profile, day2);
  assert.equal(p3.granted, false);
  const pWeek = replenishProfilePasses(p3.profile, nextWeek);
  assert.equal(pWeek.weeklyForgivenessPasses, 2);

  assert.equal(formatClockMMSS(125), '02:05');
});

test('P1 & P2: iris skin unlocks, 3 personalities, and 3-day drowsy detection', async () => {
  const mod = await import('./gazeEngine.ts');
  const day1 = new Date('2026-11-29T10:00:00Z');
  let p = mod.createDefaultProfile(day1);
  assert.deepEqual(p.unlockedIrisIds, ['classic_amber']);
  assert.equal(p.equippedIrisId, 'classic_amber');

  const drillCopy = mod.getDynamicSpeechBubble('appSwitch', 1, 1, 14, 'drill_sergeant');
  const gentleCopy = mod.getDynamicSpeechBubble('appSwitch', 1, 1, 14, 'gentle_mentor');
  assert.notEqual(drillCopy, gentleCopy);

  const res60 = mod.applySessionOutcome(
    p,
    {
      taskTitle: '深度衝刺',
      modeId: 'STAND_GAZE',
      modeTitle: '立架視線陪伴',
      targetMinutes: 60,
      actualElapsedSeconds: 3600,
      completed: true,
      averageFocusScore: 95,
      distractionCount: 0,
    },
    day1
  );
  p = res60.profile;
  assert.equal(p.unlockedIrisIds.includes('cosmic_nebula'), true);
  assert.equal(p.unlockedIrisIds.includes('mecha_gold'), false);

  const res180 = mod.applySessionOutcome(
    p,
    {
      taskTitle: '長程閱讀',
      modeId: 'DESK_LOCK',
      modeTitle: '桌面防拿模式',
      targetMinutes: 120,
      actualElapsedSeconds: 7200,
      completed: true,
      averageFocusScore: 98,
      distractionCount: 0,
    },
    day1
  );
  p = res180.profile;
  assert.equal(p.unlockedIrisIds.includes('mecha_gold'), true);

  const fourDaysLater = new Date('2026-12-03T11:00:00Z');
  assert.equal(mod.isProfileDrowsy(p, fourDaysLater), true);
  assert.equal(mod.isProfileDrowsy(p, day1), false);

  // Dial wheel math + boundary wrap-around guard
  assert.equal(mod.getDialAngleForMinutes(30), 90);
  assert.equal(mod.getDialAngleForMinutes(60), 180);
  assert.equal(mod.snapDialMinutesForDegrees(135, 30, false), 45);
  assert.equal(mod.snapDialMinutesForDegrees(12, 115, true), 120);
  assert.equal(mod.snapDialMinutesForDegrees(45, 120, false), 15);
  assert.equal(mod.formatDurationTitle(90), '1 小時 30 分');
});

test('P2 HCI Principles: Goal Reflection, Head Resonance, 8-Peer Spotlight, Cross-Day Narrative', async () => {
  const mod = await import('./gazeEngine.ts');

  // Principle 3: taskTitle Goal Reflection injection across personalities
  const reflectionBubble = mod.getDynamicSpeechBubble(
    'appSwitch',
    1,
    1,
    15,
    'tsundere_supervisor',
    '高微習題第三章'
  );
  assert.equal(reflectionBubble.includes('【高微習題第三章】'), true);
  assert.equal(
    mod.buildGoalReflectionReason('切換到其他應用程式', '高微習題第三章').includes('【高微習題第三章】'),
    true
  );

  // Principle 2: FocusHeadResonanceDetector bilateral oscillation triggers & respects cooldown
  const detector = new mod.FocusHeadResonanceDetector();
  const baseMs = 1_000_000;
  const yaws = [-8, 8, -7, 7, -6];
  let triggeredCount = 0;
  for (let i = 0; i < yaws.length; i++) {
    if (detector.ingest(yaws[i], 'FOCUSED', false, false, baseMs + i * 350)) {
      triggeredCount += 1;
    }
  }
  assert.equal(triggeredCount, 1);
  // Immediately repeating within 10s cooldown should not trigger again
  for (let i = 0; i < yaws.length; i++) {
    assert.equal(
      detector.ingest(yaws[i], 'FOCUSED', false, false, baseMs + 2200 + i * 300),
      false
    );
  }
  assert.equal(mod.getSelfRestraintPraise('tsundere_supervisor').includes('克制住'), true);

  // Principle 4: 8-peer squad + auto-promoting ANGRY allies into Spotlight
  const squad = mod.buildEightPeerSquad('classic_amber', false);
  assert.equal(squad.length, 7); // 7 peers + host = 8 total
  const calmSpot = mod.selectSpotlightPeers(squad, null);
  assert.equal(calmSpot.length, 2);
  const satCalm = mod.selectSatellitePeers(squad, calmSpot);
  assert.equal(satCalm.length, 5);

  const distractedSquad = squad.map((p, idx) =>
    idx === 5 ? { ...p, mood: 'ANGRY', angerLevel: 3, distractedSec: 18 } : p
  );
  const angrySpot = mod.selectSpotlightPeers(distractedSquad, null);
  assert.equal(angrySpot[0].memberId, distractedSquad[5].memberId);

  // Principle 5: 3 consecutive late-night sessions memory narrative
  let prof = mod.createDefaultProfile(new Date(2026, 11, 1, 23, 30, 0));
  for (let d = 1; d <= 3; d++) {
    const dt = new Date(2026, 11, d, 23, 45, 0);
    prof = mod.applySessionOutcome(
      prof,
      {
        taskTitle: '計網複習',
        modeId: 'DESK_LOCK',
        modeTitle: '桌面防拿模式',
        targetMinutes: 45,
        actualElapsedSeconds: 2700,
        completed: true,
        averageFocusScore: 95,
        distractionCount: 0,
      },
      dt
    ).profile;
  }
  const lateNarrative = mod.buildReflectiveNarrative(
    prof,
    prof.sessionHistory[0],
    new Date(2026, 11, 3, 23, 50, 0)
  );
  assert.equal(lateNarrative.includes('連續 3 個晚上'), true);

  // Room Code strict 4-digit numeric sanitation & validation
  assert.equal(mod.sanitizeRoomCodeInput('a!8#4b92999'), '8492');
  assert.equal(mod.isValidRoomCode('8492'), true);
  assert.equal(mod.isValidRoomCode('849'), false);
  assert.equal(mod.isValidRoomCode('84925'), false);
  assert.equal(mod.isValidRoomCode('84@2'), false);
});

test('Co-Focus unified contract: synced remaining countdown & member focusMode propagation', async () => {
  const mod = await import('./gazeEngine.ts');
  const startMs = Date.parse('2026-12-04T12:00:00Z');
  assert.equal(
    mod.computeSyncedRemainingSeconds(45, '2026-12-04T12:00:00Z', startMs + 125_000),
    45 * 60 - 125
  );
  assert.equal(mod.computeSyncedRemainingSeconds(30, null, startMs + 10_000), 30 * 60);
  assert.equal(
    mod.computeSyncedRemainingSeconds(1, '2026-12-04T12:00:00Z', startMs + 90_000),
    0
  );

  const squad = mod.buildEightPeerSquad('classic_amber', false);
  assert.equal(squad.every((p) => p.focusMode === 'DESK_LOCK' || p.focusMode === 'STAND_GAZE' || p.focusMode === 'HANDHELD'), true);
  assert.equal(squad.some((p) => p.focusMode === 'HANDHELD' && !p.cameraEnabled), true);
  assert.equal(squad.some((p) => p.focusMode === 'STAND_GAZE' && p.cameraEnabled), true);
});

test('Security hardening: endpoint TLS validation, JPEG base64 filter, and sync expiry guard', async () => {
  const mod = await import('./gazeEngine.ts');

  // Cleartext LAN & userinfo/query URLs rejected
  assert.equal(mod.validateBackendBaseUrl('http://192.168.1.123:8000', true), null);
  assert.equal(mod.validateBackendBaseUrl('http://127.0.0.1:8000', false), null);
  assert.equal(mod.validateBackendBaseUrl('http://127.0.0.1:8000/', true), 'http://127.0.0.1:8000');
  assert.equal(mod.validateBackendBaseUrl('https://user:pass@api.abyssgaze.example', true), null);
  assert.equal(mod.validateBackendBaseUrl('https://api.abyssgaze.example/', false), 'https://api.abyssgaze.example');

  // Co-Focus JPEG base64 validation
  assert.equal(mod.sanitizeCoFocusJpegBase64('ZmFrZV9wdXBpbF9qcGVn'), null);
  assert.equal(mod.sanitizeCoFocusJpegBase64('iVBORw0KGgoAAAANSUhEUg=='), null);
  assert.equal(mod.sanitizeCoFocusJpegBase64('/9j/4AAQSkZJRg=='), '/9j/4AAQSkZJRg==');
  assert.equal(
    mod.sanitizeCoFocusJpegBase64('data:image/jpeg;base64,/9j/4AAQSkZJRg=='),
    '/9j/4AAQSkZJRg=='
  );
  assert.equal(mod.sanitizeCoFocusJpegBase64('/9j/' + 'A'.repeat(200_004)), null);

  // Sync expiry & targetMinutes clamping
  const now = Date.parse('2026-12-10T08:00:00Z');
  assert.equal(mod.clampSyncedTargetMinutes(240), 120);
  assert.equal(mod.clampSyncedTargetMinutes(2), 5);
  assert.equal(mod.isExpiredSyncedStart(25, '2026-12-10T07:00:00Z', now), true);
  assert.equal(mod.isExpiredSyncedStart(25, '2026-12-10T07:50:00Z', now), false);
});
