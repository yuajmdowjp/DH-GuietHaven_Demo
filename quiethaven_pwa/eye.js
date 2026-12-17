/**
 * QuietHaven × AbyssGaze — 3D Porcelain Ceramic AbyssEye Vector Mascot Engine
 * Faithfully ports the original AbyssEye.tsx 3D ceramic orb, iris skins,
 * natural blinking, resting crescent eyes, joyful squish, petting aura & heart,
 * startle poke, pointer gaze tracking, and circular progress / 4s-4s breath halo.
 */

import { STATES, STATE_META, evaluateBreathCycle } from './fsm.js';

const SVG_NS = 'http://www.w3.org/2000/svg';
let instanceCounter = 0;

function el(tag, attrs = {}) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs)) {
    node.setAttribute(k, String(v));
  }
  return node;
}

const clamp = (v, min, max) => Math.min(Math.max(v, min), max);

export class AbyssEyeRenderer {
  /**
   * @param {SVGElement} svgElement - Target <svg viewBox="0 0 260 260">
   * @param {object} [options]
   */
  constructor(svgElement, options = {}) {
    this.uid = `qhEye${++instanceCounter}`;
    this.svg = svgElement;
    this.onBreathTick = options.onBreathTick || null;
    this.compact = Boolean(options.compact);

    this.state = STATES.OPEN;
    this.irisSkin = 'classic_amber';
    this.breathPattern = '4-4';
    this.rechargeStartPerf = performance.now();
    this.focusProgress = 0.08;

    // Gaze tracking (pointer/dial/idle look)
    this.targetYawDeg = 0;
    this.targetPitchDeg = 0;
    this.currentYawDeg = 0;
    this.currentPitchDeg = 0;

    // Blink scheduler (every 4-6s)
    this.nextBlinkPerf = performance.now() + 3400;
    this.blinkStartPerf = -1;
    this.blinkDurationMs = 175;

    // Interactive HCI moods (matching AbyssEye.tsx)
    this.squishUntilPerf = -1;
    this.isPetting = false;
    this.pokedUntilPerf = -1;
    this.pokeDirection = 1;
    this.completionPulseUntilPerf = -1;

    // OLED Burn-in pixel shift (+-2px every 60s)
    this.lastPixelShiftPerf = performance.now();
    this.pixelOffset = { x: 0, y: 0 };

    this.rafId = null;
    this._buildScene();
  }

  _id(name) {
    return `${this.uid}_${name}`;
  }

