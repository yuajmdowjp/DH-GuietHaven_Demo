/**
 * QuietHaven Zero-Dependency Offline QR Code SVG Renderer (ISO/IEC 18004)
 * Pure local Byte-mode QR encoder (Versions 2–5, ECC Level L) for LAN URLs up to 106 bytes.
 * Zero external requests, zero third-party scripts (strictly compliant with TC-05 CSP).
 */

// Version specs for ECC Level L: [size, totalCodewords, ecCodewordsPerBlock, alignmentCenters]
const QR_VERSIONS_L = {
  2: { size: 25, total: 44, ec: 10, align: [6, 18] },
  3: { size: 29, total: 70, ec: 15, align: [6, 22] },
  4: { size: 33, total: 100, ec: 20, align: [6, 26] },
  5: { size: 37, total: 134, ec: 26, align: [6, 30] },
};

const GF_EXP = new Uint8Array(512);
const GF_LOG = new Uint8Array(256);
(() => {
  let x = 1;
  for (let i = 0; i < 255; i += 1) {
    GF_EXP[i] = x;
    GF_LOG[x] = i;
    x <<= 1;
    if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i += 1) {
    GF_EXP[i] = GF_EXP[i - 255];
  }
})();

function gfMul(a, b) {
  if (a === 0 || b === 0) return 0;
  return GF_EXP[GF_LOG[a] + GF_LOG[b]];
}

function rsGeneratorPoly(degree) {
  let poly = new Uint8Array([1]);
  for (let i = 0; i < degree; i += 1) {
    const next = new Uint8Array(poly.length + 1);
    const root = GF_EXP[i];
    for (let j = 0; j < poly.length; j += 1) {
      next[j] ^= poly[j];
      next[j + 1] ^= gfMul(poly[j], root);
    }
    poly = next;
  }
  return poly;
}

function rsComputeRemainder(data, ecLen) {
  const gen = rsGeneratorPoly(ecLen);
  const rem = new Uint8Array(ecLen);
  for (let i = 0; i < data.length; i += 1) {
    const factor = data[i] ^ rem[0];
    for (let j = 0; j < ecLen - 1; j += 1) {
      rem[j] = rem[j + 1] ^ gfMul(gen[j + 1], factor);
    }
    rem[ecLen - 1] = gfMul(gen[ecLen], factor);
  }
  return rem;
}

function computeFormatBits(eccBits, maskId) {
  const data = (eccBits << 3) | maskId;
  let rem = data << 10;
  for (let i = 14; i >= 10; i -= 1) {
    if ((rem >> i) & 1) {
      rem ^= 0x537 << (i - 10);
    }
  }
  return ((data << 10) | rem) ^ 0x5412;
}

