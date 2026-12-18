/**
 * QuietHaven 靜伴空間 × AbyssGaze — Main PWA Controller & Judge Showcase Orchestrator
 * Combines AbyssGaze's original icon, 3D porcelain AbyssEye petting/squish/gaze HCI,
 * DurationWheelDial, DynamicIslandBanner, and Slide-to-Recharge with QuietHaven's
 * 3-State FSM, 1.5s NFC debounce, <=100ms camera kill-switch, and zero-telemetry privacy.
 */

import {
  CARD_ICONS,
  DEBOUNCE_WINDOW_MS,
  MAX_TASK_LABEL_LEN,
  QuietHavenFSM,
  SLOT_TITLES,
  STATES,
  STATE_META,
  buildNdefUri,
  createDefaultTaskCards,
  evaluateBreathCycle,
  formatCountdownMMSS,
  parseNfcPayloadToState,
  sanitizeTaskCards,
} from './fsm.js';
import { AbyssEyeRenderer } from './eye.js';
import { renderQrSvgMarkup } from './qr.js';
import {
  clearAllLocalData,
  inspectRawLocalStorage,
  loadPreferences,
  loadTaskCards,
  savePreferences,
  saveTaskCards,
} from './storage.js';

const SVG_NS = 'http://www.w3.org/2000/svg';

const ICON_GLYPHS = {
  circle: '🌊',
  triangle: '🌈',
  node: '🌅',
};

const PASTEL_CARD_SVGS = {
  circle:
    '<svg width="26" height="20" viewBox="0 0 46 36" aria-hidden="true"><path d="M5 10 Q14 4 23 10 T41 10 M5 19 Q14 13 23 19 T41 19 M5 28 Q14 22 23 28 T41 28" fill="none" stroke="#2F546E" stroke-width="2.6" stroke-linecap="round"/></svg>',
  triangle:
    '<svg width="26" height="20" viewBox="0 0 46 36" aria-hidden="true"><path d="M6 30 A17 17 0 0 1 40 30 M12 30 A11 11 0 0 1 34 30 M18 30 A5 5 0 0 1 28 30" fill="none" stroke="#7A4430" stroke-width="2.5" stroke-linecap="round"/></svg>',
  node:
    '<svg width="26" height="20" viewBox="0 0 46 36" aria-hidden="true"><path d="M6 31 A17 17 0 0 1 40 31 Z" fill="rgba(180,136,42,0.28)" stroke="#75581E" stroke-width="2.2"/><path d="M13 31 A10 10 0 0 1 33 31" fill="none" stroke="#75581E" stroke-width="2.1"/></svg>',
};

const FUZZY_TASK_PRESETS = {
  boss: {
    quote: '原話：「那個提案順便改一改晚點看」→ 已拆解為 3 張單步圖示卡',
    cards: [
      { slot_index: 0, icon: 'circle', label_short: '先抓簡報 3 頁核心結論' },
      { slot_index: 1, icon: 'triangle', label_short: '補上預算與時程對照圖' },
      { slot_index: 2, icon: 'node', label_short: '傳文字訊息請主管確認' },
    ],
  },
  class: {
    quote: '原話：「你們這組把期末專題整理一下」→ 已拆解為 3 張單步圖示卡',
    cards: [
      { slot_index: 0, icon: 'circle', label_short: '列出 3 個受眾真實痛點' },
      { slot_index: 1, icon: 'triangle', label_short: '截圖放進實機操作流程' },
      { slot_index: 2, icon: 'node', label_short: '貼群組請組員確認分工' },
    ],
  },
  urgent: {
    quote: '原話：「剛剛客戶講的那幾個問題先處理」→ 已拆解為 3 張單步圖示卡',
    cards: [
      { slot_index: 0, icon: 'circle', label_short: '重現並截圖首要異常畫面' },
      { slot_index: 1, icon: 'triangle', label_short: '修補邏輯並跑過本機測試' },
      { slot_index: 2, icon: 'node', label_short: '更新狀態卡回覆預計時間' },
    ],
  },
};

const STATE_GLYPHS = {
  [STATES.OPEN]: '☀',
  [STATES.FOCUS]: '◎',
  [STATES.RECHARGE]: '🌙',
};

function svgEl(tag, attrs = {}) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs)) {
    node.setAttribute(k, String(v));
  }
  return node;
}

class QuietHavenApp {
  constructor() {
    this.prefs = loadPreferences();
    this.taskCards = loadTaskCards();

    const initialUrlState = parseNfcPayloadToState(window.location.search);
    this.fsm = new QuietHavenFSM(initialUrlState || STATES.OPEN, Date.now());

    this.activeMediaStream = null;
    this.simulatedCamActive = false;
    this.lastKillLatencyMs = 0.2;

    this.countdownRemainingSec = this.prefs.recharge_minutes * 60;
    this.countdownTimerId = null;
    this.toastTimerId = null;
    this.calmMsgTimerId = null;
    this.pebbleReleaseTimerId = null;
    this.pebbleBreathIntervalId = null;
    this.pebbleHoldStartMs = null;
    this.pebbleLastPhase = null;
    this.pebbleLastInhaleSec = -1;
    this.heldColleagueNotes = [];
    this.currentPresetIdx = 0;
    this.serverLanOrigin = null;
    this.oakRiffleTimer = null;
    this.wakeLock = null;
    this.nfcReader = null;
    this.clientId = `qh_${Math.random().toString(36).slice(2, 10)}`;
    this.activePhoneTab = 'companion';
    this.activeCardSlot = 0;
    this.cubeSpinDeg =
      this.fsm.state === STATES.FOCUS ? -120 : this.fsm.state === STATES.RECHARGE ? -240 : 0;
    this.syncEventSource = null;

    // Dial minutes (for DurationWheelDial display, snapped cleanly)
    this.dialMinutes = this.prefs.recharge_minutes;

    this._cacheDom();
    this.eyeRenderer = new AbyssEyeRenderer(this.dom.abyssEyeSvg, {
      onBreathTick: (breath) => {
        if (this.fsm.state === STATES.RECHARGE) {
          this.dom.breathCueBadge.textContent = breath.label;
        }
      },
    });
    this.dialEyeRenderer = new AbyssEyeRenderer(this.dom.dialCenterEyeSvg, { compact: true });
    this.eyeRenderer.setBreathPattern(this.prefs.breath_pattern);
    this.eyeRenderer.setIrisSkin(this.prefs.iris_skin);
    this.dialEyeRenderer.setIrisSkin(this.prefs.iris_skin);
  }

  _cacheDom() {
    const $ = (id) => document.getElementById(id);
    this.dom = {
      appShell: $('appShell'),
      phoneViewport: $('phoneViewport'),
      iosBreathEdgeGlow: $('iosBreathEdgeGlow'),
      abyssEyeSvg: $('abyssEyeSvg'),
      eyeInteractZone: $('eyeInteractZone'),
      pebbleRippleRing: $('pebbleRippleRing'),
      eyeStageContainer: $('eyeStageContainer'),
      dynamicIslandPill: $('dynamicIslandPill'),
      islandLabelText: $('islandLabelText'),
      islandScoreBadge: $('islandScoreBadge'),
      moodTagText: $('moodTagText'),
      calmInteractionPill: $('calmInteractionPill'),
      stateSubtitleText: $('stateSubtitleText'),
      debounceToast: $('debounceToast'),
      localCamPip: $('localCamPip'),
      localCamVideo: $('localCamVideo'),
      rechargeTelemetry: $('rechargeTelemetry'),
      rechargeTimerDisplay: $('rechargeTimerDisplay'),
      breathCueBadge: $('breathCueBadge'),
      slideToRechargeTrack: $('slideToRechargeTrack'),
      slideTrackPrompt: $('slideTrackPrompt'),
      slideTrackKnob: $('slideTrackKnob'),
      planBBar: $('planBBar'),
      planBDots: Array.from(document.querySelectorAll('.plan-b-dot')),
      btnOpenBufferCard: $('btnOpenBufferCard'),
      btnOpenPactShortcut: $('btnOpenPactShortcut'),
      bufferCardOverlay: $('bufferCardOverlay'),
      btnCloseBufferOverlay: $('btnCloseBufferOverlay'),
      bufferCardFlipWrap: $('bufferCardFlipWrap'),
      bufferCardFlipInner: $('bufferCardFlipInner'),
      bufferCardArcCircle: $('bufferCardArcCircle'),
      bufferCardMinutesText: $('bufferCardMinutesText'),
      bufferBackTimerText: $('bufferBackTimerText'),

      // Upgrade 1: 3m Hallway Beacon, Colleague Silent Note Drop, Offline QR & Welcome-Back Digest
      hallwayBeaconBar: $('hallwayBeaconBar'),
      hallwayBeaconGlyph: $('hallwayBeaconGlyph'),
      hallwayBeaconTitle: $('hallwayBeaconTitle'),
      btnOpenAsyncCard: $('btnOpenAsyncCard'),
      beaconAsyncBtnLabel: $('beaconAsyncBtnLabel'),
      heldMessagesTray: $('heldMessagesTray'),
      heldTrayTitle: $('heldTrayTitle'),
      heldMessagesList: $('heldMessagesList'),
      btnClearHeldNotes: $('btnClearHeldNotes'),
      asyncCardOverlay: $('asyncCardOverlay'),
      asyncCardBadge: $('asyncCardBadge'),
      asyncCardMessage: $('asyncCardMessage'),
      standQrSvgWrap: $('standQrSvgWrap'),
      standQrUrlText: $('standQrUrlText'),
      silentNoteChips: Array.from(document.querySelectorAll('[data-quick-note]')),
      customColleagueNoteInput: $('customColleagueNoteInput'),
      btnSendCustomNote: $('btnSendCustomNote'),
      btnModalCopyAsync: $('btnModalCopyAsync'),
      btnCloseAsyncCard: $('btnCloseAsyncCard'),

      // Dedicated Colleague Zero-Touch Guest View (?guest=1)
      colleagueGuestShell: $('colleagueGuestShell'),
      guestLiveStateBadge: $('guestLiveStateBadge'),
      guestLiveStateDesc: $('guestLiveStateDesc'),
      guestQuickBtns: Array.from(document.querySelectorAll('[data-guest-note]')),
      guestCustomNoteInput: $('guestCustomNoteInput'),
      btnGuestSendCustom: $('btnGuestSendCustom'),
      guestSentFeedback: $('guestSentFeedback'),

      // Upgrade 4: Main Screen Single-Step Pastel Anchor & Breakdown Presets
      companionAnchorCard: $('companionAnchorCard'),
      btnAnchorSwitchTab: $('btnAnchorSwitchTab'),
      anchorCardArt: $('anchorCardArt'),
      anchorCardSlotTag: $('anchorCardSlotTag'),
      anchorCardLabel: $('anchorCardLabel'),
      btnCompleteAnchorStep: $('btnCompleteAnchorStep'),
      taskPresetBtns: Array.from(document.querySelectorAll('[data-task-preset]')),
      presetQuotePreview: $('presetQuotePreview'),

      // Phone bottom tabs & panes
      phoneTabs: Array.from(document.querySelectorAll('[data-phone-tab]')),
      phonePaneCompanion: $('phonePaneCompanion'),
      phonePaneSanctuary: $('phonePaneSanctuary'),
      phonePanePrivacy: $('phonePanePrivacy'),

      // DurationWheelDial & Sanctuary
      dialStartTime: $('dialStartTime'),
      dialEndTime: $('dialEndTime'),
      dialDayNote: $('dialDayNote'),
      durationDialBox: $('durationDialBox'),
      durationDialSvg: $('durationDialSvg'),
      dialCenterEyeSvg: $('dialCenterEyeSvg'),
      dialDurationLabel: $('dialDurationLabel'),
      rechargePresetBtns: Array.from(document.querySelectorAll('[data-recharge-preset]')),
      skinRows: Array.from(document.querySelectorAll('[data-iris-skin]')),
      prefBreathPattern: $('prefBreathPattern'),

      // Task cards, 3-Slot Trade-Off Negotiation & Privacy
      drawerTaskList: $('drawerTaskList'),
      btnAdvanceTask: $('btnAdvanceTask'),
      btnToggleNegotiateBox: $('btnToggleNegotiateBox'),
      insertNegotiateBox: $('insertNegotiateBox'),
      negotiateTaskInput: $('negotiateTaskInput'),
      btnSwapSlot1: $('btnSwapSlot1'),
      btnSwapSlot2: $('btnSwapSlot2'),
      asyncTemplatePreview: $('asyncTemplatePreview'),
      btnCopyAsyncStatus: $('btnCopyAsyncStatus'),
      camGuardStatusValue: $('camGuardStatusValue'),
      camKillLatencyValue: $('camKillLatencyValue'),
      swStatusValue: $('swStatusValue'),
      lanSyncStatusValue: $('lanSyncStatusValue'),
      btnTestFocusCam: $('btnTestFocusCam'),
      btnTestSimCam: $('btnTestSimCam'),
      prefHaptic: $('prefHaptic'),
      prefOptInGaze: $('prefOptInGaze'),
      nfcUriList: $('nfcUriList'),
      btnStartWebNfc: $('btnStartWebNfc'),
      btnCopyShortcutGuide: $('btnCopyShortcutGuide'),
      localStorageInspector: $('localStorageInspector'),
      btnWipeLocalData: $('btnWipeLocalData'),
      btnPrintTeamPact: $('btnPrintTeamPact'),

      // Phone OLED toggle
      btnPhoneOledToggle: $('btnPhoneOledToggle'),

      // Pure 3-Object Figure 4 Sketch Prototype Console
      consoleSyncDot: $('consoleSyncDot'),
      cubeDragArena: $('cubeDragArena'),
      cubeCameraRig: $('cubeCameraRig'),
      walnutBlock: $('walnutBlock'),
      blockTopFace: $('blockTopFace'),
      btnBlockFlipArrow: $('btnBlockFlipArrow'),
      blockUnderGlow: $('blockUnderGlow'),
      carvedBtns: Array.from(document.querySelectorAll('.carved-btn')),
      btnStressPebble: $('btnStressPebble'),
      pebbleJellyInner: $('pebbleJellyInner'),
      pebbleThumbDimple: $('pebbleThumbDimple'),
      pebbleCastShadow: $('pebbleCastShadow'),
      pebbleDeskRipples: $('pebbleDeskRipples'),
      btnConsoleBufferCard: $('btnConsoleBufferCard'),
      btnConsoleAdvanceCard: $('btnConsoleAdvanceCard'),
      consolePastelCards: $('consolePastelCards'),
      pastelCards: Array.from(document.querySelectorAll('.pastel-card')),
    };
  }

