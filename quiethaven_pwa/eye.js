/**
 * QuietHaven × AbyssGaze — 60fps Pure-Black OLED Vector Eye Engine
 * Renders the 3-State emotional companion eye with:
 * - STATE_OPEN (#4ADE80): Natural 4–6s organic blink & warm catchlight
 * - STATE_FOCUS (#FF6B35): Concentric double-ring watchful guardian eye
 * - STATE_RECHARGE (#60A5FA): Closed crescent eyelashes + 4s/4s breathing halo
 * - OLED burn-in protection (+-2px shift every 60s)
 * - Gentle interactive squish reaction (0 dB silent, tactile delight)
 */

import { STATES, STATE_META, evaluateBreathCycle } from './fsm.js';

const SVG_NS = 'http://www.w3.org/2000/svg';

function el(tag, attrs = {}) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs)) {
    node.setAttribute(k, String(v));
  }
  return node;
}

export class AbyssEyeRenderer {
  /**
   * @param {SVGElement} svgElement - Target <svg viewBox="0 0 320 320">
   * @param {object} [options]
   * @param {(breathInfo: {phase:string,label:string,progress:number,scale:number}) => void} [options.onBreathTick]
   */
  constructor(svgElement, options = {}) {
    this.svg = svgElement;
    this.onBreathTick = options.onBreathTick || null;
    this.state = STATES.OPEN;
    this.breathPattern = '4-4';
    this.rechargeStartPerf = performance.now();

    // Blink scheduler for STATE_OPEN (every 4-6 seconds)
    this.nextBlinkPerf = performance.now() + 3600;
    this.blinkStartPerf = -1;
    this.blinkDurationMs = 190;

    // Gentle squish when tapped
    this.squishUntilPerf = -1;

    // OLED Burn-in pixel shift (+-2px every 60s)
    this.lastPixelShiftPerf = performance.now();
    this.pixelOffset = { x: 0, y: 0 };

    // Countdown completion soft pulse
    this.completionPulseUntilPerf = -1;

    this.rafId = null;
    this._buildScene();
  }

