/**
 * QuietHaven Local-Only Persistence Layer
 * Strictly sandboxed to localStorage keys qh_preferences & qh_task_cards.
 * Zero remote API clients, zero PII, 1-click full wipe (< 1s).
 */

import {
  STORAGE_KEYS,
  createDefaultPreferences,
  createDefaultTaskCards,
  sanitizePreferences,
  sanitizeTaskCards,
} from './fsm.js';

function resolveStorage(customStorage) {
  if (customStorage) return customStorage;
  if (typeof window !== 'undefined' && window.localStorage) {
    return window.localStorage;
  }
  return null;
}

export function loadPreferences(customStorage) {
  const store = resolveStorage(customStorage);
  if (!store) return createDefaultPreferences();
  try {
    const raw = store.getItem(STORAGE_KEYS.PREFERENCES);
    if (!raw) return createDefaultPreferences();
    return sanitizePreferences(JSON.parse(raw));
  } catch {
    return createDefaultPreferences();
  }
}

export function savePreferences(prefs, customStorage) {
  const clean = sanitizePreferences(prefs);
  const store = resolveStorage(customStorage);
  if (store) {
    store.setItem(STORAGE_KEYS.PREFERENCES, JSON.stringify(clean));
  }
  return clean;
}

export function loadTaskCards(customStorage) {
  const store = resolveStorage(customStorage);
  if (!store) return createDefaultTaskCards();
  try {
    const raw = store.getItem(STORAGE_KEYS.TASK_CARDS);
    if (!raw) return createDefaultTaskCards();
    return sanitizeTaskCards(JSON.parse(raw));
  } catch {
    return createDefaultTaskCards();
  }
}

export function saveTaskCards(cards, customStorage) {
  const clean = sanitizeTaskCards(cards);
  const store = resolveStorage(customStorage);
  if (store) {
    store.setItem(STORAGE_KEYS.TASK_CARDS, JSON.stringify(clean));
  }
  return clean;
}

export function clearAllLocalData(customStorage) {
  const store = resolveStorage(customStorage);
  if (store) {
    store.removeItem(STORAGE_KEYS.PREFERENCES);
    store.removeItem(STORAGE_KEYS.TASK_CARDS);
  }
  return {
    preferences: createDefaultPreferences(),
    taskCards: createDefaultTaskCards(),
  };
}

export function inspectRawLocalStorage(customStorage) {
  const store = resolveStorage(customStorage);
  if (!store) return {};
  return {
    [STORAGE_KEYS.PREFERENCES]: store.getItem(STORAGE_KEYS.PREFERENCES),
    [STORAGE_KEYS.TASK_CARDS]: store.getItem(STORAGE_KEYS.TASK_CARDS),
  };
}
