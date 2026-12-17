/**
 * QuietHaven 靜伴空間 × AbyssGaze — Typed Native/Expo Companion Engine (v1.0 Readiness)
 * Implements SRS v2.0 3-State FSM, 1,500ms NFC Debounce, 4-4 Breath Pacer, and Zero-Telemetry Guardrails.
 */

export type QuietHavenState = 'STATE_OPEN' | 'STATE_FOCUS' | 'STATE_RECHARGE';
export type BreathPattern = '4-4' | '4-7-8';
export type TransitionSource = 'nfc' | 'manual' | 'url';

export interface QuietHavenStateMeta {
  id: QuietHavenState;
  modeParam: 'open' | 'focus' | 'recharge';
  title: string;
  subtitle: string;
  physicalHex: string;
  oledHex: string;
  cameraMustBeOff: boolean;
  focusModeActive: boolean;
}

export interface QuietHavenPreferences {
  recharge_minutes: 5 | 10 | 15;
  breath_pattern: BreathPattern;
  opt_in_gaze_focus: boolean;
  haptic_enabled: boolean;
}

export interface QuietHavenTaskCard {
  slot_index: 0 | 1 | 2;
  icon: 'circle' | 'triangle' | 'node';
  label_short: string;
}

export const QH_DEBOUNCE_WINDOW_MS = 1500;
export const QH_MAX_TASK_CARDS = 3;
export const QH_MAX_TASK_LABEL_LEN = 24;

export const QH_STATE_META: Record<QuietHavenState, QuietHavenStateMeta> = {
  STATE_OPEN: {
    id: 'STATE_OPEN',
    modeParam: 'open',
    title: '開放交流',
    subtitle: '歡迎討論・隨時可口頭交流',
    physicalHex: '#5E826D',
    oledHex: '#4ADE80',
    cameraMustBeOff: true,
    focusModeActive: false,
  },
  STATE_FOCUS: {
    id: 'STATE_FOCUS',
    modeParam: 'focus',
    title: '深度專注',
    subtitle: '心流工作進行中・非緊急請改文字留言',
    physicalHex: '#C47439',
    oledHex: '#FF6B35',
    cameraMustBeOff: false,
    focusModeActive: true,
  },
  STATE_RECHARGE: {
    id: 'STATE_RECHARGE',
    modeParam: 'recharge',
    title: '感官充能',
    subtitle: '暫休重整・請勿打擾',
    physicalHex: '#2F6F8F',
    oledHex: '#60A5FA',
    cameraMustBeOff: true,
    focusModeActive: true,
  },
};

export function createDefaultQuietHavenPreferences(): QuietHavenPreferences {
  return {
    recharge_minutes: 10,
    breath_pattern: '4-4',
    opt_in_gaze_focus: false,
    haptic_enabled: true,
  };
}

export function parseQuietHavenNfcUri(uri: string): QuietHavenState | null {
  if (!uri || typeof uri !== 'string') return null;
  const trimmed = uri.trim();
  if (!trimmed) return null;
  try {
    const normalized = trimmed.startsWith('?')
      ? `https://local.quiethaven/${trimmed}`
      : trimmed.replace(/^quiethaven:\/\//i, 'https://quiethaven.local/');
    if (!/^https?:\/\//i.test(normalized)) return null;
    const parsed = new URL(normalized);
    const mode = (parsed.searchParams.get('m') || parsed.searchParams.get('mode') || '').toLowerCase();
    if (mode === 'open') return 'STATE_OPEN';
    if (mode === 'focus') return 'STATE_FOCUS';
    if (mode === 'recharge') return 'STATE_RECHARGE';
    return null;
  } catch {
    return null;
  }
}

export function sanitizeQuietHavenCards(
  cards: Array<{ slot_index: number; icon?: string; label_short?: string }>
): QuietHavenTaskCard[] {
  const validIcons = new Set(['circle', 'triangle', 'node']);
  return ([0, 1, 2] as const).map((slotIndex) => {
    const found = cards.find((c) => Number(c.slot_index) === slotIndex) ?? cards[slotIndex];
    const icon = found?.icon && validIcons.has(found.icon) ? (found.icon as 'circle' | 'triangle' | 'node') : 'circle';
    const rawLabel = typeof found?.label_short === 'string' ? found.label_short.trim() : '';
    return {
      slot_index: slotIndex,
      icon,
      label_short: Array.from(rawLabel).slice(0, QH_MAX_TASK_LABEL_LEN).join(''),
    };
  });
}

export function shouldAllowLocalCamera(state: QuietHavenState, prefs: QuietHavenPreferences): boolean {
  if (QH_STATE_META[state].cameraMustBeOff) return false;
  return Boolean(prefs.opt_in_gaze_focus);
}

export class QuietHavenNativeFSM {
  public state: QuietHavenState;
  public lastTransitionAt: number;
  public rechargeStartedAt: number | null;
  private transitionCount = 0;

  constructor(initialState: QuietHavenState = 'STATE_OPEN', nowMs = 0) {
    this.state = initialState;
    this.lastTransitionAt = nowMs;
    this.rechargeStartedAt = initialState === 'STATE_RECHARGE' ? nowMs : null;
  }

  transition(target: QuietHavenState, source: TransitionSource = 'manual', nowMs = Date.now()) {
    if (target === this.state) {
      return {
        changed: false,
        state: this.state,
        ignoredReason: 'SAME_STATE' as const,
        cameraMustRelease: QH_STATE_META[this.state].cameraMustBeOff,
        resetTimer: false,
      };
    }

    if (source === 'nfc' && this.transitionCount > 0 && nowMs - this.lastTransitionAt < QH_DEBOUNCE_WINDOW_MS) {
      return {
        changed: false,
        state: this.state,
        ignoredReason: 'DEBOUNCE_WINDOW' as const,
        cameraMustRelease: QH_STATE_META[this.state].cameraMustBeOff,
        resetTimer: false,
      };
    }

    this.state = target;
    this.lastTransitionAt = nowMs;
    this.transitionCount += 1;
    this.rechargeStartedAt = target === 'STATE_RECHARGE' ? nowMs : null;

    return {
      changed: true,
      state: this.state,
      ignoredReason: null,
      cameraMustRelease: QH_STATE_META[this.state].cameraMustBeOff,
      resetTimer: target === 'STATE_RECHARGE',
    };
  }
}