  _buildScene() {
    this.svg.setAttribute('viewBox', '0 0 320 320');
    this.svg.innerHTML = '';

    const defs = el('defs');

    // Soft radial ambient glow (pure #000000 outside)
    const haloGrad = el('radialGradient', { id: 'qhHaloGrad', cx: '50%', cy: '50%', r: '50%' });
    this.haloStop0 = el('stop', { offset: '0%', 'stop-color': '#4ADE80', 'stop-opacity': '0.32' });
    this.haloStop1 = el('stop', { offset: '55%', 'stop-color': '#4ADE80', 'stop-opacity': '0.10' });
    this.haloStop2 = el('stop', { offset: '100%', 'stop-color': '#000000', 'stop-opacity': '0' });
    haloGrad.append(this.haloStop0, this.haloStop1, this.haloStop2);

    // SVG glow filter kept subtle for OLED contrast
    const glowFilter = el('filter', { id: 'qhSoftGlow', x: '-30%', y: '-30%', width: '160%', height: '160%' });
    const blur = el('feGaussianBlur', { stdDeviation: '4.5', result: 'blur' });
    const merge = el('feMerge');
    merge.append(el('feMergeNode', { in: 'blur' }), el('feMergeNode', { in: 'SourceGraphic' }));
    glowFilter.append(blur, merge);

    defs.append(haloGrad, glowFilter);
    this.svg.append(defs);

    // Root pixel-shift group (OLED burn-in protection +-2px)
    this.shiftGroup = el('g', { id: 'qhShiftGroup', transform: 'translate(0, 0)' });

    // Ambient Halo Circle
    this.ambientHalo = el('circle', {
      cx: '160',
      cy: '160',
      r: '116',
      fill: 'url(#qhHaloGrad)',
    });

    // Outer Breathing Guide Ring (especially prominent in STATE_RECHARGE)
    this.breathOuterRing = el('circle', {
      cx: '160',
      cy: '160',
      r: '108',
      fill: 'none',
      stroke: '#60A5FA',
      'stroke-width': '2',
      'stroke-opacity': '0',
      'stroke-dasharray': '6 6',
    });

    this.breathSolidRing = el('circle', {
      cx: '160',
      cy: '160',
      r: '94',
      fill: 'none',
      stroke: '#60A5FA',
      'stroke-width': '2.5',
      'stroke-opacity': '0',
    });

    // Character body transform group (floating + squish)
    this.eyeGroup = el('g', {
      id: 'qhEyeGroup',
      transform: 'translate(160, 160)',
      filter: 'url(#qhSoftGlow)',
    });

    // ---- STATE_OPEN GROUP (Mint Green cute rounded eye + natural blink) ----
    this.openGroup = el('g', { opacity: '1' });
    this.openOutline = el('path', {
      d: 'M -74 0 Q 0 -58 74 0 Q 0 58 -74 0 Z',
      fill: '#021209',
      stroke: '#4ADE80',
      'stroke-width': '5.5',
      'stroke-linejoin': 'round',
    });
    this.openIris = el('circle', {
      cx: '0',
      cy: '0',
      r: '32',
      fill: '#4ADE80',
      'fill-opacity': '0.24',
      stroke: '#4ADE80',
      'stroke-width': '3.5',
    });
    this.openPupil = el('circle', {
      cx: '0',
      cy: '0',
      r: '16',
      fill: '#4ADE80',
    });
    this.openCatchlight1 = el('circle', { cx: '-10', cy: '-10', r: '6.5', fill: '#ECFDF5' });
    this.openCatchlight2 = el('circle', { cx: '11', cy: '10', r: '3', fill: '#ECFDF5', 'fill-opacity': '0.8' });
    // Friendly subtle lower cheek smile arc & sun tiny rays
    this.openBlinkLid = el('path', {
      d: 'M -70 2 Q 0 26 70 2',
      fill: 'none',
      stroke: '#4ADE80',
      'stroke-width': '6',
      'stroke-linecap': 'round',
      opacity: '0',
    });
    this.openSunRays = el('g', { stroke: '#4ADE80', 'stroke-width': '2.8', 'stroke-linecap': 'round', opacity: '0.45' });
    [
      [0, -68, 0, -56],
      [-52, -48, -43, -40],
      [52, -48, 43, -40],
    ].forEach(([x1, y1, x2, y2]) => {
      this.openSunRays.append(el('line', { x1, y1, x2, y2 }));
    });
    this.openGroup.append(
      this.openSunRays,
      this.openOutline,
      this.openIris,
      this.openPupil,
      this.openCatchlight1,
      this.openCatchlight2,
      this.openBlinkLid
    );

    // ---- STATE_FOCUS GROUP (Neon Orange double-ring guardian eye matching slides) ----
    this.focusGroup = el('g', { opacity: '0' });
    this.focusOuterAura = el('circle', {
      cx: '0',
      cy: '0',
      r: '96',
      fill: 'none',
      stroke: '#FF6B35',
      'stroke-width': '1.5',
      'stroke-opacity': '0.25',
      'stroke-dasharray': '4 8',
    });
    // Radial guardian ticks (top & bottom matching slide hand-drawn illustration)
    this.focusTicks = el('g', { stroke: '#FF6B35', 'stroke-width': '3', 'stroke-linecap': 'round', opacity: '0.7' });
    [
      [0, -64, 0, -76],
      [-32, -56, -38, -67],
      [32, -56, 38, -67],
      [0, 64, 0, 76],
      [-32, 56, -38, 67],
      [32, 56, 38, 67],
    ].forEach(([x1, y1, x2, y2]) => {
      this.focusTicks.append(el('line', { x1, y1, x2, y2 }));
    });
    this.focusEyeFrame = el('path', {
      d: 'M -76 0 Q 0 -54 76 0 Q 0 54 -76 0 Z',
      fill: '#140803',
      stroke: '#FF6B35',
      'stroke-width': '6',
      'stroke-linejoin': 'round',
    });
    this.focusConcentricOuter = el('circle', {
      cx: '0',
      cy: '0',
      r: '34',
      fill: 'none',
      stroke: '#FF6B35',
      'stroke-width': '5.5',
    });
    this.focusConcentricInner = el('circle', {
      cx: '0',
      cy: '0',
      r: '15.5',
      fill: '#FF6B35',
    });
    this.focusCatchlight = el('circle', {
      cx: '-5.5',
      cy: '-5.5',
      r: '4',
      fill: '#FFF7ED',
      'fill-opacity': '0.9',
    });
    this.focusGroup.append(
      this.focusOuterAura,
      this.focusTicks,
      this.focusEyeFrame,
      this.focusConcentricOuter,
      this.focusConcentricInner,
      this.focusCatchlight
    );

    // ---- STATE_RECHARGE GROUP (Mist Blue closed crescent eyelashes + 4s/4s breath) ----
    this.rechargeGroup = el('g', { opacity: '0' });
    this.rechargeArc = el('path', {
      d: 'M -68 -8 Q 0 42 68 -8',
      fill: 'none',
      stroke: '#60A5FA',
      'stroke-width': '7.5',
      'stroke-linecap': 'round',
    });
    // Delicate resting eyelashes matching slide artwork (pdf0_p3_i14_X104.png)
    this.rechargeLashes = el('g', {
      stroke: '#60A5FA',
      'stroke-width': '4.5',
      'stroke-linecap': 'round',
    });
    [
      [-50, 7, -60, 22],
      [-26, 17, -31, 34],
      [0, 20, 0, 38],
      [26, 17, 31, 34],
      [50, 7, 60, 22],
    ].forEach(([x1, y1, x2, y2]) => {
      this.rechargeLashes.append(el('line', { x1, y1, x2, y2 }));
    });
    this.rechargeGroup.append(this.rechargeArc, this.rechargeLashes);

    // Happy squish overlay arc (tactile tap delight)
    this.joyfulArc = el('path', {
      d: 'M -56 8 Q 0 -32 56 8',
      fill: 'none',
      stroke: '#4ADE80',
      'stroke-width': '7.5',
      'stroke-linecap': 'round',
      opacity: '0',
    });

    this.eyeGroup.append(this.openGroup, this.focusGroup, this.rechargeGroup, this.joyfulArc);
    this.shiftGroup.append(this.ambientHalo, this.breathOuterRing, this.breathSolidRing, this.eyeGroup);
    this.svg.append(this.shiftGroup);
  }