export function encodeQrMatrix(text) {
  const bytes = new TextEncoder().encode(String(text));
  let ver = 0;
  for (const v of [2, 3, 4, 5]) {
    const dataCap = QR_VERSIONS_L[v].total - QR_VERSIONS_L[v].ec;
    if (bytes.length + 2 <= dataCap) {
      ver = v;
      break;
    }
  }
  if (!ver) {
    throw new Error('QR payload exceeds Version 5-L capacity');
  }

  const spec = QR_VERSIONS_L[ver];
  const dataCodewords = spec.total - spec.ec;

  // Build bit stream: Mode 0100 (Byte), 8-bit char count, payload, terminator, pad bytes
  const bits = [];
  const pushBits = (val, len) => {
    for (let i = len - 1; i >= 0; i -= 1) {
      bits.push((val >> i) & 1);
    }
  };
  pushBits(0b0100, 4);
  pushBits(bytes.length, 8);
  for (const b of bytes) pushBits(b, 8);

  const maxBits = dataCodewords * 8;
  const term = Math.min(4, maxBits - bits.length);
  pushBits(0, term);
  while (bits.length % 8 !== 0) bits.push(0);

  const data = new Uint8Array(dataCodewords);
  for (let i = 0; i < bits.length / 8; i += 1) {
    let v = 0;
    for (let b = 0; b < 8; b += 1) v = (v << 1) | bits[i * 8 + b];
    data[i] = v;
  }
  const pads = [0xec, 0x11];
  for (let i = bits.length / 8, p = 0; i < dataCodewords; i += 1, p += 1) {
    data[i] = pads[p % 2];
  }

  const ec = rsComputeRemainder(data, spec.ec);
  const allCodewords = new Uint8Array(spec.total);
  allCodewords.set(data, 0);
  allCodewords.set(ec, dataCodewords);

  const N = spec.size;
  const modules = Array.from({ length: N }, () => new Uint8Array(N));
  const isFunc = Array.from({ length: N }, () => new Uint8Array(N));

  const setFunc = (r, c, dark) => {
    if (r < 0 || r >= N || c < 0 || c >= N) return;
    modules[r][c] = dark ? 1 : 0;
    isFunc[r][c] = 1;
  };

  const placeFinder = (top, left) => {
    for (let dr = -1; dr <= 7; dr += 1) {
      for (let dc = -1; dc <= 7; dc += 1) {
        const inOuter = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
        const onBorder = dr === 0 || dr === 6 || dc === 0 || dc === 6;
        const inCenter = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
        setFunc(top + dr, left + dc, inOuter && (onBorder || inCenter));
      }
    }
  };
  placeFinder(0, 0);
  placeFinder(0, N - 7);
  placeFinder(N - 7, 0);

  // Timing patterns
  for (let i = 8; i < N - 8; i += 1) {
    setFunc(6, i, i % 2 === 0);
    setFunc(i, 6, i % 2 === 0);
  }

  // Alignment patterns
  const centers = spec.align;
  for (const r of centers) {
    for (const c of centers) {
      if ((r === 6 && c === 6) || (r === 6 && c === N - 7) || (r === N - 7 && c === 6)) {
        continue;
      }
      for (let dr = -2; dr <= 2; dr += 1) {
        for (let dc = -2; dc <= 2; dc += 1) {
          const dist = Math.max(Math.abs(dr), Math.abs(dc));
          setFunc(r + dr, c + dc, dist !== 1);
        }
      }
    }
  }

  // Reserve format info & dark module
  for (let i = 0; i <= 8; i += 1) {
    if (i !== 6) {
      if (!isFunc[8][i]) setFunc(8, i, false);
      if (!isFunc[i][8]) setFunc(i, 8, false);
    }
  }
  for (let i = 0; i < 8; i += 1) {
    if (!isFunc[8][N - 1 - i]) setFunc(8, N - 1 - i, false);
    if (!isFunc[N - 1 - i][8]) setFunc(N - 1 - i, 8, false);
  }
  setFunc(N - 8, 8, true);

  // Place data bits zigzag upward/downward
  let bitIdx = 0;
  const totalBits = allCodewords.length * 8;
  let upward = true;
  for (let right = N - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < N; vert += 1) {
      const r = upward ? N - 1 - vert : vert;
      for (let j = 0; j < 2; j += 1) {
        const c = right - j;
        if (!isFunc[r][c]) {
          let dark = false;
          if (bitIdx < totalBits) {
            dark = ((allCodewords[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1) === 1;
            bitIdx += 1;
          }
          // Apply Mask 0: (r + c) % 2 === 0
          if ((r + c) % 2 === 0) dark = !dark;
          modules[r][c] = dark ? 1 : 0;
        }
      }
    }
    upward = !upward;
  }

  // Write Format Information (ECC Level L = 0b01, Mask 0 = 0b000)
  const fmt = computeFormatBits(0b01, 0);
  for (let i = 0; i <= 5; i += 1) setFunc(8, i, ((fmt >> (14 - i)) & 1) === 1);
  setFunc(8, 7, ((fmt >> 8) & 1) === 1);
  setFunc(8, 8, ((fmt >> 7) & 1) === 1);
  setFunc(7, 8, ((fmt >> 6) & 1) === 1);
  for (let i = 9; i < 15; i += 1) setFunc(14 - i, 8, ((fmt >> (14 - i)) & 1) === 1);

  for (let i = 0; i < 7; i += 1) setFunc(N - 1 - i, 8, ((fmt >> (14 - i)) & 1) === 1);
  for (let i = 7; i < 15; i += 1) setFunc(8, N - 15 + i, ((fmt >> (14 - i)) & 1) === 1);

  return modules;
}

export function renderQrSvgMarkup(text, { darkColor = '#231F1D', lightColor = '#FFFFFF' } = {}) {
  const mat = encodeQrMatrix(text);
  const N = mat.length;
  const quiet = 3;
  const full = N + quiet * 2;
  let pathD = '';
  for (let r = 0; r < N; r += 1) {
    for (let c = 0; c < N; c += 1) {
      if (mat[r][c]) {
        pathD += `M${c + quiet},${r + quiet}h1v1h-1z`;
      }
    }
  }
  return `<svg viewBox="0 0 ${full} ${full}" width="124" height="124" shape-rendering="crispEdges" role="img" aria-label="同事掃碼免碰手機留話 QR Code"><rect width="${full}" height="${full}" rx="2.5" fill="${lightColor}"/><path d="${pathD}" fill="${darkColor}"/></svg>`;
}
