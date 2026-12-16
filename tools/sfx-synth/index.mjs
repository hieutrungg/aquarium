#!/usr/bin/env node
// Synthesises the ambient loops (no audio tools on this machine): seeded, mono 16-bit WAV with a
// `smpl` loop chunk so Godot's importer loops them seamlessly ("Detect From WAV").
// Usage: node sfx-synth/index.mjs <outDir>
import fs from 'node:fs';
import path from 'node:path';

const RATE = 22050;
const SECONDS = 8;
const FADE = RATE / 2; // crossfade tail into head so the loop point is inaudible

function rng(seed) {
  let s = seed >>> 0;
  return () => ((s = (s * 1664525 + 1013904223) >>> 0) / 2 ** 32);
}

function onePole(cutoff) {
  const a = Math.exp(-2 * Math.PI * cutoff / RATE);
  let y = 0;
  return (x) => (y = (1 - a) * x + a * y);
}

/** Adds a decaying sine blip with a pitch glide (bubble "bloop"). */
function blip(buf, at, f0, f1, len, amp) {
  let phase = 0;
  for (let i = 0; i < len && at + i < buf.length; i++) {
    const t = i / len;
    phase += 2 * Math.PI * (f0 + (f1 - f0) * t) / RATE;
    buf[at + i] += Math.sin(phase) * amp * Math.exp(-5 * t) * Math.min(1, i / 40);
  }
}

const voices = {
  // Low gurgling flow: lowpassed noise, slow swell, a few soft blips.
  water(rand, n) {
    const out = new Float32Array(n);
    const lp = onePole(380);
    const lp2 = onePole(900);
    for (let i = 0; i < n; i++) {
      const swell = 0.75 + 0.25 * Math.sin(2 * Math.PI * i / n * 3) * Math.sin(2 * Math.PI * i / n * 5);
      out[i] = (lp(rand() * 2 - 1) * 2.2 + lp2(rand() * 2 - 1) * 0.5) * swell * 0.55;
    }
    for (let k = 0; k < 14; k++) {
      blip(out, Math.floor(rand() * n), 180 + rand() * 260, 260 + rand() * 400, Math.floor(RATE * (0.05 + rand() * 0.08)), 0.05);
    }
    return out;
  },
  // Aerator: bright bloops rising in pitch, irregular clusters, faint fizz.
  bubbles(rand, n) {
    const out = new Float32Array(n);
    const hp = onePole(3000);
    for (let i = 0; i < n; i++) {
      out[i] = hp(rand() * 2 - 1) * 0.03;
    }
    let at = 0;
    while (at < n) {
      const f = 500 + rand() * 900;
      blip(out, at, f, f * (1.6 + rand() * 0.8), Math.floor(RATE * (0.025 + rand() * 0.04)), 0.12 + rand() * 0.1);
      at += Math.floor(RATE * (rand() < 0.7 ? 0.04 + rand() * 0.12 : 0.3 + rand() * 0.5));
    }
    return out;
  },
  // Rain on a balcony: band-limited hiss plus random drop ticks.
  rain(rand, n) {
    const out = new Float32Array(n);
    const lp = onePole(5200);
    const hp = onePole(500);
    for (let i = 0; i < n; i++) {
      const x = lp(rand() * 2 - 1);
      out[i] = (x - hp(x)) * 0.45;
    }
    for (let k = 0; k < n / RATE * 40; k++) {
      const at = Math.floor(rand() * n);
      const len = Math.floor(RATE * 0.006);
      const amp = 0.05 + rand() * 0.15;
      for (let i = 0; i < len && at + i < n; i++) out[at + i] += (rand() * 2 - 1) * amp * (1 - i / len);
    }
    return out;
  },
};

/** Renders n + FADE samples and folds the tail over the head for a seamless loop. */
function loop(voice, seed) {
  const n = RATE * SECONDS;
  const raw = voices[voice](rng(seed), n + FADE);
  const out = raw.slice(0, n);
  for (let i = 0; i < FADE; i++) {
    const t = i / FADE;
    out[i] = raw[n + i] * (1 - t) + raw[i] * t;
  }
  let peak = 0;
  for (const v of out) peak = Math.max(peak, Math.abs(v));
  const gain = 0.5 / (peak || 1);
  return out.map((v) => v * gain);
}

export function wav(samples) {
  const data = Buffer.alloc(samples.length * 2);
  samples.forEach((v, i) => data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, v)) * 32767), i * 2));
  const fmt = Buffer.alloc(24);
  fmt.write('fmt ', 0); fmt.writeUInt32LE(16, 4); fmt.writeUInt16LE(1, 8); fmt.writeUInt16LE(1, 10);
  fmt.writeUInt32LE(RATE, 12); fmt.writeUInt32LE(RATE * 2, 16); fmt.writeUInt16LE(2, 20); fmt.writeUInt16LE(16, 22);
  // smpl chunk: one forward loop over the whole file.
  const smpl = Buffer.alloc(8 + 36 + 24);
  smpl.write('smpl', 0); smpl.writeUInt32LE(60, 4); smpl.writeUInt32LE(1, 8 + 28);
  smpl.writeUInt32LE(0, 44 + 4); smpl.writeUInt32LE(0, 44 + 8); smpl.writeUInt32LE(samples.length - 1, 44 + 12);
  const head = Buffer.alloc(12);
  const dataHead = Buffer.alloc(8);
  dataHead.write('data', 0); dataHead.writeUInt32LE(data.length, 4);
  head.write('RIFF', 0); head.writeUInt32LE(4 + fmt.length + smpl.length + 8 + data.length, 4); head.write('WAVE', 8);
  return Buffer.concat([head, fmt, smpl, dataHead, data]);
}

if (import.meta.url === `file:///${process.argv[1].replace(/\\/g, '/')}` || process.argv[1].endsWith('index.mjs')) {
  const outDir = process.argv[2];
  if (!outDir) { console.error('usage: sfx-synth <outDir>'); process.exit(1); }
  fs.mkdirSync(outDir, { recursive: true });
  [['water', 11], ['bubbles', 23], ['rain', 37]].forEach(([voice, seed]) => {
    const samples = loop(voice, seed);
    const file = path.join(outDir, `${voice}.wav`);
    fs.writeFileSync(file, wav(samples));
    // Self-check: loop seam stays continuous (no click larger than typical sample steps).
    const seam = Math.abs(samples[0] - samples[samples.length - 1]);
    if (seam > 0.25) throw new Error(`${voice} loop seam jump ${seam}`);
    console.log(file, samples.length, 'samples');
  });
}
