/**
 * QuietHaven 靜伴空間 × AbyssGaze — Core 3-State FSM & Local-Only Data Guardrails
 * Pure ES module shared by the Offline PWA runtime and Node automated tests.
 */

export const STATES = Object.freeze({
  OPEN: 'STATE_OPEN',
  FOCUS: 'STATE_FOCUS',
  RECHARGE: 'STATE_RECHARGE',
});

export const MODES = Object.freeze({
  open: STATES.OPEN,
  focus: STATES.FOCUS,
  recharge: STATES.RECHARGE,
});

export const DEBOUNCE_WINDOW_MS = 1500;
export const MAX_TASK_CARDS = 3;
export const MAX_TASK_LABEL_LEN = 24;
export const ALLOWED_RECHARGE_MINUTES = Object.freeze([5, 10, 15]);
export const ALLOWED_BREATH_PATTERNS = Object.freeze(['4-4', '4-7-8']);
export const ALLOWED_IRIS_SKINS = Object.freeze(['classic_amber', 'cosmic_nebula', 'mecha_gold']);

export const STORAGE_KEYS = Object.freeze({
  PREFERENCES: 'qh_preferences',
  TASK_CARDS: 'qh_task_cards',
});

export const STATE_META = Object.freeze({
  [STATES.OPEN]: Object.freeze({
    id: STATES.OPEN,
    modeParam: 'open',
    title: '開放交流',
    subtitle: '歡迎討論・隨時可口頭交流',
    shortBadge: '開放交流',
    physicalLabel: '太陽面',
    physicalHex: '#5E826D',
    oledHex: '#4ADE80',
    glowRgba: 'rgba(74, 222, 128, 0.28)',
    symbol: 'sun',
    cameraMustBeOff: true,
    focusModeActive: false,
    asyncReplyTemplate: '目前處於開放交流時段，歡迎直接找我討論或通話 ☕',
  }),
  [STATES.FOCUS]: Object.freeze({
    id: STATES.FOCUS,
    modeParam: 'focus',
    title: '深度專注',
    subtitle: '心流工作進行中・非緊急請改文字留言',
    shortBadge: '深度專注',
    physicalLabel: '雙環面',
    physicalHex: '#C47439',
    oledHex: '#FF6B35',
    glowRgba: 'rgba(255, 107, 53, 0.34)',
    symbol: 'rings',
    cameraMustBeOff: false,
    focusModeActive: true,
    asyncReplyTemplate: '目前進入深度專注心流，非緊急事項請先文字留言，預計 30 分鐘後回覆 🟠',
  }),
  [STATES.RECHARGE]: Object.freeze({
    id: STATES.RECHARGE,
    modeParam: 'recharge',
    title: '感官充能',
    subtitle: '暫休重整・請勿打擾',
    shortBadge: '感官充能',
    physicalLabel: '弦月面',
    physicalHex: '#2F6F8F',
    oledHex: '#60A5FA',
    glowRgba: 'rgba(96, 165, 250, 0.30)',
    symbol: 'crescent',
    cameraMustBeOff: true,
    focusModeActive: true,
    asyncReplyTemplate: '正在進行 10 分鐘無聲感官充能，暫不看訊息，稍後回覆您 🌙',
  }),
});

export const SLOT_TITLES = Object.freeze([
  '現在進行',
  '下一步',
  '待確認',
]);

export const CARD_ICONS = Object.freeze(['circle', 'triangle', 'node']);

export function createDefaultPreferences() {
  return {
    recharge_minutes: 10,
    breath_pattern: '4-4',
    opt_in_gaze_focus: false, // Guardrail 3: Strictly false by default
    haptic_enabled: true,
    iris_skin: 'classic_amber',
    oled_standby: false,
  };
}

export function createDefaultTaskCards() {
  return [
    { slot_index: 0, icon: 'circle', label_short: '完成核心模組原型驗證' },
    { slot_index: 1, icon: 'triangle', label_short: '整理 35 秒實機 Demo 順序' },
    { slot_index: 2, icon: 'node', label_short: '與隊友文字確認簡報微調' },
  ];
}