  _buildScene() {
    this.svg.setAttribute('viewBox', '0 0 260 260');
    this.svg.innerHTML = '';

    const defs = el('defs');

    // 1. 3D Porcelain Ceramic Sclera (exact stops from AbyssEye.tsx)
    this.clayGrad = el('radialGradient', { id: this._id('clayBody'), cx: '35%', cy: '26%', r: '72%' });
    this.clayGrad.append(
      el('stop', { offset: '0%', 'stop-color': '#FFFFFF' }),
      el('stop', { offset: '34%', 'stop-color': '#FCF9F2' }),
      el('stop', { offset: '68%', 'stop-color': '#EFE7D8' }),
      el('stop', { offset: '90%', 'stop-color': '#DDD0BC' }),
      el('stop', { offset: '100%', 'stop-color': '#CBBBA3' })
    );

    const rimBounce = el('linearGradient', { id: this._id('rimBounce'), x1: '0%', y1: '0%', x2: '0%', y2: '100%' });
    rimBounce.append(
      el('stop', { offset: '65%', 'stop-color': '#FFFDF8', 'stop-opacity': '0' }),
      el('stop', { offset: '100%', 'stop-color': '#FFFDF8', 'stop-opacity': '0.45' })
    );

    const domeSheen = el('radialGradient', { id: this._id('domeSheen'), cx: '50%', cy: '50%', r: '50%' });
    domeSheen.append(
      el('stop', { offset: '0%', 'stop-color': '#FFFFFF', 'stop-opacity': '0.72' }),
      el('stop', { offset: '100%', 'stop-color': '#FFFFFF', 'stop-opacity': '0' })
    );

    const socketAO = el('radialGradient', { id: this._id('socketAO'), cx: '50%', cy: '46%', r: '54%' });
    socketAO.append(
      el('stop', { offset: '68%', 'stop-color': '#9C8B75', 'stop-opacity': '0' }),
      el('stop', { offset: '90%', 'stop-color': '#8A7963', 'stop-opacity': '0.38' }),
      el('stop', { offset: '100%', 'stop-color': '#6E5E4B', 'stop-opacity': '0.55' })
    );

    // Classic Amber Iris (AbyssEye.tsx)
    const amberIris = el('radialGradient', { id: this._id('amberIris'), cx: '48%', cy: '52%', r: '52%' });
    amberIris.append(
      el('stop', { offset: '0%', 'stop-color': '#3B1A08' }),
      el('stop', { offset: '36%', 'stop-color': '#92400E' }),
      el('stop', { offset: '64%', 'stop-color': '#D97706' }),
      el('stop', { offset: '84%', 'stop-color': '#FBBF24' }),
      el('stop', { offset: '94%', 'stop-color': '#9A3412' }),
      el('stop', { offset: '100%', 'stop-color': '#431407' })
    );

    // Cosmic Nebula Iris
    const cosmicIris = el('radialGradient', { id: this._id('cosmicIris'), cx: '48%', cy: '52%', r: '52%' });
    cosmicIris.append(
      el('stop', { offset: '0%', 'stop-color': '#0F172A' }),
      el('stop', { offset: '36%', 'stop-color': '#312E81' }),
      el('stop', { offset: '64%', 'stop-color': '#4F46E5' }),
      el('stop', { offset: '84%', 'stop-color': '#38BDF8' }),
      el('stop', { offset: '95%', 'stop-color': '#1E1B4B' }),
      el('stop', { offset: '100%', 'stop-color': '#020617' })
    );

    // Mecha Gold Iris
    const mechaIris = el('radialGradient', { id: this._id('mechaIris'), cx: '48%', cy: '52%', r: '52%' });
    mechaIris.append(
      el('stop', { offset: '0%', 'stop-color': '#1C1917' }),
      el('stop', { offset: '36%', 'stop-color': '#78350F' }),
      el('stop', { offset: '64%', 'stop-color': '#EAB308' }),
      el('stop', { offset: '84%', 'stop-color': '#FEF08A' }),
      el('stop', { offset: '95%', 'stop-color': '#854D0E' }),
      el('stop', { offset: '100%', 'stop-color': '#292524' })
    );

    const corneaGloss = el('linearGradient', { id: this._id('corneaGloss'), x1: '20%', y1: '0%', x2: '80%', y2: '100%' });
    corneaGloss.append(
      el('stop', { offset: '0%', 'stop-color': '#FFFFFF', 'stop-opacity': '0.58' }),
      el('stop', { offset: '45%', 'stop-color': '#FFFFFF', 'stop-opacity': '0.06' }),
      el('stop', { offset: '100%', 'stop-color': '#FDE68A', 'stop-opacity': '0.20' })
    );

    const blushGrad = el('radialGradient', { id: this._id('blush'), cx: '50%', cy: '50%', r: '50%' });
    blushGrad.append(
      el('stop', { offset: '0%', 'stop-color': '#FCA5A5', 'stop-opacity': '0.75' }),
      el('stop', { offset: '100%', 'stop-color': '#FCA5A5', 'stop-opacity': '0' })
    );

    const stateGlowGrad = el('radialGradient', { id: this._id('stateGlow'), cx: '50%', cy: '50%', r: '50%' });
    this.glowStop0 = el('stop', { offset: '30%', 'stop-color': '#5E826D', 'stop-opacity': '0.24' });
    this.glowStop1 = el('stop', { offset: '100%', 'stop-color': '#5E826D', 'stop-opacity': '0' });
    stateGlowGrad.append(this.glowStop0, this.glowStop1);

    defs.append(
      this.clayGrad,
      rimBounce,
      domeSheen,
      socketAO,
      amberIris,
      cosmicIris,
      mechaIris,
      corneaGloss,
      blushGrad,
      stateGlowGrad
    );
    this.svg.append(defs);

    // Root burn-in shift group
    this.shiftGroup = el('g', { transform: 'translate(0, 0)' });

    // Outer ambient glow + QuietHaven Circular Progress / Breath Ring (like App.tsx recRadius!)
    this.ambientGlow = el('circle', { cx: '130', cy: '124', r: '116', fill: `url(#${this._id('stateGlow')})` });
    this.ringTrack = el('circle', {
      cx: '130',
      cy: '124',
      r: '106',
      fill: 'none',
      stroke: 'rgba(229, 223, 211, 0.72)',
      'stroke-width': this.compact ? '0' : '5',
    });
    const ringCirc = 2 * Math.PI * 106;
    this.ringCirc = ringCirc;
    this.ringArc = el('circle', {
      cx: '130',
      cy: '124',
      r: '106',
      fill: 'none',
      stroke: '#5E826D',
      'stroke-width': this.compact ? '0' : '5.5',
      'stroke-linecap': 'round',
      'stroke-dasharray': `${ringCirc}`,
      'stroke-dashoffset': `${ringCirc * 0.85}`,
      transform: 'rotate(-90 130 124)',
    });

    // Breathing secondary halo for STATE_RECHARGE
    this.breathHaloRing = el('circle', {
      cx: '130',
      cy: '124',
      r: '96',
      fill: 'none',
      stroke: '#60A5FA',
      'stroke-width': '2.5',
      'stroke-opacity': '0',
    });

    // Ground shadow directly matching AbyssEye.tsx groundShadow
    this.groundShadow = el('ellipse', {
      cx: '130',
      cy: '226',
      rx: '52',
      ry: '8',
      fill: 'rgba(120, 108, 92, 0.22)',
    });

    // Main Orb Transform Group centered around (130, 124)
    this.orbGroup = el('g', { transform: 'translate(130, 124)' });

    // Petting / Poke Aura behind sphere
    this.petAura = el('circle', { cx: '0', cy: '0', r: '89', fill: '#FCD34D', 'fill-opacity': '0' });
    this.pokeAura = el('circle', { cx: '0', cy: '0', r: '87', fill: '#FB923C', 'fill-opacity': '0' });

    // Porcelain Ceramic Sphere Body (radius 78, matching AbyssEye.tsx)
    this.scleraSphere = el('circle', { cx: '0', cy: '0', r: '78', fill: `url(#${this._id('clayBody')})` });
    this.rimBounceSphere = el('circle', { cx: '0', cy: '0', r: '77', fill: `url(#${this._id('rimBounce')})` });
    this.domeSheenEl = el('ellipse', {
      cx: '-26',
      cy: '-49',
      rx: '34',
      ry: '18',
      transform: 'rotate(-22 -26 -49)',
      fill: `url(#${this._id('domeSheen')})`,
    });

    // Petting floating amber heart (top-left, matching AbyssEye.tsx)
    this.petHeart = el('path', {
      d: 'M-74 -61 C-74 -69 -63 -69 -63 -61 C-63 -53 -74 -46 -74 -46 C-74 -46 -85 -53 -85 -61 C-85 -69 -74 -69 -74 -61 Z',
      fill: '#F59E0B',
      opacity: '0',
    });

    // Startle poke mark "!" (top-right, matching AbyssEye.tsx)
    this.pokeMark = el('g', { opacity: '0' });
    this.pokeMark.append(
      el('path', { d: 'M68 -85 L64 -63', fill: 'none', stroke: '#EA580C', 'stroke-width': '5.5', 'stroke-linecap': 'round' }),
      el('circle', { cx: '63', cy: '-53', r: '3.4', fill: '#EA580C' })
    );

    // ---- FACE LAYER 1: OPEN / FOCUS EYE (Iris + Pupil + Cornea + Mouth) ----
    this.eyeOpenGroup = el('g', { opacity: '1' });
    this.socketAoEl = el('ellipse', { cx: '0', cy: '-7', rx: '41', ry: '41', fill: `url(#${this._id('socketAO')})` });
    this.irisEl = el('ellipse', { cx: '0', cy: '-7', rx: '36.5', ry: '36.5', fill: `url(#${this._id('amberIris')})` });
    // Concentric subtle ring inside iris (double-ring signature in STATE_FOCUS)
    this.irisInnerRing = el('ellipse', {
      cx: '0',
      cy: '-7',
      rx: '28',
      ry: '28',
      fill: 'none',
      stroke: '#FDE68A',
      'stroke-opacity': '0.35',
      'stroke-width': '1.8',
    });
    // Subtle state indicator tint ring for QuietHaven 3-state clarity
    this.irisFocusDoubleRing = el('ellipse', {
      cx: '0',
      cy: '-7',
      rx: '39.5',
      ry: '39.5',
      fill: 'none',
      stroke: '#FF6B35',
      'stroke-width': '3.2',
      'stroke-opacity': '0',
    });
    this.pupilEl = el('ellipse', { cx: '0', cy: '-7', rx: '18.5', ry: '18.5', fill: '#180D06' });
    this.corneaEl = el('ellipse', { cx: '0', cy: '-7', rx: '36.5', ry: '36.5', fill: `url(#${this._id('corneaGloss')})` });
    this.catchlightBig = el('ellipse', {
      cx: '14',
      cy: '-22',
      rx: '8.5',
      ry: '6.5',
      transform: 'rotate(-28 14 -22)',
      fill: '#FFFFFF',
      'fill-opacity': '0.96',
    });
    this.catchlightSmall = el('circle', { cx: '-13', cy: '8', r: '3.2', fill: '#FFFFFF', 'fill-opacity': '0.78' });

    // Startled brow & blush when poked
    this.pokedFeatures = el('g', { opacity: '0' });
    this.pokedBlushL = el('ellipse', { cx: '-48', cy: '23', rx: '14', ry: '8.5', fill: `url(#${this._id('blush')})` });
    this.pokedBlushR = el('ellipse', { cx: '48', cy: '23', rx: '14', ry: '8.5', fill: `url(#${this._id('blush')})` });
    this.pokedBrow = el('path', {
      d: 'M-32 -47 Q0 -62 32 -47',
      fill: 'none',
      stroke: '#78350F',
      'stroke-width': '5',
      'stroke-linecap': 'round',
    });
    this.pokedFeatures.append(this.pokedBlushL, this.pokedBlushR, this.pokedBrow);

    this.mouthIdle = el('path', {
      d: 'M-9 45 Q0 51 9 45',
      fill: 'none',
      stroke: '#57483F',
      'stroke-width': '3.2',
      'stroke-linecap': 'round',
    });
    this.mouthPoked = el('ellipse', {
      cx: '0',
      cy: '47',
      rx: '7.5',
      ry: '9.5',
      fill: 'none',
      stroke: '#57483F',
      'stroke-width': '3.6',
      opacity: '0',
    });

    this.eyeOpenGroup.append(
      this.socketAoEl,
      this.irisEl,
      this.irisInnerRing,
      this.irisFocusDoubleRing,
      this.pupilEl,
      this.corneaEl,
      this.catchlightBig,
      this.catchlightSmall,
      this.pokedFeatures,
      this.mouthIdle,
      this.mouthPoked
    );

    // ---- FACE LAYER 2: RESTING / NATURAL BLINK (Closed curved eye + gentle crescent feel) ----
    this.restingGroup = el('g', { opacity: '0' });
    this.restingArc = el('path', {
      d: 'M-36 -5 Q0 19 36 -5',
      fill: 'none',
      stroke: '#57483F',
      'stroke-width': '9.5',
      'stroke-linecap': 'round',
    });
    // Soft resting eyelashes in Recharge mode (subtle nod to QuietHaven Crescent)
    this.restingLashes = el('g', { stroke: '#2F6F8F', 'stroke-width': '3.2', 'stroke-linecap': 'round', opacity: '0' });
    [
      [-26, 4, -32, 14],
      [0, 10, 0, 20],
      [26, 4, 32, 14],
    ].forEach(([x1, y1, x2, y2]) => {
      this.restingLashes.append(el('line', { x1, y1, x2, y2 }));
    });
    this.restingMouthLine = el('path', {
      d: 'M-10 43 L10 43',
      fill: 'none',
      stroke: '#78716C',
      'stroke-width': '3.2',
      'stroke-linecap': 'round',
    });
    this.restingSmileMouth = el('path', {
      d: 'M-10 40 Q0 49 10 40',
      fill: 'none',
      stroke: '#57483F',
      'stroke-width': '3.4',
      'stroke-linecap': 'round',
      opacity: '0',
    });
    this.restingGroup.append(this.restingArc, this.restingLashes, this.restingMouthLine, this.restingSmileMouth);

    // ---- FACE LAYER 3: JOYFUL SQUISH / PETTING (Golden happy curved eye + blush + smile!) ----
    this.joyfulGroup = el('g', { opacity: '0' });
    this.joyBlushL = el('ellipse', { cx: '-48', cy: '21', rx: '17', ry: '10', fill: `url(#${this._id('blush')})` });
    this.joyBlushR = el('ellipse', { cx: '48', cy: '21', rx: '17', ry: '10', fill: `url(#${this._id('blush')})` });
    this.joyArcOuter = el('path', { d: 'M-40 -7 Q0 27 40 -7', fill: 'none', stroke: '#6E3B16', 'stroke-width': '13', 'stroke-linecap': 'round' });
    this.joyArcMid = el('path', { d: 'M-38 -7 Q0 25 38 -7', fill: 'none', stroke: '#F59E0B', 'stroke-width': '7', 'stroke-linecap': 'round' });
    this.joyArcCore = el('path', { d: 'M-34 -8 Q0 20 34 -8', fill: 'none', stroke: '#FEF08A', 'stroke-width': '2.4', 'stroke-linecap': 'round' });
    this.joyMouth = el('path', { d: 'M-14 29 Q0 41 14 29 Q0 51 -14 29 Z', fill: '#7F1D1D' });
    this.joyTongue = el('ellipse', { cx: '0', cy: '39', rx: '8', ry: '3.5', fill: '#F87171' });
    this.joyfulGroup.append(
      this.joyBlushL,
      this.joyBlushR,
      this.joyArcOuter,
      this.joyArcMid,
      this.joyArcCore,
      this.joyMouth,
      this.joyTongue
    );

    this.orbGroup.append(
      this.petAura,
      this.pokeAura,
      this.scleraSphere,
      this.rimBounceSphere,
      this.domeSheenEl,
      this.petHeart,
      this.pokeMark,
      this.eyeOpenGroup,
      this.restingGroup,
      this.joyfulGroup
    );

    this.shiftGroup.append(
      this.ambientGlow,
      this.ringTrack,
      this.ringArc,
      this.breathHaloRing,
      this.groundShadow,
      this.orbGroup
    );
    this.svg.append(this.shiftGroup);
  }

