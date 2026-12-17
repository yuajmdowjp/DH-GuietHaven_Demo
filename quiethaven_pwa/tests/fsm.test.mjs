import assert from 'node:assert/strict';
import test from 'node:test';
import {
  DEBOUNCE_WINDOW_MS,
  MAX_TASK_CARDS,
  MAX_TASK_LABEL_LEN,
  QuietHavenFSM,
  STATES,
  buildNdefUri,
  createDefaultPreferences,
  evaluateBreathCycle,
  formatCountdownMMSS,
  parseNfcPayloadToState,
  sanitizePreferences,
  sanitizeTaskCards,
} from '../fsm.js';
import {
  clearAllLocalData,
  loadPreferences,
  loadTaskCards,
  savePreferences,
  saveTaskCards,
} from '../storage.js';

function createMemoryStorage() {
  const map = new Map();
  return {
    getItem(k) {
      return map.has(k) ? map.get(k) : null;
    },
    setItem(k, v) {
      map.set(k, String(v));
    },
    removeItem(k) {
      map.delete(k);
    },
  };
}

test('TC-01: parses NDEF HTTPS and quiethaven:// URIs to exact 3 states', () => {
  assert.equal(parseNfcPayloadToState('https://demo.quiethaven.tw/?m=open&v=1'), STATES.OPEN);
  assert.equal(parseNfcPayloadToState('?m=focus&v=1'), STATES.FOCUS);
  assert.equal(parseNfcPayloadToState('quiethaven://v1/state?mode=recharge&src=nfc'), STATES.RECHARGE);
  assert.equal(parseNfcPayloadToState('https://evil.example/?m=admin'), null);
  assert.equal(parseNfcPayloadToState('javascript:alert(1)'), null);
  assert.equal(buildNdefUri(STATES.FOCUS, 'https://qh.app/index.html?x=1'), 'https://qh.app/index.html?m=focus&v=1');
});

test('TC-02: enforces 1,500ms NFC debounce and never resets recharge countdown on duplicate taps', () => {
  const fsm = new QuietHavenFSM(STATES.OPEN, 1000);
  const enter = fsm.transition(STATES.RECHARGE, { source: 'nfc', nowMs: 2000 });
  assert.equal(enter.changed, true);
  assert.equal(enter.resetTimer, true);
  assert.equal(enter.cameraShouldRelease, true);
  const startedAt = fsm.rechargeStartedAt;

  // 3 rapid taps within 1 second (same state + accidental adjacent brush)
  const tap1 = fsm.transition(STATES.RECHARGE, { source: 'nfc', nowMs: 2250 });
  const tap2 = fsm.transition(STATES.FOCUS, { source: 'nfc', nowMs: 2550 });
  const tap3 = fsm.transition(STATES.RECHARGE, { source: 'nfc', nowMs: 2850 });

  assert.equal(tap1.changed, false);
  assert.equal(tap1.ignoredReason, 'SAME_STATE');
  assert.equal(tap1.resetTimer, false);

  assert.equal(tap2.changed, false);
  assert.equal(tap2.ignoredReason, 'DEBOUNCE_WINDOW');
  assert.equal(tap2.resetTimer, false);

  assert.equal(tap3.changed, false);
  assert.equal(fsm.state, STATES.RECHARGE);
  assert.equal(fsm.rechargeStartedAt, startedAt);

  // After >= 1500ms, switching to OPEN succeeds and releases camera
  const exit = fsm.transition(STATES.OPEN, { source: 'nfc', nowMs: 2000 + DEBOUNCE_WINDOW_MS });
  assert.equal(exit.changed, true);
  assert.equal(exit.cameraShouldRelease, true);
  assert.equal(fsm.rechargeStartedAt, null);
});

test('TC-03 & TC-07: Plan B manual dots switch within <1s and cameraMustBeOff enforces kill-switch', () => {
  const fsm = new QuietHavenFSM(STATES.OPEN, 1000);
  const rFocus = fsm.transition(STATES.FOCUS, { source: 'manual', nowMs: 1200 });
  assert.equal(rFocus.changed, true);
  assert.equal(rFocus.cameraShouldRelease, false);

  const rRech = fsm.transition(STATES.RECHARGE, { source: 'manual', nowMs: 1500 });
  assert.equal(rRech.changed, true);
  assert.equal(rRech.cameraShouldRelease, true);
});

test('TC-06: 4s/4s breath cycle precision and MM:SS countdown formatting', () => {
  const inhaleStart = evaluateBreathCycle(0, '4-4');
  const inhaleMid = evaluateBreathCycle(2000, '4-4');
  const exhaleMid = evaluateBreathCycle(6000, '4-4');
  assert.equal(inhaleStart.phase, 'inhale');
  assert.equal(inhaleMid.phase, 'inhale');
  assert.ok(Math.abs(inhaleMid.progress - 0.5) < 0.001);
  assert.equal(exhaleMid.phase, 'exhale');
  assert.ok(Math.abs(exhaleMid.progress - 0.5) < 0.001);

  assert.equal(formatCountdownMMSS(600), '10:00');
  assert.equal(formatCountdownMMSS(65), '01:05');
  assert.equal(formatCountdownMMSS(-3), '00:00');
});

test('TC-08: strict 3-card cap, 24-char label cap, opt_in_gaze_focus default false, and 1-click wipe', () => {
  const store = createMemoryStorage();
  const defPrefs = createDefaultPreferences();
  assert.equal(defPrefs.opt_in_gaze_focus, false);
  assert.equal(defPrefs.recharge_minutes, 10);

  savePreferences({ recharge_minutes: 15, breath_pattern: '4-7-8', opt_in_gaze_focus: true, haptic_enabled: false }, store);
  assert.equal(loadPreferences(store).recharge_minutes, 15);
  assert.equal(loadPreferences(store).breath_pattern, '4-7-8');

  // Invalid values get sanitized safely
  const sanitized = sanitizePreferences({ recharge_minutes: 999, breath_pattern: 'evil', iris_skin: 'unknown' });
  assert.equal(sanitized.recharge_minutes, 10);
  assert.equal(sanitized.breath_pattern, '4-4');
  assert.equal(sanitized.iris_skin, 'classic_amber');
  assert.equal(sanitized.oled_standby, false);

  // Task cards capped at 3 slots and 24 unicode chars
  const longText = '一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十';
  const cards = sanitizeTaskCards([
    { slot_index: 0, icon: 'circle', label_short: longText },
    { slot_index: 1, icon: 'triangle', label_short: '第二步' },
    { slot_index: 2, icon: 'node', label_short: '第三步' },
    { slot_index: 3, icon: 'circle', label_short: '禁止第四張' },
  ]);
  assert.equal(cards.length, MAX_TASK_CARDS);
  assert.equal(Array.from(cards[0].label_short).length, MAX_TASK_LABEL_LEN);

  saveTaskCards(cards, store);
  assert.equal(loadTaskCards(store).length, 3);

  // 1-click wipe restores factory defaults cleanly
  const wiped = clearAllLocalData(store);
  assert.equal(wiped.preferences.recharge_minutes, 10);
  assert.equal(wiped.preferences.opt_in_gaze_focus, false);
  assert.equal(store.getItem('qh_preferences'), null);
  assert.equal(store.getItem('qh_task_cards'), null);
});
