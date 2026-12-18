// Pitch, key and BPM analysis. Copied verbatim from sound-design/site/data/sample.js (the sssounding "Sample key & BPM" tool).
// Fix bugs there first, then copy again, so the two do not drift.
const AN = (function () {
  const TAU = Math.PI * 2;
  const NAMES = ["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"];
  const KK_MAJ = [6.35,2.23,3.48,2.33,4.38,4.09,2.52,5.19,2.39,3.66,2.29,2.88];
  const KK_MIN = [6.33,2.68,3.52,5.38,2.60,3.53,2.54,4.75,3.98,2.69,3.34,3.17];

  // ---- FFT (radix 2, in place). One plan per size. ----
  const plans = {};
  function plan(n) {
    if (plans[n]) return plans[n];
    const bits = Math.round(Math.log2(n)), rev = new Uint32Array(n), cs = new Float64Array(n / 2), sn = new Float64Array(n / 2);
    for (let i = 0; i < n; i++) rev[i] = (rev[i >> 1] >> 1) | ((i & 1) << (bits - 1));
    for (let i = 0; i < n / 2; i++) { cs[i] = Math.cos(TAU * i / n); sn[i] = -Math.sin(TAU * i / n); }
    return (plans[n] = function (re, im) {
      for (let i = 0; i < n; i++) { const j = rev[i]; if (j > i) { let t = re[i]; re[i] = re[j]; re[j] = t; t = im[i]; im[i] = im[j]; im[j] = t; } }
      for (let size = 2; size <= n; size <<= 1) {
        const half = size >> 1, step = n / size;
        for (let i = 0; i < n; i += size) {
          for (let j = 0, k = 0; j < half; j++, k += step) {
            const a = i + j, b = a + half, tr = re[b] * cs[k] - im[b] * sn[k], ti = re[b] * sn[k] + im[b] * cs[k];
            re[b] = re[a] - tr; im[b] = im[a] - ti; re[a] += tr; im[a] += ti;
          }
        }
      }
    });
  }
  const hann = n => { const w = new Float64Array(n); for (let i = 0; i < n; i++) w[i] = 0.5 - 0.5 * Math.cos(TAU * i / n); return w; };

  // ---- helpers ----
  const median = a => { if (!a.length) return NaN; const s = Array.from(a).sort((x, y) => x - y), m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };
  const mod = (a, n) => ((a % n) + n) % n;
  const parab = (a, b, c) => { const d = a - 2 * b + c; return d === 0 ? 0 : 0.5 * (a - c) / d; };   // vertex offset in samples, -0.5..0.5
  function decimate(x, q) {
    const M = q * 8, N = 2 * M + 1, h = new Float64Array(N), fc = 0.5 / q * 0.94;
    for (let n = 0; n < N; n++) { const m = n - M, s = m === 0 ? 2 * fc : Math.sin(TAU * fc * m) / (Math.PI * m); h[n] = s * (0.5 + 0.5 * Math.cos(Math.PI * m / (M + 1))); }
    const out = new Float32Array(Math.floor(x.length / q));
    for (let i = 0; i < out.length; i++) {
      let s = 0; const c = i * q;
      for (let j = 0; j < N; j++) { const k = c + j - M; if (k >= 0 && k < x.length) s += h[j] * x[k]; }
      out[i] = s;
    }
    return out;
  }

  // ---- pitch: YIN over the sustained part ----
  // Skips the attack, looks at up to 24 frames spread over the part that is within 35 dB of the peak, keeps the confident ones.
  async function pitch(x, sr, a4, tick) {
    const hop = Math.round(sr * 0.01), win = Math.round(sr * 0.02), nf = Math.floor((x.length - win) / hop);
    if (nf < 5) return { ok: false, why: "short" };
    const env = new Float64Array(nf); let pk = 0;
    for (let f = 0; f < nf; f++) { let s = 0; for (let i = 0; i < win; i++) { const v = x[f * hop + i]; s += v * v; } env[f] = Math.sqrt(s / win); if (env[f] > env[pk]) pk = f; }
    if (env[pk] < 1e-4) return { ok: false, why: "silent" };
    let last = pk; for (let f = pk; f < nf; f++) if (env[f] > env[pk] * 0.0178) last = f;   // 35 dB
    const t0 = pk * hop, t1 = last * hop + win, skip = Math.min(Math.round(sr * 0.08), Math.round((t1 - t0) * 0.3));
    const cfgs = [{ W: 2048, tauMax: 1500 }, { W: 1024, tauMax: 800 }];
    for (const cfg of cfgs) {
      const L = cfg.W + cfg.tauMax, starts = [];
      const a = t0 + skip, b = Math.min(t1 - Math.round(L * 0.3), x.length - L);
      if (b < a) continue;
      const n = Math.min(24, Math.max(1, Math.floor((b - a) / (cfg.W / 2)) + 1));
      for (let i = 0; i < n; i++) starts.push(n === 1 ? a : Math.round(a + (b - a) * i / (n - 1)));
      const f0s = [], confs = [];
      const tauMin = Math.max(2, Math.floor(sr / 2000));
      for (let si = 0; si < starts.length; si++) {
        const s = starts[si], W = cfg.W, tm = cfg.tauMax, d = new Float64Array(tm + 1);
        let e0 = 0; for (let j = 0; j < W; j++) e0 += x[s + j] * x[s + j];
        // d(tau) = e0 + e(tau) - 2 r(tau), with e(tau) the energy of the shifted window
        let e = e0;
        for (let tau = 1; tau <= tm; tau++) {
          e += x[s + W - 1 + tau] * x[s + W - 1 + tau] - x[s + tau - 1] * x[s + tau - 1];
          let r = 0; for (let j = 0; j < W; j++) r += x[s + j] * x[s + j + tau];
          d[tau] = Math.max(0, e0 + e - 2 * r);
        }
        const cm = new Float64Array(tm + 1); cm[0] = 1; let run = 0;
        for (let tau = 1; tau <= tm; tau++) { run += d[tau]; cm[tau] = run > 0 ? d[tau] * tau / run : 1; }
        let tau = -1;
        for (let t = tauMin; t < tm; t++) if (cm[t] < 0.15) { while (t + 1 < tm && cm[t + 1] < cm[t]) t++; tau = t; break; }
        if (tau < 0) { let bm = 2; for (let t = tauMin; t < tm; t++) if (cm[t] < bm) { bm = cm[t]; tau = t; } }
        if (tau < 2 || tau >= tm - 1) continue;
        let tf = tau + parab(cm[tau - 1], cm[tau], cm[tau + 1]);
        if (tau >= 60) {   // fractional-lag search on the raw difference, linear interpolation is accurate at low pitch
          const dd = lag => { let sum = 0; const li = Math.floor(lag), fr = lag - li; for (let j = 0; j < W; j++) { const y = x[s + j + li] * (1 - fr) + x[s + j + li + 1] * fr; const df = x[s + j] - y; sum += df * df; } return sum; };
          let bl = tf, bv = Infinity; for (let l = tau - 1.2; l <= tau + 1.2; l += 0.1) { if (l + W + 2 > L || l < 2) continue; const v = dd(l); if (v < bv) { bv = v; bl = l; } }
          const v0 = dd(bl - 0.1), v2 = dd(bl + 0.1); tf = bl + 0.1 * parab(v0, bv, v2);
        }
        f0s.push(sr / tf); confs.push(cm[tau]);
        if (si % 4 === 3 && tick) await tick(si / starts.length);
      }
      if (!f0s.length) continue;
      const good = []; for (let i = 0; i < f0s.length; i++) if (confs[i] <= 0.2) good.push(f0s[i]);
      const share = good.length / starts.length;
      if (good.length < 3 || share < 0.5) return { ok: false, why: "unclear", share, n: starts.length };
      const f = median(good), cents = good.map(g => 1200 * Math.log2(g / f)), mad = median(cents.map(Math.abs));
      if (mad > 35) return { ok: false, why: "unstable", mad, share, n: starts.length };
      const m = 69 + 12 * Math.log2(f / a4), nn = Math.round(m);
      return { ok: true, f, midi: nn, cents: (m - nn) * 100, share, mad, n: starts.length, conf: 1 - median(confs) };
    }
    return { ok: false, why: "short" };
  }

  // ---- tonal: peaks, tuning offset, chromagram, key ----
  // Peak picking on one FFT layer. Two layers, because one FFT cannot resolve semitones at 30 to 60 Hz and still
  // follow chords: a low layer (3 kHz sample rate, 2.7 s window, 0.37 Hz bins) keeps peaks from 27.5 Hz to the hand-off,
  // a high layer (11 kHz, 0.74 s window, 1.3 Hz bins) keeps everything above it up to 5 kHz. Amplitudes are absolute.
  async function layer(x, sr, fsTarget, N, hopS, scanLo, scanHi, keepLo, keepHi, tick) {
    const q = Math.max(1, Math.round(sr / fsTarget)), y = decimate(x, q), fs = sr / q, fft = plan(N), w = hann(N);
    let wsum = 0; for (let i = 0; i < N; i++) wsum += w[i];
    const nfr = Math.max(1, Math.floor((y.length - N) / hopS) + 1);
    const kLo = Math.max(3, Math.floor(scanLo * N / fs)), kHi = Math.min(N / 2 - 30, Math.ceil(scanHi * N / fs));
    const re = new Float64Array(N), im = new Float64Array(N), mag = new Float64Array(N / 2), pre = new Float64Array(N / 2 + 1);
    const frames = [], crest = []; let gmax = 0;
    for (let f = 0; f < nfr; f++) {
      const s = f * hopS; let e = 0;
      for (let i = 0; i < N; i++) { const v = s + i < y.length ? y[s + i] : 0; re[i] = v * w[i]; im[i] = 0; e += v * v; }
      fft(re, im);
      let fm = 0, sm0 = 0;
      for (let k = 0; k < N / 2; k++) { const m = Math.hypot(re[k], im[k]) * 2 / wsum; mag[k] = m; if (k >= kLo && k <= kHi) { sm0 += m; if (m > fm) fm = m; } pre[k + 1] = pre[k] + m; }
      gmax = Math.max(gmax, fm);
      if (e > 0) crest.push(fm / (sm0 / (kHi - kLo + 1) + 1e-12));
      const pk = [];
      for (let k = kLo; k <= kHi; k++) {
        const m = mag[k];
        if (m < fm * 0.01 || m < mag[k - 1] || m <= mag[k + 1] || m < mag[k - 2] || m <= mag[k + 2]) continue;
        const nb = (pre[k + 13] - pre[k - 12] - (pre[k + 3] - pre[k - 2])) / 20;
        if (m < nb * 4) continue;
        const l = Math.log(mag[k - 1] + 1e-12), c = Math.log(m + 1e-12), r = Math.log(mag[k + 1] + 1e-12);
        const fq = (k + parab(l, c, r)) * fs / N;
        if (fq >= keepLo && fq < keepHi) pk.push([fq, m]);
      }
      pk.sort((a, b) => b[1] - a[1]);
      frames.push({ fm, pk: pk.slice(0, 60) });
      if (f % 8 === 7 && tick) await tick(f / nfr);
    }
    return { frames, gmax, crest, q, N, hopS };
  }

  async function tonal(x, sr, a4, tick) {
    const T1 = tick ? (f => tick(f * 0.5)) : null, T2 = tick ? (f => tick(0.5 + f * 0.5)) : null;
    const XF = 60;   // hand-off between the layers, Hz (MY CHOICE)
    const HI = await layer(x, sr, 11025, 8192, 4096, 50, 5000, XF, 5000, T1);
    const LO = await layer(x, sr, 3000, 8192, 2048, 27.5, XF * 1.2, 27.5, XF, T2);
    const gmax = Math.max(HI.gmax, LO.gmax);
    const crest = HI.crest.length ? HI.crest : LO.crest;
    // Stability (MY CHOICE): a note is a peak that is still there, within 40 cents, in the frame before or after.
    // Glides, dives and noise bursts move further than that between frames and drop out of the chroma.
    if (HI.frames.length >= 3) HI.frames = HI.frames.map((fr, f) => {
      const nb = [HI.frames[f - 1], HI.frames[f + 1]].filter(Boolean);
      return { fm: fr.fm, pk: fr.pk.filter(([fq]) => nb.some(o => o.pk.some(([g]) => Math.abs(1200 * Math.log2(fq / g)) < 40))) };
    });
    // peaks per layer: [freq, amplitude relative to the loudest frame of either layer, frame index]
    const lay = [HI, LO].map(L => {
      const PF = [], PM = [], PT = [];
      L.frames.forEach((fr, f) => { if (fr.fm < gmax * 0.02) return; for (const [fq, m] of fr.pk) { PF.push(fq); PM.push(m / fr.fm); PT.push(f); } });
      return { PF, PM, PT, frames: L.frames };
    });
    const PF = lay[0].PF.concat(lay[1].PF), PM = lay[0].PM.concat(lay[1].PM);
    // tuning offset: weighted histogram of deviations from the equal-tempered grid, 1 cent bins, circular
    const H = new Float64Array(100);
    for (let i = 0; i < PF.length; i++) {
      if (PF[i] < 40) continue;
      const mm = 69 + 12 * Math.log2(PF[i] / a4), dv = (mm - Math.round(mm)) * 100;
      H[mod(Math.round(dv) + 50, 100)] += PM[i];
    }
    const sm = new Float64Array(100); let tot = 0;
    for (let b = 0; b < 100; b++) { let s = 0; for (let d = -8; d <= 8; d++) s += H[mod(b + d, 100)] * Math.exp(-0.5 * (d / 3) * (d / 3)); sm[b] = s; tot += H[b]; }
    let bi = 0; for (let b = 1; b < 100; b++) if (sm[b] > sm[bi]) bi = b;
    let cen = bi - 50, num = 0, den = 0;
    for (let d = -10; d <= 10; d++) { const wv = H[mod(bi + d, 100)]; num += wv * (cen + d); den += wv; }
    if (den > 0) cen = num / den;
    let near = 0; for (let d = -8; d <= 8; d++) near += H[mod(bi + d, 100)];
    const share = tot > 0 ? near / tot : 0;   // uniform scatter would give 17%
    const offset = Math.abs(cen) >= 50 || share < 0.4 ? 0 : cen;   // a scattered histogram (glides, noise) is not a tuning, so nothing is subtracted (MY CHOICE)
    // chromagram, peaks corrected by the tuning offset. Each layer gives one chroma (every frame normalised to a sum of 1,
    // low-layer peaks weighted by amplitude squared so the loudest bass note wins over a glide), then the layers are mixed.
    // Bass weight (MY CHOICE): the share of peak energy below the hand-off sets how much the low layer counts.
    // A bass-only sample (0.9 or more) gives it about 0.7; a loop with chords and a bass line (0.3 or less) about 0.1 or less.
    let eL = 0, eH = 0;
    HI.frames.forEach(fr => { if (fr.fm >= gmax * 0.02) for (const p of fr.pk) eH += p[1] * p[1]; });
    LO.frames.forEach(fr => { if (fr.fm >= gmax * 0.02) for (const p of fr.pk) eL += p[1] * p[1]; });
    const loShare = eL + eH > 0 ? eL / (eL + eH) : 0;
    const wLo = Math.min(0.8, 0.8 * Math.pow(loShare, 1.5));
    const LW = [1 - wLo, wLo], chroma = new Float64Array(12); let used = 0;
    lay.forEach((L, li) => {
      const lc = new Float64Array(12), fc = new Float64Array(12); let n = 0, lastF = -1;
      const flush = () => { let s = 0; for (let i = 0; i < 12; i++) s += fc[i]; if (s > 0) { for (let i = 0; i < 12; i++) lc[i] += fc[i] / s; n++; } fc.fill(0); };
      for (let i = 0; i < L.PF.length; i++) {
        if (L.PT[i] !== lastF) { if (lastF >= 0) flush(); lastF = L.PT[i]; }
        const mm = 69 + 12 * Math.log2(L.PF[i] / a4) - offset / 100;
        fc[mod(Math.round(mm), 12)] += Math.pow(L.PM[i], li ? 2 : 0.5);
      }
      if (lastF >= 0) flush();
      if (n) { for (let i = 0; i < 12; i++) chroma[i] += LW[li] * lc[i] / n; used = Math.max(used, n); }
    });
    let cmax = 0; for (let i = 0; i < 12; i++) cmax = Math.max(cmax, chroma[i]);
    const ch = Array.from(chroma, v => cmax > 0 ? v / cmax : 0);
    const active = ch.filter(v => v >= 0.12).length;
    const keys = [];
    const corr = prof => {
      const out = [];
      for (let k = 0; k < 12; k++) {
        let mx = 0, my = 0; for (let i = 0; i < 12; i++) { mx += ch[i]; my += prof[mod(i - k, 12)]; } mx /= 12; my /= 12;
        let sxy = 0, sxx = 0, syy = 0; for (let i = 0; i < 12; i++) { const a = ch[i] - mx, b = prof[mod(i - k, 12)] - my; sxy += a * b; sxx += a * a; syy += b * b; }
        out.push(sxx > 0 ? sxy / Math.sqrt(sxx * syy) : 0);
      }
      return out;
    };
    const cM = corr(KK_MAJ), cm = corr(KK_MIN);
    for (let k = 0; k < 12; k++) { keys.push({ root: k, minor: false, r: cM[k] }); keys.push({ root: k, minor: true, r: cm[k] }); }
    keys.sort((a, b) => b.r - a.r);
    const rel = (a, b) => a.minor !== b.minor && (a.minor ? mod(a.root + 3, 12) === b.root : mod(b.root + 3, 12) === a.root);
    const best = keys[0], second = keys[1];
    const other = keys.find(k => k !== best && !rel(k, best) && !(k.root === best.root && k.minor === best.minor));
    const margin = other ? best.r - other.r : 0;
    return { chroma: ch, keys, best, second, other, margin, relSecond: rel(best, second), offset, tuneShare: share, active, frames: used, peaks: PF.length, crest: median(crest), loShare };
  }

  // ---- tempo: log-spectral-flux onset envelope, autocorrelation, prior around 120 BPM ----
  async function tempo(x, sr, tick) {
    const q = 2, fs = sr / q, N = 512, hop = 128, fft = plan(N), w = hann(N);
    const y = new Float32Array(Math.floor(x.length / q)); for (let i = 0; i < y.length; i++) y[i] = 0.5 * (x[2 * i] + x[2 * i + 1]);
    const nfr = Math.floor((y.length - N) / hop) + 1; if (nfr < 40) return { ok: false, why: "short" };
    // 24 log-spaced bands, 40 Hz to 10 kHz
    const NB = 24, edges = []; for (let b = 0; b <= NB; b++) edges.push(Math.min(N / 2 - 1, Math.max(1, Math.round(40 * Math.pow(10000 / 40, b / NB) * N / fs))));
    for (let b = 1; b <= NB; b++) if (edges[b] <= edges[b - 1]) edges[b] = edges[b - 1] + 1;
    const re = new Float64Array(N), im = new Float64Array(N), prev = new Float64Array(NB), on = new Float64Array(nfr), BF = new Float64Array(nfr * NB);
    for (let f = 0; f < nfr; f++) {
      const s = f * hop; for (let i = 0; i < N; i++) { re[i] = y[s + i] * w[i]; im[i] = 0; }
      fft(re, im);
      for (let b = 0; b < NB; b++) {
        let e = 0, c = 0; for (let k = edges[b]; k < edges[b + 1] && k < N / 2; k++) { e += Math.hypot(re[k], im[k]); c++; }
        const L = Math.log1p(60 * e / (c || 1) / N * 4);
        if (f > 0) { const dl = L - prev[b]; if (dl > 0) BF[f * NB + b] = dl; }
        prev[b] = L;
      }
      if (f % 400 === 399 && tick) await tick(f / nfr);
    }
    // each band is scaled by its own mean flux so quiet regular parts (hats) count as much as loud ones (bass, chords)
    const bm = new Float64Array(NB); let gm = 0;
    for (let b = 0; b < NB; b++) { let s = 0; for (let f = 0; f < nfr; f++) s += BF[f * NB + b]; bm[b] = s / nfr; gm += bm[b]; }
    gm /= NB;
    for (let f = 0; f < nfr; f++) { let s = 0; for (let b = 0; b < NB; b++) s += BF[f * NB + b] / Math.max(bm[b], gm * 0.15, 1e-9); on[f] = s / NB; }
    const fps = fs / hop;
    // subtract a local mean (~0.4 s), keep the positive part, then remove the overall mean for the autocorrelation
    const lw = Math.round(fps * 0.4), cs = new Float64Array(nfr + 1); for (let i = 0; i < nfr; i++) cs[i + 1] = cs[i] + on[i];
    const env = new Float64Array(nfr); let em = 0;
    for (let i = 0; i < nfr; i++) { const a = Math.max(0, i - lw), b = Math.min(nfr, i + lw + 1); env[i] = Math.max(0, on[i] - (cs[b] - cs[a]) / (b - a)); em += env[i]; }
    em /= nfr; let r0 = 0; for (let i = 0; i < nfr; i++) { env[i] -= em; r0 += env[i] * env[i]; }
    if (!(r0 > 1e-9)) return { ok: false, why: "flat" };
    const lagLo = Math.floor(fps * 60 / 200), lagMax = Math.min(nfr >> 1, Math.round(fps * 16));
    const acf = new Float64Array(lagMax + 2);
    for (let l = 1; l <= lagMax + 1 && l < nfr; l++) { let s = 0; for (let i = 0; i + l < nfr; i++) s += env[i] * env[i + l]; acf[l] = s / (nfr - l) / (r0 / nfr); if (l % 300 === 0 && tick) await tick(1); }
    const at = lag => { const i = Math.floor(lag), fr = lag - i; return i < 1 || i + 1 > lagMax ? 0 : acf[i] * (1 - fr) + acf[i + 1] * fr; };
    const lagHi = Math.min(lagMax - 1, Math.ceil(fps * 60 / 60));
    let bl = -1, bv = -Infinity;
    for (let l = lagLo; l <= lagHi; l++) {
      if (!(acf[l] >= acf[l - 1] && acf[l] >= acf[l + 1])) continue;
      const bpm = 60 * fps / l, prior = Math.exp(-0.5 * Math.pow(Math.log2(bpm / 120) / 0.6, 2));
      const v = acf[l] * prior; if (v > bv) { bv = v; bl = l; }
    }
    if (bl < 0) return { ok: false, why: "none" };
    let lag = bl + parab(acf[bl - 1], acf[bl], acf[bl + 1]);
    // refine on longer multiples of the beat: the period shows up again at 2x, 4x, 8x, 16x
    for (let k = 2; k <= 16; k *= 2) {
      const c = lag * k; if (c > lagMax - 2) break;
      const tol = Math.max(2, c * 0.012); let pl = -1, pv = -Infinity;
      for (let l = Math.ceil(c - tol); l <= Math.floor(c + tol); l++) if (acf[l] >= acf[l - 1] && acf[l] >= acf[l + 1] && acf[l] > pv) { pv = acf[l]; pl = l; }
      if (pl < 0 || pv < 0.05) break;
      lag = (pl + parab(acf[pl - 1], acf[pl], acf[pl + 1])) / k;
    }
    const bpm = 60 * fps / lag, strength = at(lag), dur = x.length / sr;
    // pulse check on the unnormalised-by-ACF onset curve: how peaky it is, and how much stronger it is on the best beat grid than on average
    let om = 0; for (let i = 0; i < nfr; i++) om += on[i]; om /= nfr;
    let sd = 0; for (let i = 0; i < nfr; i++) sd += (on[i] - om) * (on[i] - om); sd = Math.sqrt(sd / nfr);
    let kurt = 0; if (sd > 0) { for (let i = 0; i < nfr; i++) { const z = (on[i] - om) / sd; kurt += z * z * z * z; } kurt /= nfr; }
    let attacks = 0, lastA = -1e9; { const gap = Math.round(fps * 0.12), thr = om + 3 * sd; for (let i = 1; i < nfr - 1; i++) if (on[i] > thr && on[i] >= on[i - 1] && on[i] >= on[i + 1] && i - lastA >= gap) { attacks++; lastA = i; } }
    let grid = 0; { const L = Math.max(1, Math.round(lag)); for (let ph = 0; ph < L; ph++) { let s = 0, c = 0; for (let t = ph; t < nfr; t += lag) { s += on[Math.round(t)] || 0; c++; } if (c) grid = Math.max(grid, s / c); } grid = om > 0 ? grid / om : 0; }
    const half = at(lag * 2), dbl = at(lag / 2);
    // Double-time preference (MY CHOICE): a half-time groove (kick on 1, snare on 3) has its strongest autocorrelation at the
    // slow pulse. If twice that lands in the 120 to 180 BPM dance range and the fast pulse is at least a quarter as strong,
    // report the fast one. The slow tempo and its double stay listed in the UI.
    let rb = bpm, rs = strength, rh = half, rd = dbl;
    if (bpm * 2 >= 120 && bpm * 2 <= 180 && dbl >= 0.25 * strength) { rb = bpm * 2; rs = dbl; rh = strength; rd = at(lag / 4); }
    return { ok: true, bpm: rb, strength: rs, halfStrength: rh, dblStrength: rd, fps, dur, kurt, grid, attacks, pulse: dur >= 2.5 && kurt >= 8 && grid >= 2.5 && attacks >= 4 };
  }

  return { pitch, tonal, tempo, median, NAMES, decimate };
})();
export default AN;