  setState(newState, { resetBreathTimer = false } = {}) {
    if (!STATE_META[newState]) return;
    this.state = newState;
    const meta = STATE_META[newState];

    const ringColor = newState === STATES.OPEN ? '#5E826D' : newState === STATES.FOCUS ? '#D97706' : '#60A5FA';
    this.glowStop0.setAttribute('stop-color', ringColor);
    this.glowStop1.setAttribute('stop-color', ringColor);
    this.ringArc.setAttribute('stroke', ringColor);

    // Double-ring indicator inside iris in STATE_FOCUS
    this.irisFocusDoubleRing.setAttribute('stroke-opacity', newState === STATES.FOCUS ? '0.85' : '0');

    if (newState === STATES.RECHARGE && resetBreathTimer) {
      this.rechargeStartPerf = performance.now();
    }
    if (newState === STATES.OPEN) {
      this.nextBlinkPerf = performance.now() + 2600;
    }
  }

  setIrisSkin(skinId) {
    this.irisSkin = skinId;
    const gradName =
      skinId === 'cosmic_nebula'
        ? 'cosmicIris'
        : skinId === 'mecha_gold'
        ? 'mechaIris'
        : 'amberIris';
    this.irisEl.setAttribute('fill', `url(#${this._id(gradName)})`);
    this.irisInnerRing.setAttribute('stroke', skinId === 'cosmic_nebula' ? '#7DD3FC' : '#FDE68A');
  }

