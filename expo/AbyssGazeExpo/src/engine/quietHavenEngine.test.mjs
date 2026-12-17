import assert from 'node:assert/strict';
import test from 'node:test';
import {
  QH_DEBOUNCE_WINDOW_MS,
  QuietHavenNativeFSM,
  createDefaultQuietHavenPreferences,
  parseQuietHavenNfcUri,
  sanitizeQuietHavenCards,
  shouldAllowLocalCamera,
} from './quietHavenEngine.ts';

test('QuietHaven Expo engine parses NDEF URIs and enforces camera-off guardrails', () => {
  assert.equal(parseQuietHavenNfcUri('quiethaven://v1/state?mode=focus&src=nfc'), 'STATE_FOCUS');
  assert.equal(parseQuietHavenNfcUri('https://qh.tw/?m=recharge&v=1'), 'STATE_RECHARGE');
  assert.equal(parseQuietHavenNfcUri('?m=open&v=1'), 'STATE_OPEN');

  const prefs = createDefaultQuietHavenPreferences();
  assert.equal(prefs.opt_in_gaze_focus, false);
  assert.equal(shouldAllowLocalCamera('STATE_FOCUS', prefs), false);
  assert.equal(shouldAllowLocalCamera('STATE_RECHARGE', { ...prefs, opt_in_gaze_focus: true }), false);
  assert.equal(shouldAllowLocalCamera('STATE_OPEN', { ...prefs, opt_in_gaze_focus: true }), false);
  assert.equal(shouldAllowLocalCamera('STATE_FOCUS', { ...prefs, opt_in_gaze_focus: true }), true);
});

test('QuietHaven Expo FSM enforces 1,500ms NFC debounce and card limits', () => {
  const fsm = new QuietHavenNativeFSM('STATE_OPEN', 0);
  assert.equal(fsm.transition('STATE_RECHARGE', 'nfc', 1000).changed, true);
  assert.equal(fsm.transition('STATE_FOCUS', 'nfc', 1500).ignoredReason, 'DEBOUNCE_WINDOW');
  assert.equal(fsm.transition('STATE_OPEN', 'nfc', 1000 + QH_DEBOUNCE_WINDOW_MS).changed, true);

  const cards = sanitizeQuietHavenCards([
    { slot_index: 0, icon: 'circle', label_short: '123456789012345678901234567890' },
  ]);
  assert.equal(cards.length, 3);
  assert.equal(cards[0].label_short.length, 24);
});