/**
 * Sanitize local preferences against strict SRS schema (no PII fields allowed).
 */
export function sanitizePreferences(raw) {
  const defaults = createDefaultPreferences();
  if (!raw || typeof raw !== 'object') return defaults;

  const mins = Number(raw.recharge_minutes);
  const recharge_minutes = ALLOWED_RECHARGE_MINUTES.includes(mins)
    ? mins
    : defaults.recharge_minutes;

  const breath_pattern = ALLOWED_BREATH_PATTERNS.includes(raw.breath_pattern)
    ? raw.breath_pattern
    : defaults.breath_pattern;

  const iris_skin = ALLOWED_IRIS_SKINS.includes(raw.iris_skin)
    ? raw.iris_skin
    : defaults.iris_skin;

  return {
    recharge_minutes,
    breath_pattern,
    opt_in_gaze_focus: Boolean(raw.opt_in_gaze_focus),
    haptic_enabled: raw.haptic_enabled === undefined ? defaults.haptic_enabled : Boolean(raw.haptic_enabled),
    iris_skin,
    oled_standby: Boolean(raw.oled_standby),
  };
}

/**
 * Sanitize task cards strictly enforcing MAX_TASK_CARDS (3) and MAX_TASK_LABEL_LEN (24).
 */
export function sanitizeTaskCards(rawList) {
  const defaults = createDefaultTaskCards();
  if (!Array.isArray(rawList)) return defaults;

  return [0, 1, 2].map((slotIndex) => {
    const item = rawList.find((c) => c && Number(c.slot_index) === slotIndex) || rawList[slotIndex];
    const fallback = defaults[slotIndex];
    const rawText = item && typeof item.label_short === 'string' ? item.label_short.trim() : fallback.label_short;
    const clipped = Array.from(rawText).slice(0, MAX_TASK_LABEL_LEN).join('');
    const icon = item && CARD_ICONS.includes(item.icon) ? item.icon : fallback.icon;
    return {
      slot_index: slotIndex,
      icon,
      label_short: clipped,
    };
  });
}

/**
 * Parse whitelisted NFC NDEF / HTTPS query parameters or custom scheme URI.
 * Supports:
 * - https://example.com/?m=open&v=1
 * - ?m=focus&v=1
 * - quiethaven://v1/state?mode=recharge&src=nfc
 */