  setBreathPattern(pattern) {
    this.breathPattern = pattern === '4-7-8' ? '4-7-8' : '4-4';
  }

  setRingProgress(fraction) {
    const f = clamp(fraction, 0.04, 1);
    this.ringArc.setAttribute('stroke-dashoffset', (this.ringCirc * (1 - f)).toFixed(2));
  }

  setGazeTarget(yawDeg, pitchDeg) {
    this.targetYawDeg = clamp(yawDeg, -36, 36);
    this.targetPitchDeg = clamp(pitchDeg, -32, 32);
  }

  triggerGentleSquish() {
    this.squishUntilPerf = performance.now() + 620;
  }

  setPetting(active) {
    this.isPetting = Boolean(active);
  }

  triggerPoke(direction = 1) {
    this.pokeDirection = direction >= 0 ? 1 : -1;
    this.pokedUntilPerf = performance.now() + 720;
  }

  triggerCompletionPulse() {
    this.completionPulseUntilPerf = performance.now() + 3600;
  }

  start() {
    if (this.rafId !== null) return;
    const tick = (now) => {
      this._renderFrame(now);
      this.rafId = requestAnimationFrame(tick);
    };
    this.rafId = requestAnimationFrame(tick);
  }

  stop() {
    if (this.rafId !== null) {
      cancelAnimationFrame(this.rafId);
      this.rafId = null;
    }
  }

