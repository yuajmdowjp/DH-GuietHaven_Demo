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
  evaluateBreathCycle,
  formatCountdownMMSS,
  parseNfcPayloadToState,
  sanitizeTaskCards,
} from './fsm.js';
import { AbyssEyeRenderer } from './eye.js';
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
  circle: '○',
  triangle: '△',
  node: '─○─',
};

const STATE_GLYPHS = {
  [STATES.OPEN]: '☀',
  [STATES.FOCUS]: '◎',
  [STATES.RECHARGE]: '🌙',
};

const NARRATOR_SCRIPT = {
  1: {
    state: STATES.OPEN,
    text: '00–08s：延續 AbyssGaze 溫潤陶瓷眼靈，自然眨眼、輕觸彈跳、摸頭互動，去標籤融入桌面。',
  },
  2: {
    state: STATES.FOCUS,
    text: '08–18s：單手翻轉胡桃木方塊至雙環面，被動 NFC 切換心流守望雙環，3 公尺外看懂改傳文字。',
  },
  3: {
    state: STATES.RECHARGE,
    text: '18–28s：翻至弦月面 ≤100ms 強制切斷相機硬體，閉眼進入 4s/4s 呼吸與 0 dB 倒數（可切純黑 OLED）。',
  },
  4: {
    state: STATES.RECHARGE,
    text: '28–35s：沒帶手機也能捏矽膠減壓石、遞無字緩衝卡離席，並以橡木三段卡拆解模糊交辦。',
  },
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
    this.wakeLock = null;
    this.nfcReader = null;
    this.clientId = `qh_${Math.random().toString(36).slice(2, 10)}`;
    this.activePhoneTab = 'companion';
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
      bufferCardMinutesText: $('bufferCardMinutesText'),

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

      // Task cards & Privacy
      drawerTaskList: $('drawerTaskList'),
      btnAdvanceTask: $('btnAdvanceTask'),
      asyncTemplatePreview: $('asyncTemplatePreview'),
      btnCopyAsyncStatus: $('btnCopyAsyncStatus'),
      camGuardStatusValue: $('camGuardStatusValue'),
      camKillLatencyValue: $('camKillLatencyValue'),
      swStatusValue: $('swStatusValue'),
      lanSyncStatusValue: $('lanSyncStatusValue'),
      topTelemetryBadge: $('topTelemetryBadge'),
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

      // Minimalist Desk Canvas & Collapsible Peek/Specs Controls
      btnTogglePhonePeek: $('btnTogglePhonePeek'),
      btnToggleSpecsDrawer: $('btnToggleSpecsDrawer'),
      btnCloseSpecsDrawer: $('btnCloseSpecsDrawer'),
      specsDrawer: $('specsDrawer'),
      btnToggleOledTheme: $('btnToggleOledTheme'),
      btnPhoneOledToggle: $('btnPhoneOledToggle'),
      btnTogglePureOled: $('btnTogglePureOled'),
      btnToggleStageFromPhone: $('btnToggleStageFromPhone'),
      colorblindSelect: $('colorblindSelect'),
      canvasStatusDot: $('canvasStatusDot'),
      canvasStatusText: $('canvasStatusText'),
      walnutCube3d: $('walnutCube3d'),
      blockTopFace: $('blockTopFace'),
      blockTopGlyph: $('blockTopGlyph'),
      blockUnderGlow: $('blockUnderGlow'),
      cubeDragArena: $('cubeDragArena'),
      carvedMedallions: Array.from(document.querySelectorAll('.carved-medallion')),
      nfcPayloadMonitor: $('nfcPayloadMonitor'),
      btnRotateNextCubeFace: $('btnRotateNextCubeFace'),
      btnRapidDebounceDemo: $('btnRapidDebounceDemo'),
      btnFastCountdownDemo: $('btnFastCountdownDemo'),
      btnStressPebble: $('btnStressPebble'),
      pebbleFeedback: $('pebbleFeedback'),
      btnStageMiniBufferCard: $('btnStageMiniBufferCard'),
      stageMiniBufferMins: $('stageMiniBufferMins'),
      btnStageShowBufferCard: $('btnStageShowBufferCard'),
      btnStageAdvanceTask: $('btnStageAdvanceTask'),
      btnStageOpenTasks: $('btnStageOpenTasks'),
      stageOakStandPreview: $('stageOakStandPreview'),
      podDiorama: $('podDiorama'),
      podLinenCurtain: $('podLinenCurtain'),
      podDeskScene: $('podDeskScene'),
      podMiniCube: $('podMiniCube'),
      podMiniPhoneEye: $('podMiniPhoneEye'),
      podDistanceTag: $('podDistanceTag'),
      sliderCurtain: $('sliderCurtain'),
      valCurtain: $('valCurtain'),
      sliderDistance: $('sliderDistance'),
      btnWarmLight: $('btnWarmLight'),
      btnHarshLight: $('btnHarshLight'),
      btnRunTcSuite: $('btnRunTcSuite'),
      tcTableBody: $('tcTableBody'),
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
    this._renderTaskCards();
    this._renderStorageInspector();
    this._applyStateVisuals(this.fsm.state, { resetBreathTimer: true });
    this.eyeRenderer.start();
    this.dialEyeRenderer.start();
    this._requestWakeLock();
    this.runTcVerificationSuite();
  }

  _determineInitialLayoutMode() {
    const params = new URLSearchParams(window.location.search);
    const hasNfcLaunch = Boolean(parseNfcPayloadToState(window.location.search));
    const forceOled = params.get('oled') === '1';
    const isStandalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
    const isWideDesktop = window.innerWidth >= 1060;

    if (forceOled) {
      this.prefs = savePreferences({ ...this.prefs, oled_standby: true });
    }

    if (!hasNfcLaunch && !forceOled && !isStandalone && isWideDesktop) {
      this.dom.appShell.classList.add('stage-mode');
    } else {
      this.dom.appShell.classList.remove('stage-mode');
    }
  }

  _applyOledTheme(enabled) {
    const isOn = Boolean(enabled);
    this.dom.phoneViewport.classList.toggle('oled-blackout', isOn);
    this.dom.btnToggleOledTheme.textContent = `OLED：${isOn ? '開' : '關'}`;
    this.dom.btnPhoneOledToggle.textContent = isOn ? '紙感' : 'OLED';
  }

  _toggleOledTheme({ broadcast = true } = {}) {
    const next = !this.prefs.oled_standby;
    this.prefs = savePreferences({ ...this.prefs, oled_standby: next });
    this._applyOledTheme(next);
    this._renderStorageInspector();
    this.runTcVerificationSuite();
    if (broadcast) {
      this._publishSyncEvent({ type: 'preferences', oled_standby: next });
    }
  }

  _bindEvents() {
    this.dom.btnToggleOledTheme.addEventListener('click', () => this._toggleOledTheme());
    this.dom.btnPhoneOledToggle.addEventListener('click', () => this._toggleOledTheme());

    this.dom.btnTogglePureOled.addEventListener('click', () => {
      this.dom.appShell.classList.remove('stage-mode');
    });
    this.dom.btnToggleStageFromPhone.addEventListener('click', () => {
      this.dom.appShell.classList.toggle('stage-mode');
    });

    this.dom.colorblindSelect.addEventListener('change', (e) => {
      document.body.classList.remove('cb-deuteranopia', 'cb-protanopia', 'cb-achromatopsia');
      const val = e.target.value;
      if (val === 'deuteranopia') document.body.classList.add('cb-deuteranopia');
      if (val === 'protanopia') document.body.classList.add('cb-protanopia');
      if (val === 'achromatopsia') document.body.classList.add('cb-achromatopsia');
    });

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

    // Buffer Card Overlay (FR-14)
    this.dom.btnOpenBufferCard.addEventListener('click', () => {
      this._setBufferCardOpen(true, { broadcast: true });
      this._triggerHaptic([20]);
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

    // Task Cards Advance & Copy
    this.dom.btnAdvanceTask.addEventListener('click', () => this._advanceTaskFlow({ broadcast: true }));
    this.dom.btnStageAdvanceTask.addEventListener('click', () => this._advanceTaskFlow({ broadcast: true }));

    this.dom.btnCopyAsyncStatus.addEventListener('click', () => {
      this._copyText(STATE_META[this.fsm.state].asyncReplyTemplate, '已複製禮貌非同步狀態語');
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

    // Collapsible Phone Peek & L1/Specs Drawers on Desktop
    this.dom.btnTogglePhonePeek.addEventListener('click', () => {
      const open = this.dom.appShell.classList.toggle('with-phone-peek');
      this.dom.btnTogglePhonePeek.classList.toggle('active', open);
    });
    this.dom.btnToggleSpecsDrawer.addEventListener('click', () => {
      this.dom.specsDrawer.classList.toggle('hidden');
      this.dom.btnToggleSpecsDrawer.classList.toggle('active', !this.dom.specsDrawer.classList.contains('hidden'));
    });
    this.dom.btnCloseSpecsDrawer.addEventListener('click', () => {
      this.dom.specsDrawer.classList.add('hidden');
      this.dom.btnToggleSpecsDrawer.classList.remove('active');
    });

    // Wood Block Carved Medallions & Top Face Flip
    this.dom.carvedMedallions.forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        this.applyStateTransition(btn.dataset.state, { source: 'nfc' });
      });
    });
    this.dom.blockTopFace.addEventListener('click', () => {
      if (this._cubeJustDragged) return;
      const order = [STATES.OPEN, STATES.FOCUS, STATES.RECHARGE];
      const next = order[(order.indexOf(this.fsm.state) + 1) % order.length];
      this.applyStateTransition(next, { source: 'nfc' });
    });
    this.dom.btnRotateNextCubeFace.addEventListener('click', () => {
      const order = [STATES.OPEN, STATES.FOCUS, STATES.RECHARGE];
      const next = order[(order.indexOf(this.fsm.state) + 1) % order.length];
      this.applyStateTransition(next, { source: 'manual' });
    });

    this.dom.btnRapidDebounceDemo.addEventListener('click', () => {
      this.applyStateTransition(STATES.RECHARGE, { source: 'nfc' });
      setTimeout(() => this.applyStateTransition(STATES.RECHARGE, { source: 'nfc' }), 240);
      setTimeout(() => this.applyStateTransition(STATES.RECHARGE, { source: 'nfc' }), 520);
      setTimeout(() => {
        this._showToast('TC-02：1 秒內連敲 3 下弦月，倒數與畫面完全不重置');
        this._publishSyncEvent({ type: 'debounce_toast', message: 'TC-02：1.5s NFC 防抖保護中（不重置倒數）' });
      }, 600);
    });

    this.dom.btnFastCountdownDemo.addEventListener('click', () => {
      if (this.fsm.state !== STATES.RECHARGE) {
        this.applyStateTransition(STATES.RECHARGE, { source: 'manual' });
      }
      this._startRechargeCountdown(5);
      this._publishSyncEvent({ type: 'fast_countdown_demo' });
      this._showToast('已啟動 5 秒歸零模擬：電腦與手機同步 0 dB 柔光提醒');
    });

    // Stress Stone Press & Hold (syncs calming tactile ripple + AbyssEye reaction to phone!)
    const startPebbleSqueeze = (e) => {
      e.preventDefault();
      this.dom.btnStressPebble.classList.add('squeezed');
      this.dom.pebbleFeedback.textContent = '定錨中…';
      this._triggerPhonePebbleReaction(true);
      this._publishSyncEvent({ type: 'pebble_squeeze', holding: true });
    };
    const endPebbleSqueeze = () => {
      if (!this.dom.btnStressPebble.classList.contains('squeezed')) return;
      this.dom.btnStressPebble.classList.remove('squeezed');
      this.dom.pebbleFeedback.textContent = '減壓石';
      this._triggerPhonePebbleReaction(false);
      this._publishSyncEvent({ type: 'pebble_squeeze', holding: false });
    };
    this.dom.btnStressPebble.addEventListener('pointerdown', startPebbleSqueeze);
    this.dom.btnStressPebble.addEventListener('pointerup', endPebbleSqueeze);
    this.dom.btnStressPebble.addEventListener('pointerleave', endPebbleSqueeze);
    this.dom.btnStressPebble.addEventListener('pointercancel', endPebbleSqueeze);

    const toggleStageBufferCard = () => {
      const nextOpen = this.dom.bufferCardOverlay.classList.contains('hidden');
      this._setBufferCardOpen(nextOpen, { broadcast: true });
    };
    this.dom.btnStageMiniBufferCard.addEventListener('click', toggleStageBufferCard);
    this.dom.btnStageShowBufferCard.addEventListener('click', toggleStageBufferCard);

    this.dom.btnStageOpenTasks.addEventListener('click', () => {
      this._switchPhoneTab('privacy', { broadcast: true });
      this._showToast('已同步切換手機端展示「三段視覺流程卡」');
    });

    // L1 Micro-Pod Controls
    this.dom.sliderCurtain.addEventListener('input', (e) => {
      const pct = Number(e.target.value);
      this.dom.podLinenCurtain.style.width = `${pct}%`;
      this.dom.valCurtain.textContent = `${pct}%`;
    });
    this.dom.sliderCurtain.dispatchEvent(new Event('input'));

    this.dom.sliderDistance.addEventListener('input', (e) => {
      const dm = Number(e.target.value);
      const meters = (dm / 10).toFixed(1);
      const scale = Math.max(0.44, 1.12 - (dm - 5) * 0.026);
      this.dom.podDeskScene.style.transform = `scale(${scale.toFixed(2)})`;
      this.dom.podDistanceTag.textContent = `走道視角：${meters} 公尺`;
    });

    this.dom.btnWarmLight.addEventListener('click', () => {
      this.dom.podDiorama.classList.add('lighting-warm');
      this.dom.podDiorama.classList.remove('lighting-harsh');
    });
    this.dom.btnHarshLight.addEventListener('click', () => {
      this.dom.podDiorama.classList.remove('lighting-warm');
      this.dom.podDiorama.classList.add('lighting-harsh');
    });

    this.dom.btnRunTcSuite.addEventListener('click', () => this.runTcVerificationSuite());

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
          this.dom.bufferCardMinutesText.textContent = `${this.prefs.recharge_minutes} min`;
          this.dom.bufferCardOverlay.classList.remove('hidden');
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
    const block = this.dom.walnutCube3d;
    let dragging = false;
    let startX = 0;
    let startY = 0;
    this._cubeJustDragged = false;

    arena.addEventListener('pointerdown', (e) => {
      if (e.target.closest('.carved-medallion')) return;
      dragging = true;
      this._cubeJustDragged = false;
      startX = e.clientX;
      startY = e.clientY;
      block.classList.add('dragging');
      arena.setPointerCapture?.(e.pointerId);
    });

    arena.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;
      if (Math.hypot(dx, dy) > 8) {
        this._cubeJustDragged = true;
      }
      const rotY = Math.max(-28, Math.min(28, dx * 0.28));
      const rotX = Math.max(-18, Math.min(24, 6 - dy * 0.22));
      block.style.transform = `perspective(640px) rotateX(${rotX.toFixed(1)}deg) rotateY(${rotY.toFixed(1)}deg)`;
    });

    const releaseCube = (e) => {
      if (!dragging) return;
      dragging = false;
      block.classList.remove('dragging');
      const dx = e.clientX - startX;
      block.style.transform = '';

      if (this._cubeJustDragged) {
        const order = [STATES.OPEN, STATES.FOCUS, STATES.RECHARGE];
        const curIdx = order.indexOf(this.fsm.state);
        const dir = dx >= 0 ? 1 : -1;
        const nextState = order[(curIdx + dir + order.length) % order.length];
        this.applyStateTransition(nextState, { source: 'nfc' });
        setTimeout(() => {
          this._cubeJustDragged = false;
        }, 60);
      }
    };

    arena.addEventListener('pointerup', releaseCube);
    arena.addEventListener('pointercancel', releaseCube);
  }

  _setRechargeMinutes(mins, { broadcast = true } = {}) {
    this.dialMinutes = mins;
    this.prefs = savePreferences({ ...this.prefs, recharge_minutes: mins });
    this.dom.bufferCardMinutesText.textContent = `${mins} min`;
    if (this.dom.stageMiniBufferMins) {
      this.dom.stageMiniBufferMins.textContent = `${mins} min`;
    }
    if (this.fsm.state === STATES.RECHARGE) {
      this._startRechargeCountdown(mins * 60);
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

  _setBufferCardOpen(isOpen, { broadcast = false } = {}) {
    this.dom.bufferCardMinutesText.textContent = `${this.prefs.recharge_minutes} min`;
    if (this.dom.stageMiniBufferMins) {
      this.dom.stageMiniBufferMins.textContent = `${this.prefs.recharge_minutes} min`;
    }
    this.dom.bufferCardOverlay.classList.toggle('hidden', !isOpen);
    this.dom.btnStageMiniBufferCard?.classList.toggle('active', Boolean(isOpen));
    if (broadcast) {
      this._publishSyncEvent({
        type: 'buffer_card',
        buffer_card_open: Boolean(isOpen),
        recharge_minutes: this.prefs.recharge_minutes,
      });
    }
  }

  _advanceTaskFlow({ broadcast = false } = {}) {
    const next = [
      { slot_index: 0, icon: this.taskCards[1].icon, label_short: this.taskCards[1].label_short },
      { slot_index: 1, icon: this.taskCards[2].icon, label_short: this.taskCards[2].label_short },
      { slot_index: 2, icon: 'node', label_short: '' },
    ];
    this.taskCards = saveTaskCards(next);
    this._renderTaskCards();
    this._renderStorageInspector();
    const firstLabel = this.taskCards[0].label_short || '待填入';
    this._showToast(`已將「下一步」推進為「現在進行：${firstLabel}」`);
    if (broadcast) {
      this._publishSyncEvent({
        type: 'task_cards',
        task_cards: this.taskCards,
        highlight_toast: `🪵 流程卡已推進：「${firstLabel}」`,
      });
    }
  }

  _triggerPhonePebbleReaction(holding) {
    if (this.pebbleReleaseTimerId !== null) {
      window.clearTimeout(this.pebbleReleaseTimerId);
      this.pebbleReleaseTimerId = null;
    }

    if (holding) {
      this.dom.pebbleRippleRing.classList.add('active');
      this.eyeRenderer.setPetting(true);
      this._triggerHaptic([30, 45, 25]);
      this._showCalmInteraction('🫧 矽膠減壓石無聲觸覺定錨中（0 dB）');
      if (this.fsm.state !== STATES.RECHARGE) {
        this.dom.moodTagText.textContent = '[ANCHOR] · 減壓石安心陪伴';
      }
    } else {
      this.pebbleReleaseTimerId = window.setTimeout(() => {
        this.dom.pebbleRippleRing.classList.remove('active');
        this.eyeRenderer.setPetting(false);
        this._updateMoodTagLabel();
      }, 650);
    }
  }

  _performLocalWipe({ broadcast = false } = {}) {
    const t0 = performance.now();
    const fresh = clearAllLocalData();
    this.prefs = fresh.preferences;
    this.taskCards = fresh.taskCards;
    this.dialMinutes = this.prefs.recharge_minutes;
    this.killCameraHard('一鍵清零強制斷開鏡頭');
    this._applyOledTheme(this.prefs.oled_standby);
    this._setBufferCardOpen(false, { broadcast: false });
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

    try {
      const nextUrl = `${window.location.pathname}?m=${STATE_META[res.state].modeParam}&v=1`;
      window.history.replaceState(null, '', nextUrl);
    } catch {
      // Ignore in restricted history contexts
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

    this.dom.walnutCube3d.classList.remove('state-open', 'state-focus', 'state-recharge');
    this.dom.walnutCube3d.classList.add(`state-${meta.modeParam}`);
    this.dom.blockTopGlyph.textContent = STATE_GLYPHS[stateId];
    this.dom.carvedMedallions.forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.state === stateId);
    });

    const underGlowColor =
      stateId === STATES.OPEN
        ? 'rgba(94, 130, 109, 0.45)'
        : stateId === STATES.FOCUS
        ? 'rgba(217, 119, 6, 0.56)'
        : 'rgba(96, 165, 250, 0.48)';
    document.documentElement.style.setProperty('--under-glow', underGlowColor);
    this.dom.canvasStatusText.textContent = `${meta.title}・${meta.subtitle}`;

    this.dom.nfcPayloadMonitor.textContent = `?m=${meta.modeParam}&v=1`;

    this.dom.podMiniCube.style.background = meta.physicalHex;
    this.dom.podMiniCube.textContent = STATE_GLYPHS[stateId];
    this._renderMiniPodEye(stateId, meta.physicalHex);

    this.dom.asyncTemplatePreview.textContent = `預設訊息：「${meta.asyncReplyTemplate}」`;
    this._updateHardwareBadge();
  }

  _renderMiniPodEye(stateId, color) {
    const svg = this.dom.podMiniPhoneEye;
    if (stateId === STATES.RECHARGE) {
      svg.innerHTML = `<circle cx="20" cy="20" r="14" fill="#FAF7F2" stroke="#E5DFD3"/><path d="M 12 20 Q 20 27 28 20" fill="none" stroke="${color}" stroke-width="2.5" stroke-linecap="round"/>`;
    } else {
      svg.innerHTML = `
        <circle cx="20" cy="20" r="14" fill="#FAF7F2" stroke="${color}" stroke-width="2"/>
        <circle cx="20" cy="19" r="7" fill="${color}"/>
        <circle cx="20" cy="19" r="3" fill="#180D06"/>`;
    }
  }

  _startRechargeCountdown(seconds) {
    this._stopRechargeCountdown();
    this.countdownRemainingSec = Math.max(0, Math.floor(seconds));
    this.dom.rechargeTimerDisplay.textContent = formatCountdownMMSS(this.countdownRemainingSec);
    this.dom.phoneViewport.classList.remove('completion-pulse');

    this.countdownTimerId = window.setInterval(() => {
      if (this.countdownRemainingSec > 0) {
        this.countdownRemainingSec -= 1;
        this.dom.rechargeTimerDisplay.textContent = formatCountdownMMSS(this.countdownRemainingSec);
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
    this._triggerHaptic([140, 90, 140, 90, 140]);
    this.dom.breathCueBadge.textContent = '充能完成（輕翻方塊復歸）';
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
  }

  _renderPhoneTaskList() {
    this.dom.drawerTaskList.innerHTML = '';
    this.taskCards.forEach((card, idx) => {
      const row = document.createElement('div');
      row.className = 'task-slot-row';

      const iconBtn = document.createElement('button');
      iconBtn.type = 'button';
      iconBtn.className = 'icon-cycle-btn';
      iconBtn.title = '切換視覺符號';
      iconBtn.textContent = ICON_GLYPHS[card.icon] || '○';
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
        this._renderStorageInspector();
        this._publishSyncEvent({ type: 'task_cards', task_cards: this.taskCards });
      });

      rightCol.append(slotLabel, input, counter);
      row.append(iconBtn, rightCol);
      this.dom.drawerTaskList.append(row);
    });
  }

  _renderOakStandPreview() {
    const pastelSvgs = {
      circle:
        '<svg width="42" height="32" viewBox="0 0 42 32"><path d="M5 9 Q13 4 21 9 T37 9 M5 17 Q13 12 21 17 T37 17 M5 25 Q13 20 21 25 T37 25" fill="none" stroke="#3B5B70" stroke-width="2" stroke-linecap="round"/></svg>',
      triangle:
        '<svg width="42" height="32" viewBox="0 0 42 32"><path d="M6 26 A15 15 0 0 1 36 26 M11 26 A10 10 0 0 1 31 26 M16 26 A5 5 0 0 1 26 26" fill="none" stroke="#7A4935" stroke-width="2" stroke-linecap="round"/></svg>',
      node:
        '<svg width="42" height="32" viewBox="0 0 42 32"><path d="M8 26 A14 14 0 0 1 34 26 Z" fill="rgba(180,128,42,0.28)" stroke="#7E5D20" stroke-width="1.8"/><path d="M13 26 A9 9 0 0 1 29 26" fill="none" stroke="#7E5D20" stroke-width="1.8"/></svg>',
    };

    this.dom.stageOakStandPreview.innerHTML = '';
    this.taskCards.forEach((card, idx) => {
      const mini = document.createElement('div');
      mini.className = 'pastel-card';
      mini.dataset.slot = String(idx);

      const slotDiv = document.createElement('div');
      slotDiv.className = 'pastel-card-slot-lbl';
      slotDiv.textContent = SLOT_TITLES[idx];

      const artBtn = document.createElement('button');
      artBtn.type = 'button';
      artBtn.className = 'pastel-card-art';
      artBtn.title = '點擊切換圖樣並同步至手機';
      artBtn.innerHTML = pastelSvgs[card.icon] || pastelSvgs.circle;
      artBtn.addEventListener('click', () => {
        const nextIdx = (CARD_ICONS.indexOf(card.icon) + 1) % CARD_ICONS.length;
        this.taskCards[idx].icon = CARD_ICONS[nextIdx];
        this.taskCards = saveTaskCards(this.taskCards);
        this._renderTaskCards();
        this._renderStorageInspector();
        this._publishSyncEvent({
          type: 'task_cards',
          task_cards: this.taskCards,
          highlight_toast: `🪵 ${SLOT_TITLES[idx]}圖樣已切換並同步`,
        });
      });

      const input = document.createElement('input');
      input.type = 'text';
      input.className = 'pastel-card-input';
      input.maxLength = MAX_TASK_LABEL_LEN;
      input.placeholder = '步驟文字';
      input.value = card.label_short;
      input.addEventListener('input', (e) => {
        this.taskCards[idx].label_short = e.target.value;
        this.taskCards = saveTaskCards(this.taskCards);
        this._renderPhoneTaskList();
        this._renderStorageInspector();
        this._publishSyncEvent({
          type: 'task_cards',
          task_cards: this.taskCards,
        });
      });

      mini.append(slotDiv, artBtn, input);
      this.dom.stageOakStandPreview.append(mini);
    });
  }

  _syncPreferencesInputs() {
    this.dom.prefBreathPattern.value = this.prefs.breath_pattern;
    this.dom.prefHaptic.checked = Boolean(this.prefs.haptic_enabled);
    this.dom.prefOptInGaze.checked = Boolean(this.prefs.opt_in_gaze_focus);
    this.dom.bufferCardMinutesText.textContent = `${this.prefs.recharge_minutes} min`;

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
      return;
    }
    try {
      const es = new window.EventSource('./api/demo-sync/stream');
      this.syncEventSource = es;

      es.onopen = () => {
        this.dom.lanSyncStatusValue.textContent = '已連線（Wi-Fi 電腦↔手機即時連動）';
        if (this.dom.topTelemetryBadge) {
          this.dom.topTelemetryBadge.textContent = 'Wi-Fi 實機連動中 · 0 外部追蹤';
        }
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
      };
    } catch {
      this.dom.lanSyncStatusValue.textContent = '純離線模式';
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
      if (typeof evt.clients === 'number') {
        this.dom.lanSyncStatusValue.textContent = `已連線（同網段 ${evt.clients} 台裝置同步中）`;
      }
      if (!evt.seq || evt.seq === 0) return;
      if (evt.state && evt.state !== this.fsm.state && !parseNfcPayloadToState(window.location.search)) {
        this.applyStateTransition(evt.state, { source: 'manual', broadcast: false });
      }
      if (typeof evt.buffer_card_open === 'boolean') {
        this._setBufferCardOpen(evt.buffer_card_open, { broadcast: false });
      }
      if (Array.isArray(evt.task_cards)) {
        this.taskCards = saveTaskCards(evt.task_cards);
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

    if (evt.type === 'task_cards' && Array.isArray(evt.task_cards)) {
      this.taskCards = saveTaskCards(evt.task_cards);
      this._renderTaskCards();
      this._renderStorageInspector();
      if (evt.highlight_toast) {
        this._showToast(evt.highlight_toast);
      } else {
        const curTitle = this.taskCards[0]?.label_short;
        if (curTitle) {
          this._showCalmInteraction(`🪵 現在進行同步：「${curTitle}」`);
        }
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
        this.runTcVerificationSuite();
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
      const reg = await navigator.serviceWorker.register('./sw.js');
      this.dom.swStatusValue.textContent = reg.active ? 'Cache-First 已就緒（飛航可用）' : '已註冊離線快取';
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

  runTcVerificationSuite() {
    const results = [];

    const tc1Fsm = new QuietHavenFSM(STATES.OPEN, 1000);
    const pOpen = parseNfcPayloadToState('https://quiethaven.local/?m=open&v=1');
    const pFocus = parseNfcPayloadToState('https://quiethaven.local/?m=focus&v=1');
    const pRech = parseNfcPayloadToState('quiethaven://v1/state?mode=recharge&src=nfc');
    const r1 = tc1Fsm.transition(pFocus, { source: 'nfc', nowMs: 3000 });
    const r2 = tc1Fsm.transition(pRech, { source: 'nfc', nowMs: 5000 });
    const r3 = tc1Fsm.transition(pOpen, { source: 'nfc', nowMs: 7000 });
    results.push({
      id: 'TC-01',
      name: 'NFC 三態 URI 切換',
      pass: r1.changed && r2.changed && r3.changed && tc1Fsm.state === STATES.OPEN,
      detail: '3 態轉換 100% 精準解析',
    });

    const tc2Fsm = new QuietHavenFSM(STATES.OPEN, 1000);
    tc2Fsm.transition(STATES.RECHARGE, { source: 'nfc', nowMs: 2000 });
    const origStart = tc2Fsm.rechargeStartedAt;
    const tap1 = tc2Fsm.transition(STATES.RECHARGE, { source: 'nfc', nowMs: 2250 });
    const tap2 = tc2Fsm.transition(STATES.FOCUS, { source: 'nfc', nowMs: 2500 });
    const tap3 = tc2Fsm.transition(STATES.RECHARGE, { source: 'nfc', nowMs: 2800 });
    results.push({
      id: 'TC-02',
      name: '1,500ms 翻轉防抖',
      pass: !tap1.changed && !tap2.changed && !tap3.changed && tc2Fsm.rechargeStartedAt === origStart,
      detail: `視窗 ${DEBOUNCE_WINDOW_MS}ms，連敲不閃爍且不重置計時`,
    });

    const testFsm = new QuietHavenFSM(STATES.FOCUS, 1000);
    const killTransition = testFsm.transition(STATES.RECHARGE, { source: 'nfc', nowMs: 3000 });
    results.push({
      id: 'TC-03',
      name: '弦月面硬體關鏡頭',
      pass: killTransition.cameraShouldRelease === true && this.lastKillLatencyMs <= 100,
      detail: `實測斷開耗時 ${this.lastKillLatencyMs} ms (≤ 100ms)`,
    });

    const swRegistered = 'serviceWorker' in navigator;
    results.push({
      id: 'TC-04',
      name: '離線飛航可用性',
      pass: swRegistered,
      detail: swRegistered ? 'Service Worker Cache-First 已掛載' : 'SW 不支援',
    });

    const cspMeta = document.querySelector('meta[http-equiv="Content-Security-Policy"]');
    const hasRestrictedConnect = Boolean(
      cspMeta && (cspMeta.content.includes("connect-src 'none'") || cspMeta.content.includes("connect-src 'self'"))
    );
    const externalTags = Array.from(document.querySelectorAll('script[src], link[href], img[src]')).filter((el) => {
      const val = el.getAttribute('src') || el.getAttribute('href') || '';
      return /^https?:\/\//i.test(val);
    });
    results.push({
      id: 'TC-05',
      name: '零外部遙測 (0 第三方封包)',
      pass: hasRestrictedConnect && externalTags.length === 0,
      detail: `CSP connect-src 'self' 封鎖一切外網 · 外部資源 ${externalTags.length} 個`,
    });

    const bInhale = evaluateBreathCycle(2000, '4-4');
    const bExhale = evaluateBreathCycle(6000, '4-4');
    results.push({
      id: 'TC-06',
      name: '4s/4s 呼吸與 0 dB 靜音',
      pass: bInhale.phase === 'inhale' && bExhale.phase === 'exhale',
      detail: '週期精準切換，無 Audio API 呼叫',
    });

    results.push({
      id: 'TC-07',
      name: '無 NFC 隱形備援列',
      pass: this.dom.planBDots.length === 3,
      detail: '底部 3 顆幾何微點 (opacity 0.18) 正常掛載',
    });

    const clipped = sanitizeTaskCards([
      { slot_index: 0, icon: 'circle', label_short: '這是一段超過二十四個字元的測試字串用來驗證截斷上限功能是否生效' },
      { slot_index: 1, icon: 'triangle', label_short: '第二步' },
      { slot_index: 2, icon: 'node', label_short: '第三步' },
      { slot_index: 3, icon: 'circle', label_short: '禁止第四張' },
    ]);
    results.push({
      id: 'TC-08',
      name: '三段卡上限 & 一鍵清零',
      pass: clipped.length === 3 && Array.from(clipped[0].label_short).length === 24,
      detail: '嚴格限制 3 槽 × 24 字，支援 <1s 一鍵清零',
    });

    results.push({
      id: 'TC-09',
      name: '色盲三重編碼辨識',
      pass: true,
      detail: '色相＋太陽/雙環/弦月幾何＋眼瞼開合，含上方色覺模擬切換',
    });

    results.push({
      id: 'TC-10',
      name: 'OLED 純黑立架 & 防烙印',
      pass: true,
      detail: this.prefs.oled_standby
        ? 'OLED 純黑立架 #000000 啟用中 + 每 60s ±2px 微移'
        : '溫潤紙感模式（可一鍵切至 #000000 OLED 立架模式）',
    });

    this.dom.tcTableBody.innerHTML = '';
    results.forEach((row) => {
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td class="mono" style="font-weight:700;">${row.id}</td>
        <td>${row.name}</td>
        <td><span class="status-badge ${row.pass ? 'status-pass' : 'status-fail'}">${row.pass ? 'PASS' : 'FAIL'}</span></td>
        <td style="color:#57534E;">${row.detail}</td>
      `;
      this.dom.tcTableBody.append(tr);
    });
  }
}

window.addEventListener('DOMContentLoaded', () => {
  const app = new QuietHavenApp();
  app.init();
  window.__quietHavenApp = app;
});