export function parseNfcPayloadToState(input) {
  if (!input || typeof input !== 'string') return null;
  const trimmed = input.trim();
  if (!trimmed) return null;

  try {
    let url;
    if (trimmed.startsWith('?')) {
      url = new URL(`https://local.quiethaven/${trimmed}`);
    } else if (/^https?:\/\//i.test(trimmed) || /^quiethaven:\/\//i.test(trimmed)) {
      // Custom scheme URL parsing normalized cleanly
      const normalized = trimmed.replace(/^quiethaven:\/\//i, 'https://quiethaven.local/');
      url = new URL(normalized);
    } else {
      return null;
    }

    const modeRaw = (url.searchParams.get('m') || url.searchParams.get('mode') || '').toLowerCase();
    return MODES[modeRaw] || null;
  } catch {
    return null;
  }
}

/**
 * Build the NDEF Universal URI for a given state.
 */
export function buildNdefUri(stateId, baseOrigin = 'https://quiethaven.local/') {
  const meta = STATE_META[stateId];
  if (!meta) return '';
  const cleanBase = baseOrigin.split('?')[0].split('#')[0];
  const sep = cleanBase.includes('?') ? '&' : '?';
  return `${cleanBase}${sep}m=${meta.modeParam}&v=1`;
}

/**
 * Compute countdown remaining seconds cleanly without resetting on duplicate state taps.
 */
export function formatCountdownMMSS(totalSeconds) {
  const clamped = Math.max(0, Math.floor(totalSeconds));
  const mins = Math.floor(clamped / 60);
  const secs = clamped % 60;
  return `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
}

/**
 * Compute breath phase & progress (0..1) for 4-4 or 4-7-8 pacer with high precision.
 */
export function evaluateBreathCycle(elapsedMs, pattern = '4-4') {
  const safeMs = Math.max(0, elapsedMs);
  if (pattern === '4-7-8') {
    const cycleMs = 19000;
    const pos = safeMs % cycleMs;
    if (pos < 4000) {
      const p = pos / 4000;
      return { phase: 'inhale', label: '吸氣 4 秒', progress: p, scale: 0.72 + p * 0.28 };
    }
    if (pos < 11000) {
      return { phase: 'hold', label: '停留 7 秒', progress: (pos - 4000) / 7000, scale: 1.0 };
    }
    const p = (pos - 11000) / 8000;
    return { phase: 'exhale', label: '吐氣 8 秒', progress: p, scale: 1.0 - p * 0.28 };
  }

  // Default SRS FR-06: 4s inhale / 4s exhale (8,000ms period, error <= +-0.1s)
  const cycleMs = 8000;
  const pos = safeMs % cycleMs;
  if (pos < 4000) {
    const p = pos / 4000;
    return { phase: 'inhale', label: '吸氣 4 秒', progress: p, scale: 0.72 + p * 0.28 };
  }
  const p = (pos - 4000) / 4000;
  return { phase: 'exhale', label: '吐氣 4 秒', progress: p, scale: 1.0 - p * 0.28 };
}

/**
 * 3-State Finite State Machine with 1,500ms NFC Debounce Controller.
 */
export class QuietHavenFSM {
  constructor(initialState = STATES.OPEN, initialTimeMs = 0) {
    this.state = STATE_META[initialState] ? initialState : STATES.OPEN;
    this.lastTransitionAt = initialTimeMs;
    this.rechargeStartedAt = initialState === STATES.RECHARGE ? initialTimeMs : null;
    this.rechargeCompleted = false;
    this.transitionCount = 0;
  }

  /**
   * Attempt a state transition.
   * @param {string} targetState - One of STATES.*
   * @param {object} options
   * @param {'nfc'|'manual'|'url'|'system'} [options.source='manual']
   * @param {number} [options.nowMs=Date.now()]
   * @returns {object} transition result with camera & timer directives
   */
  transition(targetState, { source = 'manual', nowMs = Date.now() } = {}) {
    if (!STATE_META[targetState]) {
      return {
        changed: false,
        state: this.state,
        ignoredReason: 'INVALID_STATE',
        cameraShouldRelease: STATE_META[this.state].cameraMustBeOff,
        hapticPulse: false,
        resetTimer: false,
      };
    }

    // Same-state re-trigger never resets countdown or causes flicker (TC-02)
    if (targetState === this.state) {
      return {
        changed: false,
        state: this.state,
        ignoredReason: 'SAME_STATE',
        cameraShouldRelease: STATE_META[this.state].cameraMustBeOff,
        hapticPulse: source === 'nfc',
        resetTimer: false,
      };
    }

    // Enforce 1,500ms debounce window on NFC/physical cube flips to prevent tumble flicker
    const elapsedSinceLast = nowMs - this.lastTransitionAt;
    if (source === 'nfc' && this.transitionCount > 0 && elapsedSinceLast < DEBOUNCE_WINDOW_MS) {
      return {
        changed: false,
        state: this.state,
        ignoredReason: 'DEBOUNCE_WINDOW',
        remainingDebounceMs: DEBOUNCE_WINDOW_MS - elapsedSinceLast,
        cameraShouldRelease: STATE_META[this.state].cameraMustBeOff,
        hapticPulse: true,
        resetTimer: false,
      };
    }

    const prevState = this.state;
    this.state = targetState;
    this.lastTransitionAt = nowMs;
    this.transitionCount += 1;

    if (targetState === STATES.RECHARGE) {
      this.rechargeStartedAt = nowMs;
      this.rechargeCompleted = false;
    } else {
      this.rechargeStartedAt = null;
      this.rechargeCompleted = false;
    }

    return {
      changed: true,
      prevState,
      state: this.state,
      ignoredReason: null,
      cameraShouldRelease: STATE_META[this.state].cameraMustBeOff,
      hapticPulse: true,
      resetTimer: targetState === STATES.RECHARGE,
    };
  }
}