  setState(newState, { resetBreathTimer = false } = {}) {
    if (!STATE_META[newState]) return;
    this.state = newState;
    const meta = STATE_META[newState];

    this.haloStop0.setAttribute('stop-color', meta.oledHex);
    this.haloStop1.setAttribute('stop-color', meta.oledHex);
    this.joyfulArc.setAttribute('stroke', meta.oledHex);

    this.openGroup.setAttribute('opacity', newState === STATES.OPEN ? '1' : '0');
    this.focusGroup.setAttribute('opacity', newState === STATES.FOCUS ? '1' : '0');
    this.rechargeGroup.setAttribute('opacity', newState === STATES.RECHARGE ? '1' : '0');

    if (newState === STATES.RECHARGE && resetBreathTimer) {
      this.rechargeStartPerf = performance.now();
    }
    if (newState === STATES.OPEN) {
      this.nextBlinkPerf = performance.now() + 2200;
    }
  }

  setBreathPattern(pattern) {
    this.breathPattern = pattern === '4-7-8' ? '4-7-8' : '4-4';
  }

  triggerGentleSquish() {
    this.squishUntilPerf = performance.now() + 480;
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
    // 1. OLED Burn-in protection: smooth +-2px shift every 60s (FR-08)
    if (now - this.lastPixelShiftPerf >= 60000) {
      this.lastPixelShiftPerf = now;
      const options = [-2, -1, 0, 1, 2];
      this.pixelOffset = {
        x: options[Math.floor(Math.random() * options.length)],
        y: options[Math.floor(Math.random() * options.length)],
      };
      this.shiftGroup.setAttribute('transform', `translate(${this.pixelOffset.x}, ${this.pixelOffset.y})`);
    }

    // 2. Gentle squish multiplier when user taps mascot
    let sx = 1;
    let sy = 1;
    const isSquished = now < this.squishUntilPerf;
    if (isSquished) {
      const t = (this.squishUntilPerf - now) / 480;
      const wave = Math.sin(t * Math.PI);
      sx = 1 + 0.14 * wave;
      sy = 1 - 0.16 * wave;
    }

    // 3. Per-state soothing 60fps animation
    if (this.state === STATES.OPEN) {
      const floatY = Math.sin(now / 1100) * 4;
      this.eyeGroup.setAttribute('transform', `translate(160, ${(160 + floatY).toFixed(2)}) scale(${sx.toFixed(3)}, ${sy.toFixed(3)})`);

      // Natural organic blink every 4-6s
      if (now >= this.nextBlinkPerf && this.blinkStartPerf < 0) {
        this.blinkStartPerf = now;
      }
      if (this.blinkStartPerf >= 0) {
        const dt = now - this.blinkStartPerf;
        if (dt >= this.blinkDurationMs) {
          this.blinkStartPerf = -1;
          this.nextBlinkPerf = now + 4000 + Math.random() * 2000;
          this.openOutline.setAttribute('opacity', '1');
          this.openIris.setAttribute('opacity', '1');
          this.openPupil.setAttribute('opacity', '1');
          this.openCatchlight1.setAttribute('opacity', '1');
          this.openCatchlight2.setAttribute('opacity', '0.8');
          this.openBlinkLid.setAttribute('opacity', '0');
        } else {
          // Smooth mid-blink closed arc
          const blinkPhase = Math.sin((dt / this.blinkDurationMs) * Math.PI);
          const closed = blinkPhase > 0.45;
          this.openOutline.setAttribute('opacity', closed ? '0' : '1');
          this.openIris.setAttribute('opacity', closed ? '0' : '1');
          this.openPupil.setAttribute('opacity', closed ? '0' : '1');
          this.openCatchlight1.setAttribute('opacity', closed ? '0' : '1');
          this.openCatchlight2.setAttribute('opacity', closed ? '0' : '0.8');
          this.openBlinkLid.setAttribute('opacity', closed ? '1' : '0');
        }
      }

      if (isSquished && this.state === STATES.OPEN) {
        this.joyfulArc.setAttribute('opacity', '0');
      }

      const haloR = 112 + Math.sin(now / 1200) * 5;
      this.ambientHalo.setAttribute('r', haloR.toFixed(1));
      this.breathOuterRing.setAttribute('stroke-opacity', '0');
      this.breathSolidRing.setAttribute('stroke-opacity', '0');
    } else if (this.state === STATES.FOCUS) {
      // Calm guardian rhythmic watchfulness (not frantic)
      const pulse = Math.sin(now / 1400);
      const floatY = pulse * 2.5;
      const gazeShiftX = Math.sin(now / 2800) * 3.5;
      const pupilR = 15 + pulse * 1.4;
      this.eyeGroup.setAttribute('transform', `translate(160, ${(160 + floatY).toFixed(2)}) scale(${sx.toFixed(3)}, ${sy.toFixed(3)})`);
      this.focusConcentricOuter.setAttribute('cx', gazeShiftX.toFixed(2));
      this.focusConcentricInner.setAttribute('cx', gazeShiftX.toFixed(2));
      this.focusConcentricInner.setAttribute('r', pupilR.toFixed(2));
      this.focusCatchlight.setAttribute('cx', (gazeShiftX - 5.5).toFixed(2));

      this.focusOuterAura.setAttribute('transform', `rotate(${((now / 90) % 360).toFixed(1)})`);
      this.ambientHalo.setAttribute('r', (118 + pulse * 6).toFixed(1));
      this.breathOuterRing.setAttribute('stroke-opacity', '0');
      this.breathSolidRing.setAttribute('stroke-opacity', '0');
    } else if (this.state === STATES.RECHARGE) {
      const elapsed = now - this.rechargeStartPerf;
      const breath = evaluateBreathCycle(elapsed, this.breathPattern);

      // Smooth sine-eased ring radius for 4s inhale / 4s exhale
      const ringRadius = 80 + (breath.scale - 0.72) / 0.28 * 44; // 80px -> 124px
      const outerR = ringRadius + 14;
      const completionFlash = now < this.completionPulseUntilPerf
        ? (0.45 + 0.45 * Math.abs(Math.sin((now / 600) * Math.PI)))
        : 0;

      const eyeFloatY = -(breath.scale - 0.85) * 14;
      const eyeScale = 0.96 + (breath.scale - 0.72) * 0.22;
      this.eyeGroup.setAttribute(
        'transform',
        `translate(160, ${(160 + eyeFloatY).toFixed(2)}) scale(${(eyeScale * sx).toFixed(3)}, ${(eyeScale * sy).toFixed(3)})`
      );

      this.breathSolidRing.setAttribute('r', ringRadius.toFixed(2));
      this.breathSolidRing.setAttribute(
        'stroke-opacity',
        Math.min(1, 0.35 + (breath.scale - 0.72) * 1.4 + completionFlash * 0.4).toFixed(2)
      );
      this.breathOuterRing.setAttribute('r', outerR.toFixed(2));
      this.breathOuterRing.setAttribute(
        'stroke-opacity',
        Math.min(0.85, 0.16 + (breath.scale - 0.72) * 0.9 + completionFlash * 0.4).toFixed(2)
      );

      this.ambientHalo.setAttribute('r', (105 + (breath.scale - 0.72) * 115).toFixed(1));
      this.haloStop0.setAttribute('stop-opacity', (0.24 + (breath.scale - 0.72) * 0.65).toFixed(2));

      if (this.onBreathTick) {
        this.onBreathTick(breath);
      }
    }
  }
}