  init() {
    this._determineInitialLayoutMode();
    this._applyOledTheme(this.prefs.oled_standby);
    this._bindEvents();
    this._bindEyeGestures();
    this._bindSlideTrack();
    this._bindDurationDial();
    this._bindCubeDrag();
    this._registerServiceWorker();
    this._connectLanSync();
    this._syncPreferencesInputs();
    this._renderDurationDial();
    this._renderNfcUris();
    this._renderStandGuestQr();
    this._renderTaskCards();
    this._renderStorageInspector();
    this._applyStateVisuals(this.fsm.state, { resetBreathTimer: true });
    this.eyeRenderer.start();
    this.dialEyeRenderer.start();
    this._requestWakeLock();
  }

  _determineInitialLayoutMode() {
    const params = new URLSearchParams(window.location.search);
    const isGuest = params.get('guest') === '1';
    if (isGuest) {
      this.dom.appShell.classList.remove('console-mode');
      this.dom.appShell.classList.add('guest-mode');
      return;
    }
    this.dom.appShell.classList.remove('guest-mode');

    const forceConsole = params.get('console') === '1';
    const forceOled = params.get('oled') === '1';
    const forcePhone = params.get('phone') === '1' || forceOled;
    const isStandalone =
      window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
    const isRealMobile =
      /Android|iPhone|iPod|Mobile/i.test(navigator.userAgent) ||
      (window.matchMedia('(pointer: coarse)').matches && window.innerWidth <= 820);

    if (forceOled) {
      this.prefs = savePreferences({ ...this.prefs, oled_standby: true });
    }

    const useConsoleMode = forceConsole || (!forcePhone && !isStandalone && !isRealMobile);
    this.dom.appShell.classList.toggle('console-mode', useConsoleMode);
  }

  _applyOledTheme(enabled) {
    const isOn = Boolean(enabled);
    this.dom.phoneViewport.classList.toggle('oled-blackout', isOn);
    this.dom.btnPhoneOledToggle.textContent = isOn ? '紙感' : 'OLED';
  }

  _toggleOledTheme({ broadcast = true } = {}) {
    const next = !this.prefs.oled_standby;
    this.prefs = savePreferences({ ...this.prefs, oled_standby: next });
    this._applyOledTheme(next);
    this._renderStorageInspector();
    if (broadcast) {
      this._publishSyncEvent({ type: 'preferences', oled_standby: next });
    }
  }