  _renderFrame(now) {
    // 1. OLED Burn-in protection (+-2px shift every 60s)
    if (now - this.lastPixelShiftPerf >= 60000) {
      this.lastPixelShiftPerf = now;
      const opts = [-2, -1, 0, 1, 2];
      this.pixelOffset = {
        x: opts[Math.floor(Math.random() * opts.length)],
        y: opts[Math.floor(Math.random() * opts.length)],
      };
      this.shiftGroup.setAttribute('transform', `translate(${this.pixelOffset.x}, ${this.pixelOffset.y})`);
    }

    // Smooth gaze interpolation
    this.currentYawDeg += (this.targetYawDeg - this.currentYawDeg) * 0.16;
    this.currentPitchDeg += (this.targetPitchDeg - this.currentPitchDeg) * 0.16;

    const isSquished = now < this.squishUntilPerf;
    const isResting = this.state === STATES.RECHARGE;
    const isJoyful = (isSquished || this.isPetting) && !isResting;
    const isPoked = now < this.pokedUntilPerf && !isJoyful && !isResting;

    // Natural organic blinking every 4-6s in OPEN/FOCUS
    let isBlinking = false;
    if (!isResting && !isJoyful && !isPoked) {
      if (now >= this.nextBlinkPerf && this.blinkStartPerf < 0) {
        this.blinkStartPerf = now;
      }
      if (this.blinkStartPerf >= 0) {
        const dt = now - this.blinkStartPerf;
        if (dt >= this.blinkDurationMs) {
          this.blinkStartPerf = -1;
          this.nextBlinkPerf = now + 4000 + Math.random() * 2000;
        } else {
          isBlinking = Math.sin((dt / this.blinkDurationMs) * Math.PI) > 0.35;
        }
      }
    }

    // Compute float, squash, and 3D lighting shifts (exact AbyssEye.tsx physics)
    let floatY = Math.sin(now / 1000) * -6 - 3;
    let sx = 1;
    let sy = 1;
    let rotDeg = 0;

    if (isResting) {
      const breath = evaluateBreathCycle(now - this.rechargeStartPerf, this.breathPattern);
      const norm = (breath.scale - 0.72) / 0.28; // 0..1
      floatY = -norm * 9;
      sx = 1.03 - norm * 0.04;
      sy = 0.96 + norm * 0.05;

      const haloR = 88 + norm * 28;
      this.breathHaloRing.setAttribute('r', haloR.toFixed(1));
      this.breathHaloRing.setAttribute('stroke-opacity', (0.22 + norm * 0.52).toFixed(2));
      this.ringArc.setAttribute('stroke-dashoffset', (this.ringCirc * (1 - norm)).toFixed(2));
      if (this.onBreathTick) this.onBreathTick(breath);
    } else {
      this.breathHaloRing.setAttribute('stroke-opacity', '0');
    }

    if (isJoyful) {
      sx = isSquished ? 1.18 : 1.13;
      sy = isSquished ? 0.78 : 0.85;
      floatY += isSquished ? 6 : 0;
    } else if (isPoked) {
      sx = 0.90;
      sy = 1.10;
      floatY -= 8;
      rotDeg = this.pokeDirection >= 0 ? -9 : 9;
    }

    this.orbGroup.setAttribute(
      'transform',
      `translate(130, ${(124 + floatY).toFixed(2)}) rotate(${rotDeg}) scale(${sx.toFixed(3)}, ${sy.toFixed(3)})`
    );

    // Ground shadow tracks float height
    const shadowScale = clamp(1 + floatY * 0.012, 0.82, 1.06);
    this.groundShadow.setAttribute('rx', (52 * shadowScale).toFixed(1));

    // Gaze shift inside sphere
    const effYaw = clamp(isPoked ? this.currentYawDeg + this.pokeDirection * 14 : this.currentYawDeg, -45, 45);
    const effPitch = clamp(isPoked ? this.currentPitchDeg + 8 : this.currentPitchDeg, -45, 45);
    const yawNorm = effYaw / 45;
    const pitchNorm = effPitch / 45;
    const shiftX = yawNorm * 24;
    const shiftY = -pitchNorm * 22;
    const foreX = Math.max(0.76, Math.cos((effYaw * Math.PI) / 180));
    const foreY = Math.max(0.78, Math.cos((effPitch * Math.PI) / 180));

    this.clayGrad.setAttribute('cx', `${(35 - yawNorm * 12).toFixed(1)}%`);
    this.clayGrad.setAttribute('cy', `${(26 + pitchNorm * 10).toFixed(1)}%`);
    const sheenX = -26 - yawNorm * 16;
    const sheenY = -49 + pitchNorm * 12;
    this.domeSheenEl.setAttribute('cx', sheenX.toFixed(1));
    this.domeSheenEl.setAttribute('cy', sheenY.toFixed(1));
    this.domeSheenEl.setAttribute('transform', `rotate(-22 ${sheenX.toFixed(1)} ${sheenY.toFixed(1)})`);

    // Face visibility toggling
    this.petAura.setAttribute('fill-opacity', this.isPetting && !isResting ? '0.32' : '0');
    this.pokeAura.setAttribute('fill-opacity', isPoked ? '0.22' : '0');
    this.petHeart.setAttribute('opacity', this.isPetting && !isResting ? '1' : '0');
    this.pokeMark.setAttribute('opacity', isPoked ? '1' : '0');

    this.joyfulGroup.setAttribute('opacity', isJoyful ? '1' : '0');
    this.restingGroup.setAttribute('opacity', !isJoyful && (isResting || isBlinking) ? '1' : '0');
    this.eyeOpenGroup.setAttribute('opacity', !isJoyful && !isResting && !isBlinking ? '1' : '0');

    if (isResting || isBlinking) {
      this.restingArc.setAttribute('d', isBlinking ? 'M-36 -3 Q0 11 36 -3' : 'M-36 -5 Q0 19 36 -5');
      this.restingArc.setAttribute('stroke', isResting ? '#2F6F8F' : '#57483F');
      this.restingLashes.setAttribute('opacity', isResting ? '0.85' : '0');
      this.restingMouthLine.setAttribute('opacity', isResting ? '1' : '0');
      this.restingSmileMouth.setAttribute('opacity', isResting ? '0' : '1');
    } else if (!isJoyful) {
      const ix = shiftX;
      const iy = -7 + shiftY;
      this.socketAoEl.setAttribute('cx', ix.toFixed(2));
      this.socketAoEl.setAttribute('cy', iy.toFixed(2));
      this.socketAoEl.setAttribute('rx', (41 * foreX).toFixed(2));
      this.socketAoEl.setAttribute('ry', (41 * foreY).toFixed(2));

      this.irisEl.setAttribute('cx', ix.toFixed(2));
      this.irisEl.setAttribute('cy', iy.toFixed(2));
      this.irisEl.setAttribute('rx', (36.5 * foreX).toFixed(2));
      this.irisEl.setAttribute('ry', (36.5 * foreY).toFixed(2));

      this.irisInnerRing.setAttribute('cx', ix.toFixed(2));
      this.irisInnerRing.setAttribute('cy', iy.toFixed(2));
      this.irisInnerRing.setAttribute('rx', (28 * foreX).toFixed(2));
      this.irisInnerRing.setAttribute('ry', (28 * foreY).toFixed(2));

      this.irisFocusDoubleRing.setAttribute('cx', ix.toFixed(2));
      this.irisFocusDoubleRing.setAttribute('cy', iy.toFixed(2));
      this.irisFocusDoubleRing.setAttribute('rx', (40 * foreX).toFixed(2));
      this.irisFocusDoubleRing.setAttribute('ry', (40 * foreY).toFixed(2));

      const pupilR = isPoked ? 11 : 18.5;
      this.pupilEl.setAttribute('cx', ix.toFixed(2));
      this.pupilEl.setAttribute('cy', iy.toFixed(2));
      this.pupilEl.setAttribute('rx', (pupilR * foreX).toFixed(2));
      this.pupilEl.setAttribute('ry', (pupilR * foreY).toFixed(2));

      this.corneaEl.setAttribute('cx', ix.toFixed(2));
      this.corneaEl.setAttribute('cy', iy.toFixed(2));
      this.corneaEl.setAttribute('rx', (36.5 * foreX).toFixed(2));
      this.corneaEl.setAttribute('ry', (36.5 * foreY).toFixed(2));

      const cx1 = 14 + shiftX * 0.92;
      const cy1 = -22 + shiftY * 0.92;
      this.catchlightBig.setAttribute('cx', cx1.toFixed(2));
      this.catchlightBig.setAttribute('cy', cy1.toFixed(2));
      this.catchlightBig.setAttribute('rx', (8.5 * foreX).toFixed(2));
      this.catchlightBig.setAttribute('ry', (6.5 * foreY).toFixed(2));
      this.catchlightBig.setAttribute('transform', `rotate(-28 ${cx1.toFixed(2)} ${cy1.toFixed(2)})`);

      this.catchlightSmall.setAttribute('cx', (-13 + shiftX * 0.92).toFixed(2));
      this.catchlightSmall.setAttribute('cy', (8 + shiftY * 0.92).toFixed(2));

      this.pokedFeatures.setAttribute('opacity', isPoked ? '1' : '0');
      this.mouthIdle.setAttribute('opacity', isPoked ? '0' : '1');
      this.mouthPoked.setAttribute('opacity', isPoked ? '1' : '0');

      const mx = shiftX * 0.72;
      const my = shiftY * 0.65;
      this.mouthIdle.setAttribute(
        'd',
        `M${(-9 + mx).toFixed(1)} ${(45 + my).toFixed(1)} Q${mx.toFixed(1)} ${(51 + my).toFixed(1)} ${(9 + mx).toFixed(1)} ${(45 + my).toFixed(1)}`
      );
      this.mouthPoked.setAttribute('cx', mx.toFixed(1));
      this.mouthPoked.setAttribute('cy', (47 + my).toFixed(1));
    }
  }
}