  _bindEvents() {
    this.dom.btnPhoneOledToggle.addEventListener('click', () => this._toggleOledTheme());

    window.addEventListener('resize', () => this._determineInitialLayoutMode());

    // Phone Bottom Tab Bar (App.tsx bottomTabBar pattern)
    this.dom.phoneTabs.forEach((tab) => {
      tab.addEventListener('click', () => this._switchPhoneTab(tab.dataset.phoneTab));
    });

    // Plan B Invisible Bottom Dots (FR-03, TC-07)
    this.dom.planBDots.forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = parseNfcPayloadToState(`?m=${btn.dataset.mode}&v=1`);
        if (target) {
          this.applyStateTransition(target, { source: 'manual' });
        }
      });
    });

    // Upgrade 1: 3m Hallway Beacon, Colleague Silent Note Drop & Welcome-Back Digest
    this.dom.btnOpenAsyncCard.addEventListener('click', () => {
      this.dom.asyncCardOverlay.classList.remove('hidden');
    });
    this.dom.btnCloseAsyncCard.addEventListener('click', () => {
      this.dom.asyncCardOverlay.classList.add('hidden');
    });
    this.dom.asyncCardOverlay.addEventListener('click', (e) => {
      if (e.target === this.dom.asyncCardOverlay) {
        this.dom.asyncCardOverlay.classList.add('hidden');
      }
    });
    this.dom.btnModalCopyAsync.addEventListener('click', () => {
      this._copyText(STATE_META[this.fsm.state].asyncReplyTemplate, '已複製日常對外狀態語');
      this.dom.asyncCardOverlay.classList.add('hidden');
    });
    this.dom.silentNoteChips.forEach((chip) => {
      chip.addEventListener('click', () => {
        this._enqueueColleagueNote(chip.dataset.quickNote, { broadcast: true, fromRemote: false });
      });
    });
    this.dom.btnSendCustomNote.addEventListener('click', () => {
      const val = this.dom.customColleagueNoteInput.value.trim();
      if (!val) return;
      this.dom.customColleagueNoteInput.value = '';
      this._enqueueColleagueNote(`💬 ${val}`, { broadcast: true, fromRemote: false });
    });
    this.dom.btnClearHeldNotes.addEventListener('click', () => {
      this._clearHeldColleagueNotes({ broadcast: true });
    });

    // Dedicated Colleague Guest View (?guest=1) handlers
    const sendFromGuestPage = (rawText) => {
      const clean = Array.from(String(rawText || '').trim())
        .slice(0, 28)
        .join('');
      if (!clean) return;
      this._enqueueColleagueNote(clean, { broadcast: true, fromRemote: true });
      if (this.dom.guestSentFeedback) {
        this.dom.guestSentFeedback.textContent =
          this.fsm.state === STATES.OPEN
            ? `✓ 已送達對方桌面：「${clean}」`
            : `✓ 已 0 dB 靜音收進暫存匣（「${clean}」），絕不響鈴打斷對方，等翻回 ☀ 太陽面時即會顯示！`;
        this.dom.guestSentFeedback.classList.remove('hidden');
      }
    };
    this.dom.guestQuickBtns.forEach((btn) => {
      btn.addEventListener('click', () => sendFromGuestPage(btn.dataset.guestNote));
    });
    this.dom.btnGuestSendCustom.addEventListener('click', () => {
      const val = this.dom.guestCustomNoteInput.value.trim();
      if (!val) return;
      this.dom.guestCustomNoteInput.value = '';
      sendFromGuestPage(`💬 ${val}`);
    });

    // Upgrade 4: Main-Screen Single-Step Anchor Card & Fuzzy Instruction Breakdown Presets
    this.dom.btnAnchorSwitchTab.addEventListener('click', () => {
      this._switchPhoneTab('privacy');
    });
    this.dom.btnCompleteAnchorStep.addEventListener('click', () => {
      this._advanceTaskFlow({ broadcast: true });
    });
    this.dom.taskPresetBtns.forEach((btn) => {
      btn.addEventListener('click', () => {
        const key = btn.dataset.taskPreset;
        const preset = FUZZY_TASK_PRESETS[key];
        if (!preset) return;
        this.activeCardSlot = 0;
        this.taskCards = saveTaskCards(preset.cards);
        this.dom.presetQuotePreview.textContent = preset.quote;
        this.dom.taskPresetBtns.forEach((b) => b.classList.toggle('active', b === btn));
        this._renderTaskCards();
        this._renderStorageInspector();
        this.eyeRenderer.triggerGentleSquish();
        this._showToast('已拆解為 3 張極簡圖示單步卡並同步至卡座');
        this._publishSyncEvent({
          type: 'task_cards',
          task_cards: this.taskCards,
          active_slot: 0,
          highlight_toast: `🪵 已拆解現在進行：「${this.taskCards[0].label_short}」`,
        });
      });
    });

    // Dual-Sided Buffer Card Overlay (FR-14): tap card to flip front/back, tap backdrop or X to close
    this.dom.btnOpenBufferCard.addEventListener('click', () => {
      this._setBufferCardOpen(true, { broadcast: true });
      this._triggerHaptic([20]);
    });
    this.dom.bufferCardFlipWrap.addEventListener('click', (e) => {
      e.stopPropagation();
      this.dom.bufferCardFlipInner.classList.toggle('flipped');
      this._triggerHaptic([12]);
    });
    this.dom.btnCloseBufferOverlay.addEventListener('click', (e) => {
      e.stopPropagation();
      this._setBufferCardOpen(false, { broadcast: true });
    });
    this.dom.bufferCardOverlay.addEventListener('click', () => {
      this._setBufferCardOpen(false, { broadcast: true });
    });

    this.dom.btnOpenPactShortcut.addEventListener('click', () => {
      this._switchPhoneTab('privacy');
      document.getElementById('teamPactPoster').scrollIntoView({ behavior: 'smooth', block: 'center' });
    });

    // Sanctuary Iris Skin Selector
    this.dom.skinRows.forEach((row) => {
      row.addEventListener('click', () => {
        const skin = row.dataset.irisSkin;
        this.prefs = savePreferences({ ...this.prefs, iris_skin: skin });
        this.eyeRenderer.setIrisSkin(skin);
        this.dialEyeRenderer.setIrisSkin(skin);
        this._syncPreferencesInputs();
        this._renderStorageInspector();
        this._showCalmInteraction('已為眼靈換上新虹膜 ✨');
        this._publishSyncEvent({ type: 'preferences', iris_skin: skin });
      });
    });

    // Recharge Presets (5 / 10 / 15 min)
    this.dom.rechargePresetBtns.forEach((btn) => {
      btn.addEventListener('click', () => {
        const mins = Number(btn.dataset.rechargePreset);
        this._setRechargeMinutes(mins);
      });
    });

    this.dom.prefBreathPattern.addEventListener('change', (e) => {
      this.prefs = savePreferences({ ...this.prefs, breath_pattern: e.target.value });
      this.eyeRenderer.setBreathPattern(this.prefs.breath_pattern);
      this._renderStorageInspector();
      this._publishSyncEvent({ type: 'preferences', breath_pattern: this.prefs.breath_pattern });
    });

    // Task Cards Advance, 3-Slot Trade-Off Negotiation & Copy
    this.dom.btnAdvanceTask.addEventListener('click', () => this._advanceTaskFlow({ broadcast: true }));

    this.dom.btnToggleNegotiateBox.addEventListener('click', () => {
      this.dom.insertNegotiateBox.classList.toggle('hidden');
    });

    const swapSlotWithNegotiatedTask = (slotIndex) => {
      const text = this.dom.negotiateTaskInput.value.trim();
      if (!text) return;
      this.taskCards[slotIndex].label_short = text;
      this.taskCards = saveTaskCards(this.taskCards);
      this.activeCardSlot = slotIndex;
      this.dom.insertNegotiateBox.classList.add('hidden');
      this._renderTaskCards();
      this._renderStorageInspector();
      this.eyeRenderer.triggerGentleSquish();
      const toastMsg = `🤝 已共同對齊優先順序：置換至「${SLOT_TITLES[slotIndex]}」（維持 3 槽不超載）`;
      this._showToast(toastMsg);
      this._publishSyncEvent({
        type: 'task_cards',
        task_cards: this.taskCards,
        active_slot: slotIndex,
        highlight_toast: toastMsg,
      });
    };
    this.dom.btnSwapSlot1.addEventListener('click', () => swapSlotWithNegotiatedTask(1));
    this.dom.btnSwapSlot2.addEventListener('click', () => swapSlotWithNegotiatedTask(2));

    this.dom.btnCopyAsyncStatus.addEventListener('click', () => {
      this._copyText(STATE_META[this.fsm.state].asyncReplyTemplate, '已複製日常對外狀態語');
    });

    // Camera Kill-Switch Test Buttons (TC-03)
    this.dom.btnTestFocusCam.addEventListener('click', () => this._handleTestRealCameraInFocus());
    this.dom.btnTestSimCam.addEventListener('click', () => this._handleTestSimulatedCameraInFocus());

    this.dom.prefHaptic.addEventListener('change', (e) => {
      this.prefs = savePreferences({ ...this.prefs, haptic_enabled: e.target.checked });
      this._renderStorageInspector();
    });

    this.dom.prefOptInGaze.addEventListener('change', (e) => {
      const enabled = e.target.checked;
      this.prefs = savePreferences({ ...this.prefs, opt_in_gaze_focus: enabled });
      if (!enabled || STATE_META[this.fsm.state].cameraMustBeOff) {
        this.killCameraHard('偏好關閉自願鏡頭');
      } else if (this.fsm.state === STATES.FOCUS) {
        this._showToast('已開啟自願式端側偵測（純記憶體不落盤）');
      }
      this._renderStorageInspector();
    });

    // Web NFC & Shortcuts
    this.dom.btnStartWebNfc.addEventListener('click', () => this._enableWebNfc());
    this.dom.btnCopyShortcutGuide.addEventListener('click', () => {
      const guide = [
        '【iOS 捷徑 NFC 單向連動步驟】',
        '1. 開啟 iPhone「捷徑」App → 自動化 → 新增 → NFC',
        '2. 掃描胡桃木方塊「雙環面」並命名「深度專注」',
        '3. 動作 1：打開 URL → ' + buildNdefUri(STATES.FOCUS, window.location.href),
        '4. 動作 2：設定「專注模式」為開啟（單向連動，無雲端紀錄）',
        '5. 同理為「弦月面 (?m=recharge&v=1)」與「太陽面 (?m=open&v=1)」建立自動化。',
      ].join('\n');
      this._copyText(guide, '已複製 iOS 捷徑綁定步驟');
    });

    // 1-Click Local Data Wipe (TC-08)
    this.dom.btnWipeLocalData.addEventListener('click', () => {
      this._performLocalWipe({ broadcast: true });
    });

    this.dom.btnPrintTeamPact.addEventListener('click', () => window.print());

    // Console ① True 3D Flippable Square Walnut Cube: click any face or <-> arrow
    const cycleNextBlockState = () => {
      const order = [STATES.OPEN, STATES.FOCUS, STATES.RECHARGE];
      const next = order[(order.indexOf(this.fsm.state) + 1) % order.length];
      this.applyStateTransition(next, { source: 'manual' });
    };
    this.dom.carvedBtns.forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        if (this._cubeJustDragged) return;
        const targetState = btn.dataset.state;
        if (!targetState || targetState === this.fsm.state) {
          cycleNextBlockState();
        } else {
          this.applyStateTransition(targetState, { source: 'manual' });
        }
      });
    });
    this.dom.btnBlockFlipArrow.addEventListener('click', cycleNextBlockState);

    // Console ② Soft-Silicone Stress Pebble: Quick-Squish Rebound, Rub-Kneading & 4s/4s Co-Breathing
    let pebblePointerActive = false;
    let pebbleDownAt = 0;
    let pebbleMinSquishTimer = null;
    let pebbleReboundTimer = null;

    const updatePebbleKneadCoords = (e) => {
      const rect = this.dom.btnStressPebble.getBoundingClientRect();
      if (!rect.width || !rect.height) return;
      const rawX = ((e.clientX - rect.left) / rect.width) * 100;
      const rawY = ((e.clientY - rect.top) / rect.height) * 100;
      const pxPct = Math.max(22, Math.min(78, rawX));
      const pyPct = Math.max(24, Math.min(76, rawY));
      const nx = (pxPct - 50) / 28;
      const ny = (pyPct - 50) / 26;
      const st = this.dom.btnStressPebble.style;
      st.setProperty('--press-x', `${pxPct.toFixed(1)}%`);
      st.setProperty('--press-y', `${pyPct.toFixed(1)}%`);
      st.setProperty('--knead-tx', `${(nx * 3.4).toFixed(1)}px`);
      st.setProperty('--knead-ty', `${(2.4 + ny * 2.2).toFixed(1)}px`);
      st.setProperty('--knead-rot', `${(-1.2 + nx * 3.0).toFixed(2)}deg`);
      st.setProperty('--knead-skew', `${(2.0 - nx * 3.8).toFixed(2)}deg`);
    };

    const triggerOnceDeskRipple = () => {
      const ripples = this.dom.pebbleDeskRipples;
      if (!ripples) return;
      ripples.classList.remove('pulse-once');
      void ripples.offsetWidth;
      ripples.classList.add('pulse-once');
    };

    const finishPebbleRelease = () => {
      this.dom.btnStressPebble.classList.remove('squeezed');
      this.dom.pebbleCastShadow?.classList.remove('squeezed');
      this.dom.pebbleDeskRipples?.classList.remove('holding');
      triggerOnceDeskRipple();

      this.dom.btnStressPebble.classList.remove('rebounding');
      void this.dom.btnStressPebble.offsetWidth;
      this.dom.btnStressPebble.classList.add('rebounding');
      if (pebbleReboundTimer !== null) window.clearTimeout(pebbleReboundTimer);
      pebbleReboundTimer = window.setTimeout(() => {
        this.dom.btnStressPebble.classList.remove('rebounding');
      }, 680);

      this._triggerPhonePebbleReaction(false);
      this._publishSyncEvent({ type: 'pebble_squeeze', holding: false });
    };

    const startPebbleSqueeze = (e) => {
      e.preventDefault();
      if (pebbleMinSquishTimer !== null) {
        window.clearTimeout(pebbleMinSquishTimer);
        pebbleMinSquishTimer = null;
      }
      if (pebbleReboundTimer !== null) {
        window.clearTimeout(pebbleReboundTimer);
        pebbleReboundTimer = null;
      }
      pebblePointerActive = true;
      pebbleDownAt = performance.now();
      this.dom.btnStressPebble.setPointerCapture?.(e.pointerId);
      updatePebbleKneadCoords(e);

      this.dom.btnStressPebble.classList.remove('rebounding');
      this.dom.btnStressPebble.classList.add('squeezed');
      this.dom.pebbleCastShadow?.classList.add('squeezed');
      this.dom.pebbleDeskRipples?.classList.add('holding');
      triggerOnceDeskRipple();

      this._triggerPhonePebbleReaction(true);
      this._publishSyncEvent({ type: 'pebble_squeeze', holding: true });
    };

    const movePebbleKnead = (e) => {
      if (!pebblePointerActive) return;
      updatePebbleKneadCoords(e);
    };

    const endPebbleSqueeze = () => {
      if (!pebblePointerActive) return;
      pebblePointerActive = false;
      const elapsed = performance.now() - pebbleDownAt;
      const minCompressMs = 185;
      if (elapsed < minCompressMs) {
        pebbleMinSquishTimer = window.setTimeout(finishPebbleRelease, minCompressMs - elapsed);
      } else {
        finishPebbleRelease();
      }
    };

    this.dom.btnStressPebble.addEventListener('pointerdown', startPebbleSqueeze);
    this.dom.btnStressPebble.addEventListener('pointermove', movePebbleKnead);
    this.dom.btnStressPebble.addEventListener('pointerup', endPebbleSqueeze);
    this.dom.btnStressPebble.addEventListener('pointercancel', endPebbleSqueeze);

    // Console ② Blank Wordless Buffer Card -> toggles phone full-screen Buffer Card overlay
    this.dom.btnConsoleBufferCard.addEventListener('click', () => {
      const nextOpen = this.dom.bufferCardOverlay.classList.contains('hidden');
      this._setBufferCardOpen(nextOpen, { broadcast: true });
    });

    // Console ③ Oak 3-Slot Pastel Cards & Curved Advance Arrow -> highlights / advances phone workflow cards
    this.dom.pastelCards.forEach((btn) => {
      btn.addEventListener('click', () => {
        const slotIdx = Number(btn.dataset.cardSlot) || 0;
        this.activeCardSlot = slotIdx;
        this._renderTaskCards();
        const card = this.taskCards[slotIdx] || this.taskCards[0];
        const label = card?.label_short || SLOT_TITLES[slotIdx];
        this.eyeRenderer.triggerGentleSquish();
        this._showCalmInteraction(`🪵 ${SLOT_TITLES[slotIdx]}：${label}`);
        this._publishSyncEvent({
          type: 'task_focus',
          slot_index: slotIdx,
          task_cards: this.taskCards,
        });
      });
    });
    this.dom.btnConsoleAdvanceCard.addEventListener('click', () => {
      this._advanceTaskFlow({ broadcast: true });
    });

    window.addEventListener('popstate', () => {
      const urlState = parseNfcPayloadToState(window.location.search);
      if (urlState) {
        this.applyStateTransition(urlState, { source: 'url' });
      }
    });
  }

  /**
   * Port original AbyssGaze HCI gestures onto the Porcelain Orb:
   * - Pointer move across stage -> gaze tracking (yawDeg / pitchDeg)
   * - Drag horizontally across orb -> Petting ([PETTING] golden aura + heart)
   * - Tap center -> Joyful Squish ([JOYFUL])
   * - Tap outer cheek edge -> Startled Poke ([STARTLED])
   */
  _bindEyeGestures() {
    const zone = this.dom.eyeInteractZone;
    const stage = this.dom.eyeStageContainer;

    let pointerDown = false;
    let startX = 0;
    let startY = 0;
    let totalDragX = 0;
    let pettingActivated = false;

    stage.addEventListener('pointermove', (e) => {
      const rect = zone.getBoundingClientRect();
      const cx = rect.left + rect.width / 2;
      const cy = rect.top + rect.height / 2;
      const yaw = ((e.clientX - cx) / 150) * 28;
      const pitch = -((e.clientY - cy) / 150) * 22;
      this.eyeRenderer.setGazeTarget(yaw, pitch);
    });

    stage.addEventListener('pointerleave', () => {
      if (!pointerDown) {
        this.eyeRenderer.setGazeTarget(0, 0);
      }
    });

    zone.addEventListener('pointerdown', (e) => {
      pointerDown = true;
      startX = e.clientX;
      startY = e.clientY;
      totalDragX = 0;
      pettingActivated = false;
      zone.setPointerCapture?.(e.pointerId);
    });

    zone.addEventListener('pointermove', (e) => {
      if (!pointerDown) return;
      const dx = Math.abs(e.clientX - startX);
      totalDragX += Math.abs(e.movementX || 0);
      if ((dx > 18 || totalDragX > 24) && !pettingActivated) {
        pettingActivated = true;
        this.eyeRenderer.setPetting(true);
        this._triggerHaptic([14]);
        if (this.fsm.state === STATES.RECHARGE) {
          this._showCalmInteraction('安靜合眼充能中，輕柔陪伴您 🌙');
        } else {
          this._showCalmInteraction('[PETTING] · 輕輕摸頭，好安心 💛');
          this.dom.moodTagText.textContent = '[PETTING] · 溫柔陪伴中';
        }
      }
    });

    const endGesture = (e) => {
      if (!pointerDown) return;
      pointerDown = false;
      if (pettingActivated) {
        setTimeout(() => {
          this.eyeRenderer.setPetting(false);
          this._updateMoodTagLabel();
        }, 480);
        return;
      }

      // Tap interaction: outer cheek edge -> Poke Startle; center -> Joyful Squish
      const rect = zone.getBoundingClientRect();
      const relX = (e.clientX - (rect.left + rect.width / 2)) / (rect.width / 2);
      const relY = (e.clientY - (rect.top + rect.height / 2)) / (rect.height / 2);
      const dist = Math.hypot(relX, relY);

      if (this.fsm.state !== STATES.RECHARGE && dist > 0.54 && dist < 1.05) {
        this.eyeRenderer.triggerPoke(relX >= 0 ? 1 : -1);
        this._triggerHaptic([16]);
        this.dom.moodTagText.textContent = '[STARTLED] · 輕戳打招呼！';
        this._showCalmInteraction('哎呀！輕輕一點就好～ ✨');
        setTimeout(() => this._updateMoodTagLabel(), 760);
      } else {
        this.eyeRenderer.triggerGentleSquish();
        this._triggerHaptic([18]);
        if (this.fsm.state !== STATES.RECHARGE) {
          this.dom.moodTagText.textContent = '[JOYFUL] · 開心回應！';
          this._showCalmInteraction('眼靈開心地眯起了眼 ✨');
          setTimeout(() => this._updateMoodTagLabel(), 680);
        }
      }
    };

    zone.addEventListener('pointerup', endGesture);
    zone.addEventListener('pointercancel', endGesture);
  }

  /**
   * Port original App.tsx blinkSlideTrack tactile slider:
   * Slide right to enter STATE_RECHARGE (or open Buffer Card if already in Recharge).
   */
  _bindSlideTrack() {
    const track = this.dom.slideToRechargeTrack;
    const knob = this.dom.slideTrackKnob;
    let dragging = false;
    let startX = 0;
    let maxOffset = 194;
    let currentOffset = 0;

    knob.addEventListener('pointerdown', (e) => {
      dragging = true;
      startX = e.clientX;
      maxOffset = Math.max(120, track.clientWidth - knob.clientWidth - 8);
      knob.setPointerCapture?.(e.pointerId);
    });

    knob.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      currentOffset = Math.max(0, Math.min(maxOffset, e.clientX - startX));
      knob.style.transform = `translateX(${currentOffset}px)`;
    });

    const release = () => {
      if (!dragging) return;
      dragging = false;
      const triggered = currentOffset >= maxOffset * 0.72;
      knob.style.transition = 'transform 0.22s ease';
      knob.style.transform = 'translateX(0px)';
      setTimeout(() => {
        knob.style.transition = '';
      }, 240);
      currentOffset = 0;

      if (triggered) {
        this._triggerHaptic([24]);
        if (this.fsm.state === STATES.RECHARGE) {
          this._setBufferCardOpen(true, { broadcast: true });
        } else {
          this.applyStateTransition(STATES.RECHARGE, { source: 'manual' });
        }
      }
    };

    knob.addEventListener('pointerup', release);
    knob.addEventListener('pointercancel', release);
  }

  /**
   * Port original DurationWheelDial.tsx circular drag dial with live center AbyssEye watching finger!
   */
  _bindDurationDial() {
    const box = this.dom.durationDialBox;
    const CENTER = 118;
    let dragging = false;

    const handlePoint = (clientX, clientY) => {
      const rect = box.getBoundingClientRect();
      const x = ((clientX - rect.left) / rect.width) * 236;
      const y = ((clientY - rect.top) / rect.height) * 236;
      const dx = x - CENTER;
      const dy = y - CENTER;
      const dist = Math.hypot(dx, dy);
      if (dist < 28) return;

      const deg = ((Math.atan2(dx, -dy) * 180) / Math.PI + 360) % 360;
      const rad = (deg * Math.PI) / 180;
      this.dialEyeRenderer.setGazeTarget(Math.sin(rad) * 24, -Math.cos(rad) * 20);

      // Snap to clean 5-minute steps (5..120), with 5/10/15 for Recharge
      const rawMins = Math.round((deg / 360) * 120 / 5) * 5;
      const clamped = Math.max(5, Math.min(120, rawMins === 0 ? 120 : rawMins));
      if (clamped !== this.dialMinutes) {
        this.dialMinutes = clamped;
        if (clamped === 5 || clamped === 10 || clamped === 15) {
          this._setRechargeMinutes(clamped);
        } else {
          this._renderDurationDial();
        }
        this._triggerHaptic([8]);
      }
    };

    box.addEventListener('pointerdown', (e) => {
      dragging = true;
      box.setPointerCapture?.(e.pointerId);
      handlePoint(e.clientX, e.clientY);
    });
    box.addEventListener('pointermove', (e) => {
      if (dragging) handlePoint(e.clientX, e.clientY);
    });
    const stopDial = () => {
      dragging = false;
      this.dialEyeRenderer.setGazeTarget(0, 0);
    };
    box.addEventListener('pointerup', stopDial);
    box.addEventListener('pointercancel', stopDial);
  }

  _bindCubeDrag() {
    const arena = this.dom.cubeDragArena;
    const rig = this.dom.cubeCameraRig;
    let dragging = false;
    let captured = false;
    let startX = 0;
    let startY = 0;
    this._cubeJustDragged = false;

    arena.addEventListener('pointerdown', (e) => {
      dragging = true;
      captured = false;
      this._cubeJustDragged = false;
      startX = e.clientX;
      startY = e.clientY;
    });

    arena.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;
      if (Math.hypot(dx, dy) > 7) {
        if (!captured) {
          captured = true;
          this._cubeJustDragged = true;
          rig.classList.add('dragging');
          arena.setPointerCapture?.(e.pointerId);
        }
        const pitch = Math.max(-68, Math.min(24, -27 - dy * 0.42));
        const yaw = 38 + dx * 0.58;
        rig.style.transform = `rotateX(${pitch.toFixed(1)}deg) rotateY(${yaw.toFixed(1)}deg)`;
      }
    });

    const releaseCube = (e) => {
      if (!dragging) return;
      dragging = false;
      rig.classList.remove('dragging');
      rig.style.transform = '';
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;

      if (this._cubeJustDragged) {
        const order = [STATES.OPEN, STATES.FOCUS, STATES.RECHARGE];
        const curIdx = order.indexOf(this.fsm.state);
        const dir = Math.abs(dx) >= Math.abs(dy) ? (dx >= 0 ? 1 : -1) : dy <= 0 ? 1 : -1;
        const nextState = order[(curIdx + dir + order.length) % order.length];
        this.applyStateTransition(nextState, { source: 'manual' });
        setTimeout(() => {
          this._cubeJustDragged = false;
        }, 80);
      }
    };

    arena.addEventListener('pointerup', releaseCube);
    arena.addEventListener('pointercancel', releaseCube);
  }

  _setRechargeMinutes(mins, { broadcast = true } = {}) {
    this.dialMinutes = mins;
    this.prefs = savePreferences({ ...this.prefs, recharge_minutes: mins });
    if (this.fsm.state === STATES.RECHARGE) {
      this._startRechargeCountdown(mins * 60);
    } else {
      this.countdownRemainingSec = mins * 60;
      this._updateBufferCardArc();
    }
    this._syncPreferencesInputs();
    this._renderDurationDial();
    this._renderStorageInspector();
    this._updateSlidePrompt();
    if (broadcast) {
      this._publishSyncEvent({ type: 'preferences', recharge_minutes: mins });
    }
  }

  _renderDurationDial() {
    const svg = this.dom.durationDialSvg;
    const CENTER = 118;
    const R = 100;
    const CIRC = 2 * Math.PI * R;
    const mins = this.dialMinutes;
    const fraction = Math.min(1, Math.max(5 / 120, mins / 120));
    const dashOffset = CIRC * (1 - fraction);
    const knobDeg = (mins / 120) * 360;
    const knobRad = (knobDeg * Math.PI) / 180;
    const knobX = CENTER + R * Math.sin(knobRad);
    const knobY = CENTER - R * Math.cos(knobRad);

    svg.innerHTML = '';
    const defs = svgEl('defs');
    const grad = svgEl('linearGradient', { id: 'qhDialAmberArc', x1: '0%', y1: '0%', x2: '100%', y2: '100%' });
    grad.append(
      svgEl('stop', { offset: '0%', 'stop-color': '#D97706' }),
      svgEl('stop', { offset: '60%', 'stop-color': '#F59E0B' }),
      svgEl('stop', { offset: '100%', 'stop-color': '#EA580C' })
    );
    defs.append(grad);
    svg.append(defs);

    svg.append(svgEl('circle', { cx: CENTER, cy: CENTER, r: 85, fill: '#FAF7F2' }));

    for (let i = 0; i < 48; i++) {
      const a = (i * 7.5 * Math.PI) / 180;
      const isQ = i % 12 === 0;
      const isFive = i % 2 === 0;
      const rOut = 82;
      const rIn = isQ ? 75 : 78;
      svg.append(
        svgEl('line', {
          x1: CENTER + rIn * Math.sin(a),
          y1: CENTER - rIn * Math.cos(a),
          x2: CENTER + rOut * Math.sin(a),
          y2: CENTER - rOut * Math.cos(a),
          stroke: '#2B2623',
          'stroke-opacity': isQ ? 0.65 : isFive ? 0.28 : 0.14,
          'stroke-width': isQ ? 2.2 : 1.2,
        })
      );
    }

    [
      [CENTER, CENTER - 60, '120'],
      [CENTER + 62, CENTER + 4, '30'],
      [CENTER, CENTER + 66, '60'],
      [CENTER - 62, CENTER + 4, '90'],
    ].forEach(([tx, ty, label]) => {
      const t = svgEl('text', {
        x: tx,
        y: ty,
        'text-anchor': 'middle',
        'font-size': '10',
        'font-weight': '700',
        fill: '#78716C',
      });
      t.textContent = label;
      svg.append(t);
    });

    svg.append(
      svgEl('circle', { cx: CENTER, cy: CENTER, r: R, stroke: '#231F1D', 'stroke-width': 28, fill: 'none' }),
      svgEl('circle', {
        cx: CENTER,
        cy: CENTER,
        r: R,
        stroke: 'url(#qhDialAmberArc)',
        'stroke-width': 22,
        'stroke-dasharray': CIRC,
        'stroke-dashoffset': dashOffset,
        'stroke-linecap': 'round',
        fill: 'none',
        transform: `rotate(-90 ${CENTER} ${CENTER})`,
      })
    );

    svg.append(
      svgEl('circle', { cx: CENTER, cy: CENTER - R, r: 10, fill: '#FEF3C7' }),
      svgEl('circle', { cx: knobX, cy: knobY, r: 12, fill: '#FFFFFF', stroke: '#E5DFD3', 'stroke-width': 1.5 }),
      svgEl('circle', { cx: knobX, cy: knobY, r: 4.5, fill: '#B45309' })
    );

    const now = new Date();
    const end = new Date(now.getTime() + mins * 60000);
    const fmt = (d) => `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
    this.dom.dialStartTime.textContent = fmt(now);
    this.dom.dialEndTime.textContent = fmt(end);
    this.dom.dialDayNote.textContent = now.getDate() === end.getDate() ? '今天' : '明天';
    this.dom.dialDurationLabel.textContent =
      mins === 5 || mins === 10 || mins === 15
        ? `${mins} 分鐘（弦月充能預設）`
        : `${mins} 分鐘（專注心流時長）`;
  }

  _switchPhoneTab(tabName, { broadcast = false } = {}) {
    this.activePhoneTab = tabName;
    this.dom.phoneTabs.forEach((t) => t.classList.toggle('active', t.dataset.phoneTab === tabName));
    this.dom.phonePaneCompanion.classList.toggle('hidden', tabName !== 'companion');
    this.dom.phonePaneSanctuary.classList.toggle('hidden', tabName !== 'sanctuary');
    this.dom.phonePanePrivacy.classList.toggle('hidden', tabName !== 'privacy');
    if (tabName === 'privacy') {
      this._renderStorageInspector();
    } else if (tabName === 'sanctuary') {
      this._renderDurationDial();
    }
    if (broadcast) {
      this._publishSyncEvent({ type: 'phone_tab', phone_tab: tabName });
    }
  }

  _updateBufferCardArc() {
    const CIRCUMFERENCE = 414.69;
    const totalSec = Math.max(1, this.prefs.recharge_minutes * 60);
    const remSec =
      this.fsm.state === STATES.RECHARGE ? Math.max(0, this.countdownRemainingSec) : totalSec;
    const fraction = Math.max(0, Math.min(1, remSec / totalSec));
    const offset = CIRCUMFERENCE * (1 - fraction);
    const formatted = formatCountdownMMSS(remSec);
    this.dom.bufferCardArcCircle?.setAttribute('stroke-dashoffset', offset.toFixed(2));
    this.dom.bufferCardMinutesText.textContent = formatted;
    if (this.dom.bufferBackTimerText) {
      this.dom.bufferBackTimerText.textContent = formatted;
    }
  }

  _setBufferCardOpen(isOpen, { broadcast = false } = {}) {
    if (isOpen && this.fsm.state !== STATES.RECHARGE) {
      this.applyStateTransition(STATES.RECHARGE, { source: 'manual', broadcast });
    }
    if (!isOpen) {
      this.dom.bufferCardFlipInner?.classList.remove('flipped');
    }
    this._updateBufferCardArc();
    this.dom.bufferCardOverlay.classList.toggle('hidden', !isOpen);
    this.dom.btnConsoleBufferCard?.classList.toggle('active', Boolean(isOpen));
    if (broadcast) {
      this._publishSyncEvent({
        type: 'buffer_card',
        buffer_card_open: Boolean(isOpen),
        recharge_minutes: this.prefs.recharge_minutes,
      });
    }
  }

  _triggerOakSlotRiffle() {
    const pocket = this.dom.consolePastelCards;
    if (!pocket) return;
    pocket.classList.remove('riffle-pop');
    void pocket.offsetWidth;
    pocket.classList.add('riffle-pop');
    if (this.oakRiffleTimer !== null) window.clearTimeout(this.oakRiffleTimer);
    this.oakRiffleTimer = window.setTimeout(() => {
      pocket.classList.remove('riffle-pop');
    }, 620);
  }

  _advanceTaskFlow({ broadcast = false } = {}) {
    this._triggerOakSlotRiffle();
    const hasRemainingSteps =
      Boolean(this.taskCards[1]?.label_short?.trim()) ||
      Boolean(this.taskCards[2]?.label_short?.trim());

    let toastMsg = '';
    if (hasRemainingSteps) {
      const next = [
        { slot_index: 0, icon: this.taskCards[1].icon, label_short: this.taskCards[1].label_short },
        { slot_index: 1, icon: this.taskCards[2].icon, label_short: this.taskCards[2].label_short },
        { slot_index: 2, icon: 'node', label_short: '' },
      ];
      this.taskCards = saveTaskCards(next);
      const firstLabel = this.taskCards[0].label_short || SLOT_TITLES[0];
      toastMsg = `已推進至「現在進行：${firstLabel}」`;
      this._showCalmInteraction(`🪵 現在進行：「${firstLabel}」`);
    } else {
      // All 3 steps completed! Celebrate & cycle cleanly to next preset so cards NEVER stay blank on stage!
      const presetKeys = Object.keys(FUZZY_TASK_PRESETS);
      this.currentPresetIdx = (this.currentPresetIdx + 1) % presetKeys.length;
      const nextPreset = FUZZY_TASK_PRESETS[presetKeys[this.currentPresetIdx]];
      this.taskCards = saveTaskCards(nextPreset ? nextPreset.cards : createDefaultTaskCards());
      if (nextPreset && this.dom.presetQuotePreview) {
        this.dom.presetQuotePreview.textContent = nextPreset.quote;
      }
      toastMsg = `✨ 3 步已全數完成！已載入下一組錨點：「${this.taskCards[0].label_short}」`;
      this._showCalmInteraction('✨ 太棒了！3 步全數完成 · 已換上下一組單步卡');
    }

    this.activeCardSlot = 0;
    this._renderTaskCards();
    this._renderStorageInspector();
    this.eyeRenderer.triggerGentleSquish();
    this._showToast(toastMsg);
    if (broadcast) {
      this._publishSyncEvent({
        type: 'task_cards',
        task_cards: this.taskCards,
        active_slot: 0,
        highlight_toast: toastMsg,
      });
    }
  }

  _triggerPhonePebbleReaction(holding) {
    if (this.pebbleReleaseTimerId !== null) {
      window.clearTimeout(this.pebbleReleaseTimerId);
      this.pebbleReleaseTimerId = null;
    }
    if (this.pebbleBreathIntervalId !== null) {
      window.clearInterval(this.pebbleBreathIntervalId);
      this.pebbleBreathIntervalId = null;
    }

    if (holding) {
      this.pebbleHoldStartMs = Date.now();
      this.pebbleLastPhase = null;
      this.pebbleLastInhaleSec = -1;
      this.dom.pebbleRippleRing.classList.add('active');
      this.dom.iosBreathEdgeGlow?.classList.add('active');
      this.eyeRenderer.setPetting(true);
      if (this.calmMsgTimerId !== null) {
        window.clearTimeout(this.calmMsgTimerId);
        this.calmMsgTimerId = null;
      }

      const tickPebbleBreath = () => {
        const elapsed = Date.now() - (this.pebbleHoldStartMs || Date.now());
        const cycle = evaluateBreathCycle(elapsed, '4-4');
        if (cycle.phase === 'inhale') {
          const secIdx = Math.min(3, Math.floor(cycle.progress * 4));
          if (cycle.phase !== this.pebbleLastPhase || secIdx !== this.pebbleLastInhaleSec) {
            this.pebbleLastPhase = 'inhale';
            this.pebbleLastInhaleSec = secIdx;
            // Eyes-closed 4-beat ascending micro-pulse pacing (12 -> 16 -> 20 -> 24ms)
            this._triggerHaptic([12 + secIdx * 4]);
          }
        } else if (cycle.phase !== this.pebbleLastPhase) {
          this.pebbleLastPhase = 'exhale';
          this.pebbleLastInhaleSec = -1;
          // Single soft release pulse, then 4s of calm stillness
          this._triggerHaptic([10]);
        }
        this.dom.calmInteractionPill.textContent =
          cycle.phase === 'inhale'
            ? '🫧 閉眼跟著微震動慢吸 4 秒… (0 dB)'
            : '🫧 慢慢吐氣放鬆肩膀 4 秒… (0 dB)';
        this.dom.calmInteractionPill.classList.remove('hidden');
      };

      tickPebbleBreath();
      this.pebbleBreathIntervalId = window.setInterval(tickPebbleBreath, 220);

      if (this.fsm.state !== STATES.RECHARGE) {
        this.dom.moodTagText.textContent = '[ANCHOR] · 減壓石慢呼吸同調中';
      }
    } else {
      const heldMs = this.pebbleHoldStartMs ? Date.now() - this.pebbleHoldStartMs : 0;
      this.pebbleHoldStartMs = null;
      this.pebbleLastPhase = null;
      this.pebbleLastInhaleSec = -1;
      if (heldMs >= 3500) {
        this.eyeRenderer.triggerGentleSquish();
        this._showCalmInteraction('✨ 觸覺呼吸定錨完成 · 焦慮節奏已平穩');
      } else {
        this._showCalmInteraction('🫧 矽膠減壓石無聲觸覺安定（0 dB）');
      }
      this.pebbleReleaseTimerId = window.setTimeout(() => {
        this.dom.pebbleRippleRing.classList.remove('active');
        this.dom.iosBreathEdgeGlow?.classList.remove('active');
        this.eyeRenderer.setPetting(false);
        this._updateMoodTagLabel();
      }, 700);
    }
  }

  _performLocalWipe({ broadcast = false } = {}) {
    const t0 = performance.now();
    const fresh = clearAllLocalData();
    this.prefs = fresh.preferences;
    this.taskCards = fresh.taskCards;
    this.heldColleagueNotes = [];
    this.dialMinutes = this.prefs.recharge_minutes;
    this.killCameraHard('一鍵清零強制斷開鏡頭');
    this._applyOledTheme(this.prefs.oled_standby);
    this._setBufferCardOpen(false, { broadcast: false });
    this._renderHeldMessagesState();
    this.eyeRenderer.setBreathPattern(this.prefs.breath_pattern);
    this.eyeRenderer.setIrisSkin(this.prefs.iris_skin);
    this.dialEyeRenderer.setIrisSkin(this.prefs.iris_skin);
    this._syncPreferencesInputs();
    this._renderDurationDial();
    this._renderTaskCards();
    this._renderStorageInspector();
    const dt = (performance.now() - t0).toFixed(2);
    this._showToast(`已於 ${dt} ms 清空全部本機資料並恢復預設`);
    if (broadcast) {
      this._publishSyncEvent({ type: 'wipe_local_data' });
    }
  }

  applyStateTransition(targetState, { source = 'manual', broadcast = true } = {}) {
    const res = this.fsm.transition(targetState, { source, nowMs: Date.now() });

    if (res.hapticPulse) {
      this._triggerHaptic(res.changed ? [26] : [12]);
    }

    if (!res.changed) {
      if (res.ignoredReason === 'DEBOUNCE_WINDOW') {
        this._showToast('NFC 1.5s 防抖保護中（維持原態，不重置倒數）');
      } else if (res.ignoredReason === 'SAME_STATE') {
        this._showToast(`已在「${STATE_META[this.fsm.state].title}」（倒數與狀態不重置）`);
      }
      return res;
    }

    this._applyStateVisuals(res.state, { resetBreathTimer: true });

    if (STATE_META[res.state].cameraMustBeOff) {
      this.killCameraHard(`切換至${STATE_META[res.state].physicalLabel}`);
    } else if (res.state === STATES.FOCUS) {
      this._updateHardwareBadge();
    }

    if (!this.dom.appShell.classList.contains('console-mode')) {
      try {
        const nextUrl = `${window.location.pathname}?m=${STATE_META[res.state].modeParam}&v=1`;
        window.history.replaceState(null, '', nextUrl);
      } catch {
        // Ignore in restricted history contexts
      }
    }

    if (broadcast) {
      this._publishSyncEvent({
        type: 'state_transition',
        state: res.state,
        source,
      });
    }

    return res;
  }

  _updateMoodTagLabel() {
    const meta = STATE_META[this.fsm.state];
    const tagCode =
      this.fsm.state === STATES.OPEN
        ? '[IDLE · OPEN]'
        : this.fsm.state === STATES.FOCUS
        ? '[GUARD · FOCUS]'
        : '[RESTING · RECHARGE]';
    this.dom.moodTagText.textContent = `${tagCode} · ${meta.title}`;
  }

  _updateSlidePrompt() {
    this.dom.slideTrackPrompt.textContent =
      this.fsm.state === STATES.RECHARGE
        ? '右滑展開無字緩衝卡 ›'
        : `右滑啟動弦月充能 ${this.prefs.recharge_minutes}m ›`;
  }

  _applyStateVisuals(stateId, { resetBreathTimer = false } = {}) {
    const meta = STATE_META[stateId];
    document.documentElement.style.setProperty('--accent-current', meta.physicalHex);

    this._updateMoodTagLabel();
    this._updateSlidePrompt();
    this.dom.stateSubtitleText.textContent = meta.subtitle;

    this.eyeRenderer.setState(stateId, { resetBreathTimer });
    this.dialEyeRenderer.setState(stateId, { resetBreathTimer });

    if (stateId === STATES.RECHARGE) {
      this.dom.rechargeTelemetry.classList.remove('hidden');
      this._startRechargeCountdown(this.prefs.recharge_minutes * 60);
    } else {
      this.dom.rechargeTelemetry.classList.add('hidden');
      this._stopRechargeCountdown();
      this.dom.phoneViewport.classList.remove('completion-pulse');
      this.eyeRenderer.setRingProgress(stateId === STATES.FOCUS ? 0.65 : 0.25);
    }

    this.dom.planBDots.forEach((dot) => {
      dot.classList.toggle('active', dot.dataset.mode === meta.modeParam);
    });

    // Upgrade 1: Update 3-meter Hallway Beacon (Protective Ambiguity everyday language)
    this.dom.hallwayBeaconBar.classList.remove('state-open', 'state-focus', 'state-recharge');
    this.dom.hallwayBeaconBar.classList.add(`state-${meta.modeParam}`);
    this.dom.hallwayBeaconGlyph.textContent = STATE_GLYPHS[stateId];
    const beaconHeadline =
      stateId === STATES.OPEN
        ? '開放交流・歡迎討論'
        : stateId === STATES.FOCUS
        ? '專注進行中・請留訊息'
        : `暫離片刻・約 ${this.prefs.recharge_minutes}m 後回`;
    this.dom.hallwayBeaconTitle.textContent = beaconHeadline;
    this.dom.asyncCardBadge.textContent = `${STATE_GLYPHS[stateId]} ${meta.title}`;
    this.dom.asyncCardMessage.textContent = meta.asyncReplyTemplate;

    if (this.dom.guestLiveStateBadge && this.dom.guestLiveStateDesc) {
      this.dom.guestLiveStateBadge.classList.remove('state-open', 'state-focus', 'state-recharge');
      this.dom.guestLiveStateBadge.classList.add(`state-${meta.modeParam}`);
      this.dom.guestLiveStateBadge.textContent = `${STATE_GLYPHS[stateId]} ${beaconHeadline}`;
      this.dom.guestLiveStateDesc.textContent =
        stateId === STATES.OPEN
          ? '對方目前在座位且處於開放交流時段，歡迎直接過去口頭討論，或留一張小紙條！'
          : `${meta.asyncReplyTemplate} ── 您可在下方投遞 0 dB 靜音小紙條，等對方翻回 ☀ 太陽面時才會顯示。`;
    }

    if (stateId === STATES.OPEN && this.heldColleagueNotes.length > 0) {
      this.eyeRenderer.triggerGentleSquish();
      this._showCalmInteraction(`☀ 歡迎回來 · 收到 ${this.heldColleagueNotes.length} 則不打擾留話`);
    }
    this._renderHeldMessagesState();

    this.dom.walnutBlock.classList.remove('state-open', 'state-focus', 'state-recharge');
    this.dom.walnutBlock.classList.add(`state-${meta.modeParam}`);
    const targetMod = stateId === STATES.OPEN ? 0 : stateId === STATES.FOCUS ? -120 : -240;
    const deltaDeg = ((((targetMod - this.cubeSpinDeg) % 360) + 540) % 360) - 180;
    this.cubeSpinDeg += deltaDeg;
    this.dom.walnutBlock.style.setProperty('--cube-spin-deg', `${this.cubeSpinDeg}deg`);
    this.dom.carvedBtns.forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.state === stateId);
    });

    const underGlowColor =
      stateId === STATES.OPEN
        ? 'rgba(94, 130, 109, 0.45)'
        : stateId === STATES.FOCUS
        ? 'rgba(217, 119, 6, 0.56)'
        : 'rgba(96, 165, 250, 0.48)';
    document.documentElement.style.setProperty('--under-glow', underGlowColor);

    this.dom.asyncTemplatePreview.textContent = `預設訊息：「${meta.asyncReplyTemplate}」`;
    this._updateHardwareBadge();
  }

  _startRechargeCountdown(seconds) {
    this._stopRechargeCountdown();
    this.countdownRemainingSec = Math.max(0, Math.floor(seconds));
    this.dom.rechargeTimerDisplay.textContent = formatCountdownMMSS(this.countdownRemainingSec);
    this._updateBufferCardArc();
    this.dom.phoneViewport.classList.remove('completion-pulse');

    this.countdownTimerId = window.setInterval(() => {
      if (this.countdownRemainingSec > 0) {
        this.countdownRemainingSec -= 1;
        this.dom.rechargeTimerDisplay.textContent = formatCountdownMMSS(this.countdownRemainingSec);
        this._updateBufferCardArc();
        if (this.countdownRemainingSec === 0) {
          this._onRechargeCountdownZero();
        }
      }
    }, 1000);
  }

  _stopRechargeCountdown() {
    if (this.countdownTimerId !== null) {
      window.clearInterval(this.countdownTimerId);
      this.countdownTimerId = null;
    }
  }

  _onRechargeCountdownZero() {
    this._stopRechargeCountdown();
    this.dom.phoneViewport.classList.remove('completion-pulse');
    void this.dom.phoneViewport.offsetWidth;
    this.dom.phoneViewport.classList.add('completion-pulse');
    this.eyeRenderer.triggerCompletionPulse();
    this._triggerHaptic([80, 110, 80]);
    this.dom.breathCueBadge.textContent = '微光提醒：時間已到・準備好再翻回太陽面即可 ✨';
  }

  _enqueueColleagueNote(rawText, { broadcast = true, fromRemote = false } = {}) {
    const cleanText = Array.from(String(rawText || '').trim())
      .slice(0, 28)
      .join('');
    if (!cleanText) return;

    this.heldColleagueNotes = [...this.heldColleagueNotes.slice(-4), cleanText];
    this.dom.asyncCardOverlay?.classList.add('hidden');
    this._renderHeldMessagesState();

    if (this.fsm.state === STATES.OPEN) {
      this.eyeRenderer.triggerGentleSquish();
      this._showCalmInteraction(`👋 收到同事小紙條：「${cleanText}」`);
    } else if (!fromRemote) {
      // Confirm quietly to the colleague tapping the desk stand, without vibrating or popping on remote user
      this._showToast('✓ 已靜音收進暫存匣（等翻回 ☀ 太陽面才顯示，不打斷當下狀態）');
    }

    if (broadcast) {
      this._publishSyncEvent({
        type: 'colleague_note',
        note_text: cleanText,
      });
    }
  }

  _clearHeldColleagueNotes({ broadcast = true } = {}) {
    this.heldColleagueNotes = [];
    this._renderHeldMessagesState();
    if (broadcast) {
      this._publishSyncEvent({ type: 'clear_colleague_notes' });
    }
  }

  _renderHeldMessagesState() {
    const count = this.heldColleagueNotes.length;
    if (this.dom.beaconAsyncBtnLabel) {
      this.dom.beaconAsyncBtnLabel.textContent =
        this.fsm.state !== STATES.OPEN && count > 0 ? `📩 ${count} 則暫存` : '👋 留話卡';
    }
    if (!this.dom.heldMessagesTray || !this.dom.heldMessagesList) return;

    if (this.fsm.state === STATES.OPEN && count > 0) {
      this.dom.heldTrayTitle.textContent = `☀ 歡迎回來 · 專注／暫離期間有 ${count} 則不打擾留話`;
      this.dom.heldMessagesList.innerHTML = '';
      this.heldColleagueNotes.forEach((note) => {
        const div = document.createElement('div');
        div.textContent = `• ${note}`;
        this.dom.heldMessagesList.append(div);
      });
      this.dom.heldMessagesTray.classList.remove('hidden');
    } else {
      this.dom.heldMessagesTray.classList.add('hidden');
    }
  }

  killCameraHard(reason = '安全護欄觸發') {
    const t0 = performance.now();
    let stoppedCount = 0;

    if (this.activeMediaStream) {
      for (const track of this.activeMediaStream.getTracks()) {
        track.stop();
        stoppedCount += 1;
      }
      this.activeMediaStream = null;
    }

    if (this.dom.localCamVideo.srcObject) {
      this.dom.localCamVideo.srcObject = null;
    }

    if (this.simulatedCamActive) {
      this.simulatedCamActive = false;
      stoppedCount += 1;
    }

    this.dom.localCamPip.classList.add('hidden');
    this.lastKillLatencyMs = Math.max(0.1, Number((performance.now() - t0).toFixed(2)));
    this._updateHardwareBadge();

    if (stoppedCount > 0) {
      this._showToast(`${reason}：已於 ${this.lastKillLatencyMs} ms 硬體斷開相機`);
    }
    return this.lastKillLatencyMs;
  }

  async _handleTestRealCameraInFocus() {
    if (this.fsm.state !== STATES.FOCUS) {
      this.applyStateTransition(STATES.FOCUS, { source: 'manual' });
    }
    this.prefs = savePreferences({ ...this.prefs, opt_in_gaze_focus: true });
    this._syncPreferencesInputs();

    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
      this._handleTestSimulatedCameraInFocus();
      return;
    }

    try {
      const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'user' }, audio: false });
      if (STATE_META[this.fsm.state].cameraMustBeOff) {
        stream.getTracks().forEach((t) => t.stop());
        return;
      }
      this.activeMediaStream = stream;
      this.dom.localCamVideo.srcObject = stream;
      this.dom.localCamPip.classList.remove('hidden');
      this._updateHardwareBadge();
      this._showToast('已開啟端側鏡頭：翻到「弦月面」即 ≤100ms 熄滅相機綠點');
    } catch {
      this._showToast('未取得真實攝影機權限，請改按「模擬串流測試 TC-03」');
    }
  }

  _handleTestSimulatedCameraInFocus() {
    if (this.fsm.state !== STATES.FOCUS) {
      this.applyStateTransition(STATES.FOCUS, { source: 'manual' });
    }
    this.prefs = savePreferences({ ...this.prefs, opt_in_gaze_focus: true });
    this._syncPreferencesInputs();
    this.simulatedCamActive = true;
    this.dom.localCamPip.classList.remove('hidden');
    this._updateHardwareBadge();
    this._showToast('模擬鏡頭串流已啟動：翻至「弦月面」或「太陽面」立即 ≤100ms 切斷');
  }

  _updateHardwareBadge() {
    const state = this.fsm.state;
    const activeTracks = this.activeMediaStream ? this.activeMediaStream.getTracks().length : 0;
    const camLive = activeTracks > 0 || this.simulatedCamActive;

    if (STATE_META[state].cameraMustBeOff) {
      this.dom.islandLabelText.textContent =
        state === STATES.RECHARGE ? '[RECHARGE] · 弦月充能｜鏡頭已硬體斷開' : '[OPEN] · 歡迎交流｜鏡頭已硬體斷開';
      this.dom.islandScoreBadge.textContent = '0 dB';
    } else if (camLive) {
      this.dom.islandLabelText.textContent = '[FOCUS] · 專注守望｜端側鏡頭測試中';
      this.dom.islandScoreBadge.textContent = 'LOCAL';
    } else {
      this.dom.islandLabelText.textContent = '[FOCUS] · 深度專注｜Focus 單向連動';
      this.dom.islandScoreBadge.textContent = '0 CAM';
    }

    this.dom.camGuardStatusValue.textContent = camLive
      ? `端側自願開啟中（${activeTracks > 0 ? `${activeTracks} active track` : '模擬串流'}）`
      : '已斷開（0 active tracks）';
    this.dom.camKillLatencyValue.textContent = `${this.lastKillLatencyMs} ms (門檻 ≤100ms)`;
  }

  _renderTaskCards() {
    this._renderPhoneTaskList();
    this._renderOakStandPreview();
    this._renderCompanionAnchorCard();
  }

  _renderCompanionAnchorCard() {
    const slotIdx = Math.max(0, Math.min(2, Number(this.activeCardSlot) || 0));
    const card = this.taskCards[slotIdx] || this.taskCards[0];
    if (!card || !this.dom.companionAnchorCard) return;
    const iconKey = CARD_ICONS.includes(card.icon) ? card.icon : 'circle';
    this.dom.companionAnchorCard.classList.remove(
      'pastel-theme-circle',
      'pastel-theme-triangle',
      'pastel-theme-node'
    );
    this.dom.companionAnchorCard.classList.add(`pastel-theme-${iconKey}`);
    this.dom.anchorCardArt.innerHTML = PASTEL_CARD_SVGS[iconKey] || PASTEL_CARD_SVGS.circle;
    this.dom.anchorCardSlotTag.textContent = `${SLOT_TITLES[slotIdx]} · ${slotIdx + 1}/3`;
    this.dom.anchorCardLabel.textContent = card.label_short || '（點擊拆解或填入單一步驟）';
  }

  _renderPhoneTaskList() {
    this.dom.drawerTaskList.innerHTML = '';
    this.taskCards.forEach((card, idx) => {
      const row = document.createElement('div');
      row.className = 'task-slot-row';
      if (idx === this.activeCardSlot) {
        row.classList.add('active-slot');
      }

      const iconKey = CARD_ICONS.includes(card.icon) ? card.icon : 'circle';
      const iconBtn = document.createElement('button');
      iconBtn.type = 'button';
      iconBtn.className = `icon-cycle-btn pastel-btn-${iconKey}`;
      iconBtn.title = '切換粉彩小卡圖樣';
      iconBtn.innerHTML = PASTEL_CARD_SVGS[iconKey] || PASTEL_CARD_SVGS.circle;
      iconBtn.addEventListener('click', () => {
        const nextIdx = (CARD_ICONS.indexOf(card.icon) + 1) % CARD_ICONS.length;
        this.taskCards[idx].icon = CARD_ICONS[nextIdx];
        this.taskCards = saveTaskCards(this.taskCards);
        this._renderTaskCards();
        this._renderStorageInspector();
        this._publishSyncEvent({ type: 'task_cards', task_cards: this.taskCards });
      });

      const rightCol = document.createElement('div');
      const slotLabel = document.createElement('span');
      slotLabel.className = 'task-slot-badge';
      slotLabel.textContent = `${idx + 1}. ${SLOT_TITLES[idx]}`;

      const input = document.createElement('input');
      input.type = 'text';
      input.className = 'task-input';
      input.maxLength = MAX_TASK_LABEL_LEN;
      input.placeholder = '輸入簡短步驟（上限 24 字）';
      input.value = card.label_short;

      const counter = document.createElement('div');
      counter.className = 'char-counter mono';
      counter.textContent = `${Array.from(card.label_short).length}/${MAX_TASK_LABEL_LEN}`;

      input.addEventListener('input', (e) => {
        this.taskCards[idx].label_short = e.target.value;
        this.taskCards = saveTaskCards(this.taskCards);
        counter.textContent = `${Array.from(this.taskCards[idx].label_short).length}/${MAX_TASK_LABEL_LEN}`;
        this._renderOakStandPreview();
        this._renderCompanionAnchorCard();
        this._renderStorageInspector();
        this._publishSyncEvent({ type: 'task_cards', task_cards: this.taskCards });
      });

      rightCol.append(slotLabel, input, counter);
      row.append(iconBtn, rightCol);
      this.dom.drawerTaskList.append(row);
    });
  }

  _renderOakStandPreview() {
    this.dom.pastelCards.forEach((btn) => {
      const slotIdx = Number(btn.dataset.cardSlot) || 0;
      btn.classList.toggle('active', slotIdx === this.activeCardSlot);
      const card = this.taskCards[slotIdx];
      if (card) {
        const label = card.label_short || SLOT_TITLES[slotIdx];
        const text = `③ ${SLOT_TITLES[slotIdx]}：${label}`;
        btn.title = text;
        const titleEl = btn.querySelector('title');
        if (titleEl) {
          titleEl.textContent = text;
        }
      }
    });
  }

  _renderStandGuestQr() {
    if (!this.dom.standQrSvgWrap || !this.dom.standQrUrlText) return;
    const baseOrigin = this.serverLanOrigin || window.location.origin;
    const guestUrl = `${baseOrigin}${window.location.pathname}?guest=1`;
    this.dom.standQrUrlText.textContent = guestUrl;
    try {
      this.dom.standQrSvgWrap.innerHTML = renderQrSvgMarkup(guestUrl);
    } catch {
      this.dom.standQrSvgWrap.textContent = 'QR';
    }
  }

  _syncPreferencesInputs() {
    this.dom.prefBreathPattern.value = this.prefs.breath_pattern;
    this.dom.prefHaptic.checked = Boolean(this.prefs.haptic_enabled);
    this.dom.prefOptInGaze.checked = Boolean(this.prefs.opt_in_gaze_focus);
    this._updateBufferCardArc();

    this.dom.rechargePresetBtns.forEach((btn) => {
      btn.classList.toggle('active', Number(btn.dataset.rechargePreset) === this.prefs.recharge_minutes);
    });
    this.dom.skinRows.forEach((row) => {
      row.classList.toggle('active', row.dataset.irisSkin === this.prefs.iris_skin);
    });
  }

  _renderNfcUris() {
    const baseHref = `${window.location.origin}${window.location.pathname}`;
    this.dom.nfcUriList.textContent = [
      `☀ 太陽面 (Open):     ${buildNdefUri(STATES.OPEN, baseHref)}`,
      `◎ 雙環面 (Focus):    ${buildNdefUri(STATES.FOCUS, baseHref)}`,
      `🌙 弦月面 (Recharge): ${buildNdefUri(STATES.RECHARGE, baseHref)}`,
    ].join('\n');
  }

  _renderStorageInspector() {
    const raw = inspectRawLocalStorage();
    this.dom.localStorageInspector.textContent = JSON.stringify(raw, null, 2);
  }

  _connectLanSync() {
    if (!window.location.protocol.startsWith('http') || !('EventSource' in window)) {
      this.dom.lanSyncStatusValue.textContent = '純離線模式（未啟用區網同步）';
      this.dom.consoleSyncDot?.classList.add('offline');
      return;
    }
    try {
      const es = new window.EventSource('./api/demo-sync/stream');
      this.syncEventSource = es;

      es.onopen = () => {
        this.dom.lanSyncStatusValue.textContent = '已連線（Wi-Fi 電腦↔手機即時連動）';
        this.dom.consoleSyncDot?.classList.remove('offline');
      };

      es.onmessage = (event) => {
        try {
          const data = JSON.parse(event.data);
          this._applyRemoteSyncEvent(data);
        } catch {
          // Ignore malformed keepalive/data
        }
      };

      es.onerror = () => {
        this.dom.lanSyncStatusValue.textContent = '重連中 / 離線獨立模式';
        this.dom.consoleSyncDot?.classList.add('offline');
      };
    } catch {
      this.dom.lanSyncStatusValue.textContent = '純離線模式';
      this.dom.consoleSyncDot?.classList.add('offline');
    }
  }

  async _publishSyncEvent(payload) {
    if (!window.location.protocol.startsWith('http')) return;
    try {
      await fetch('./api/demo-sync/event', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          sender_id: this.clientId,
          ...payload,
        }),
      });
    } catch {
      // Safe offline fallback: never block local UI
    }
  }

  _applyRemoteSyncEvent(evt) {
    if (!evt || typeof evt !== 'object') return;
    if (evt.sender_id && evt.sender_id === this.clientId) return;

    if (evt.type === 'snapshot') {
      this.dom.consoleSyncDot?.classList.remove('offline');
      if (evt.lan_ip && evt.port) {
        this.serverLanOrigin = `http://${evt.lan_ip}:${evt.port}`;
        this._renderStandGuestQr();
      }
      if (typeof evt.clients === 'number') {
        this.dom.lanSyncStatusValue.textContent = `已連線（同網段 ${evt.clients} 台裝置同步中）`;
      }
      if (Array.isArray(evt.held_notes)) {
        this.heldColleagueNotes = evt.held_notes.slice(-5);
        this._renderHeldMessagesState();
      }
      if (!evt.seq || evt.seq === 0) return;
      if (evt.state && evt.state !== this.fsm.state && !parseNfcPayloadToState(window.location.search)) {
        this.applyStateTransition(evt.state, { source: 'manual', broadcast: false });
      }
      if (typeof evt.buffer_card_open === 'boolean') {
        this._setBufferCardOpen(evt.buffer_card_open, { broadcast: false });
      }
      if (typeof evt.active_slot === 'number') {
        this.activeCardSlot = evt.active_slot;
      }
      if (Array.isArray(evt.task_cards)) {
        this.taskCards = saveTaskCards(evt.task_cards);
        this._renderTaskCards();
      } else if (typeof evt.active_slot === 'number') {
        this._renderTaskCards();
      }
      return;
    }

    if (evt.type === 'state_transition' && evt.state) {
      this.applyStateTransition(evt.state, { source: evt.source || 'nfc', broadcast: false });
      return;
    }

    if (evt.type === 'buffer_card') {
      if (typeof evt.recharge_minutes === 'number') {
        this._setRechargeMinutes(evt.recharge_minutes, { broadcast: false });
      }
      this._setBufferCardOpen(Boolean(evt.buffer_card_open), { broadcast: false });
      return;
    }

    if (evt.type === 'task_focus') {
      const slotIdx = typeof evt.slot_index === 'number' ? evt.slot_index : 0;
      this.activeCardSlot = slotIdx;
      if (Array.isArray(evt.task_cards)) {
        this.taskCards = saveTaskCards(evt.task_cards);
      }
      this._renderTaskCards();
      this._renderStorageInspector();
      const label = this.taskCards[slotIdx]?.label_short || SLOT_TITLES[slotIdx];
      this.eyeRenderer.triggerGentleSquish();
      this._showCalmInteraction(`🪵 ${SLOT_TITLES[slotIdx]}：${label}`);
      if (this.activePhoneTab !== 'companion') {
        this._showToast(`🪵 切換任務卡：${SLOT_TITLES[slotIdx]}（${label}）`);
      }
      return;
    }

    if (evt.type === 'task_cards' && Array.isArray(evt.task_cards)) {
      if (typeof evt.active_slot === 'number') {
        this.activeCardSlot = evt.active_slot;
      }
      this.taskCards = saveTaskCards(evt.task_cards);
      this._renderTaskCards();
      this._renderStorageInspector();
      this.eyeRenderer.triggerGentleSquish();
      const curTitle = this.taskCards[0]?.label_short || SLOT_TITLES[0];
      this._showCalmInteraction(`🪵 現在進行：「${curTitle}」`);
      if (evt.highlight_toast || this.activePhoneTab !== 'companion') {
        this._showToast(evt.highlight_toast || `🪵 已推進現在進行：「${curTitle}」`);
      }
      return;
    }

    if (evt.type === 'phone_tab' && evt.phone_tab) {
      this._switchPhoneTab(evt.phone_tab, { broadcast: false });
      return;
    }

    if (evt.type === 'pebble_squeeze') {
      this._triggerPhonePebbleReaction(Boolean(evt.holding));
      return;
    }

    if (evt.type === 'preferences') {
      if (typeof evt.recharge_minutes === 'number') {
        this._setRechargeMinutes(evt.recharge_minutes, { broadcast: false });
      }
      if (evt.breath_pattern) {
        this.prefs = savePreferences({ ...this.prefs, breath_pattern: evt.breath_pattern });
        this.eyeRenderer.setBreathPattern(this.prefs.breath_pattern);
        this._syncPreferencesInputs();
      }
      if (evt.iris_skin) {
        this.prefs = savePreferences({ ...this.prefs, iris_skin: evt.iris_skin });
        this.eyeRenderer.setIrisSkin(evt.iris_skin);
        this.dialEyeRenderer.setIrisSkin(evt.iris_skin);
        this._syncPreferencesInputs();
      }
      if (typeof evt.oled_standby === 'boolean') {
        this.prefs = savePreferences({ ...this.prefs, oled_standby: evt.oled_standby });
        this._applyOledTheme(evt.oled_standby);
      }
      this._renderStorageInspector();
      return;
    }

    if (evt.type === 'fast_countdown_demo') {
      if (this.fsm.state !== STATES.RECHARGE) {
        this.applyStateTransition(STATES.RECHARGE, { source: 'manual', broadcast: false });
      }
      this._startRechargeCountdown(5);
      this._showToast('已同步 5 秒歸零模擬 (0 dB)');
      return;
    }

    if (evt.type === 'debounce_toast' && evt.message) {
      this._showToast(evt.message);
      return;
    }

    if (evt.type === 'colleague_note' && evt.note_text) {
      this._enqueueColleagueNote(evt.note_text, { broadcast: false, fromRemote: true });
      return;
    }

    if (evt.type === 'clear_colleague_notes') {
      this._clearHeldColleagueNotes({ broadcast: false });
      return;
    }

    if (evt.type === 'wipe_local_data') {
      this._performLocalWipe({ broadcast: false });
    }
  }

  async _enableWebNfc() {
    if (!('NDEFReader' in window)) {
      this._showToast('此瀏覽器不支援 Web NFC（iPhone 請改用「捷徑 NFC 自動化」）');
      return;
    }
    try {
      this.nfcReader = new window.NDEFReader();
      await this.nfcReader.scan();
      this._showToast('Web NFC 已待命：請輕觸三態胡桃木方塊');
      this.nfcReader.addEventListener('reading', ({ message }) => {
        const decoder = new TextDecoder();
        for (const record of message.records) {
          if (record.recordType === 'url' || record.recordType === 'text') {
            const payload = decoder.decode(record.data);
            const target = parseNfcPayloadToState(payload);
            if (target) {
              this.applyStateTransition(target, { source: 'nfc' });
              break;
            }
          }
        }
      });
    } catch {
      this._showToast('Web NFC 啟動失敗或未授權');
    }
  }

  async _registerServiceWorker() {
    if (!('serviceWorker' in navigator)) {
      this.dom.swStatusValue.textContent = '瀏覽器不支援 SW';
      return;
    }
    if (!window.isSecureContext) {
      this.dom.swStatusValue.textContent = 'LAN HTTP 模式（HTTPS/localhost 啟用離線快取）';
      return;
    }
    try {
      if ('caches' in window) {
        const keys = await window.caches.keys();
        await Promise.all(
          keys.filter((k) => k !== 'quiethaven-abyss-v11').map((k) => window.caches.delete(k))
        );
      }
      const reg = await navigator.serviceWorker.register('./sw.js?v=11', { updateViaCache: 'none' });
      reg.update().catch(() => {});
      this.dom.swStatusValue.textContent = reg.active ? '離線快取已就緒（飛航可用）' : '已註冊離線快取';
    } catch {
      this.dom.swStatusValue.textContent = '需 HTTPS / localhost 啟用離線快取';
    }
  }

  async _requestWakeLock() {
    if (!('wakeLock' in navigator)) return;
    try {
      this.wakeLock = await navigator.wakeLock.request('screen');
    } catch {
      // Optional enhancement
    }
  }

  _triggerHaptic(pattern) {
    if (!this.prefs.haptic_enabled) return;
    if (navigator && typeof navigator.vibrate === 'function') {
      navigator.vibrate(pattern);
    }
  }

  async _copyText(text, successMsg) {
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(text);
        this._showToast(successMsg);
        return;
      }
      const textarea = document.createElement('textarea');
      textarea.value = text;
      textarea.style.position = 'fixed';
      textarea.style.opacity = '0';
      document.body.appendChild(textarea);
      textarea.focus();
      textarea.select();
      const copied = document.execCommand('copy');
      document.body.removeChild(textarea);
      this._showToast(copied ? successMsg : '請手動選取文字複製');
    } catch {
      this._showToast('請手動選取文字複製');
    }
  }

  _showToast(msg) {
    this.dom.debounceToast.textContent = msg;
    this.dom.debounceToast.classList.remove('hidden');
    if (this.toastTimerId !== null) window.clearTimeout(this.toastTimerId);
    this.toastTimerId = window.setTimeout(() => {
      this.dom.debounceToast.classList.add('hidden');
    }, 2800);
  }

  _showCalmInteraction(msg) {
    this.dom.calmInteractionPill.textContent = msg;
    this.dom.calmInteractionPill.classList.remove('hidden');
    if (this.calmMsgTimerId !== null) window.clearTimeout(this.calmMsgTimerId);
    this.calmMsgTimerId = window.setTimeout(() => {
      this.dom.calmInteractionPill.classList.add('hidden');
    }, 1800);
  }
}

window.addEventListener('DOMContentLoaded', () => {
  const app = new QuietHavenApp();
  app.init();
  window.__quietHavenApp = app;
});
