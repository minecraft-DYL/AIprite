// Soundtrack for the AIprite promo (22 s, A minor, 120 BPM harmonic grid).
// Mature synth palette (detuned saw pads, filtered pluck + delay, sub bass) but
// high energy: 16th hats, 8th bass, sidechain pumping, risers, impacts and
// glitch stutters on the card cuts.
// Pure JS, no dependencies.
//   node examples/make_audio.mjs <out.wav>
import { writeFileSync } from "node:fs"

const SR = 44100
const DUR = 22
const N = Math.floor(SR * DUR)
const buf = new Float32Array(N) // dry bus
const send = new Float32Array(N) // delay send bus
const kicks = [] // for sidechain

const TAU = Math.PI * 2
const clamp = (x, a, b) => (x < a ? a : x > b ? b : x)
const midi = (n) => 440 * Math.pow(2, (n - 69) / 12)

// ---------------------------------------------------------------- dsp ----

function saw(phase) {
  return 2 * (phase % 1) - 1
}
function tri(phase) {
  return 1 - 4 * Math.abs((phase % 1) - 0.5)
}
function sine(phase) {
  return Math.sin(TAU * (phase % 1))
}
function soft(x) {
  return Math.tanh(x * 1.35)
}

function makeLP(fc) {
  let y = 0
  const a = 1 - Math.exp((-TAU * fc) / SR)
  return (x) => (y += a * (x - y))
}
// two cascaded poles: -12 dB/oct, keeps saws from sounding like a toy
function makeLP2(fc) {
  const l1 = makeLP(fc)
  const l2 = makeLP(fc)
  return (x) => l2(l1(x))
}

// ---------------------------------------------------------------- voices ----

function pad(t0, dur, freq, amp, cutoff = 800, attack = 0.25, release = 0.5) {
  const detune = [0.996, 1.0, 1.005]
  const phases = [0, 0.33, 0.71]
  const lp = makeLP2(cutoff)
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor((dur + release) * SR)
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    let env
    if (t < attack) env = t / attack
    else if (t < dur) env = 1
    else env = Math.max(0, 1 - (t - dur) / release)
    let s = 0
    for (let v = 0; v < 3; v++) {
      phases[v] += (freq * detune[v]) / SR
      s += saw(phases[v])
    }
    buf[idx] += lp(s / 3) * amp * env
  }
}

function bass(t0, dur, freq, amp = 0.22) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(dur * SR)
  let phase = 0
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const env = t < 0.008 ? t / 0.008 : Math.exp(-5.5 * (t - 0.008))
    phase += freq / SR
    buf[idx] += soft(sine(phase) * 1.3) * amp * env
  }
}

function pluck(t0, dur, freq, amp = 0.1, sendAmt = 1) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor((dur + 0.22) * SR)
  let phase = 0
  let phase2 = 0.5
  let y = 0
  let y2 = 0
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const fc = 350 + 3000 * Math.exp(-11 * t)
    const a = 1 - Math.exp((-TAU * fc) / SR)
    phase += freq / SR
    phase2 += (freq * 1.004) / SR
    const raw = tri(phase) * 0.65 + saw(phase2) * 0.35
    y += a * (raw - y)
    y2 += a * (y - y2)
    let env = t < 0.006 ? t / 0.006 : Math.exp(-6.5 * (t - 0.006))
    const rel = 0.05
    if (t > dur - rel) env *= Math.max(0, (dur - t) / rel)
    const v = y2 * amp * env
    buf[idx] += v
    send[idx] += v * sendAmt
  }
}

function kick(t0, amp = 0.42) {
  kicks.push(t0)
  const dur = 0.22
  const i0 = Math.floor(t0 * SR)
  let phase = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const f = 120 * Math.exp(-22 * t) + 42
    phase += f / SR
    buf[idx] += sine(phase) * amp * Math.exp(-14 * t)
  }
}

function noiseHit(t0, dur, amp, decay, fc = 6000, hp = false) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(dur * SR)
  const lp = makeLP(fc)
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const n = Math.random() * 2 - 1
    const v = hp ? n - lp(n) : lp(n)
    buf[idx] += v * amp * Math.exp(-decay * t)
  }
}

function clap(t0, amp = 0.12) {
  noiseHit(t0, 0.09, amp, 40, 5000)
  noiseHit(t0 + 0.012, 0.07, amp * 0.7, 55, 5200)
  noiseHit(t0 + 0.026, 0.06, amp * 0.5, 70, 5400)
}

function whoosh(t0, amp = 0.15) {
  const dur = 0.55
  const i0 = Math.floor(t0 * SR)
  let y = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const p = t / dur
    const fc = 250 + 2400 * Math.sin(Math.PI * Math.min(1, p * 1.1))
    const a = 1 - Math.exp((-TAU * fc) / SR)
    const n = Math.random() * 2 - 1
    y += a * (n - y)
    buf[idx] += (n - y) * amp * Math.sin(Math.PI * p) ** 1.4 * 2
  }
}

// rising noise + tone sweep, one second before a cut
function riser(t0, dur = 1.0, amp = 0.1) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(dur * SR)
  let y = 0
  let phase = 0
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const p = i / len
    const fc = 300 + 6000 * p * p
    const a = 1 - Math.exp((-TAU * fc) / SR)
    const n = Math.random() * 2 - 1
    y += a * (n - y)
    const hp = n - y
    phase += (220 + 1100 * p) / SR
    const env = p * p
    buf[idx] += (hp * 0.75 + sine(phase) * 0.25) * amp * env
  }
}

// sub boom + noise crack on a cut
function impact(t0, amp = 0.5) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(0.6 * SR)
  let phase = 0
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const f = 95 * Math.exp(-7 * t) + 28
    phase += f / SR
    buf[idx] += sine(phase) * amp * Math.exp(-6 * t)
  }
  noiseHit(t0, 0.18, amp * 0.35, 22, 3500)
}

// gated stutter with rising blips: glitch hit on card cuts
function stutter(t0, dur = 0.28, steps = 5, amp = 0.1) {
  const step = dur / steps
  for (let s = 0; s < steps; s++) {
    const st = t0 + s * step
    noiseHit(st, step * 0.7, amp * (1 - s * 0.08), 45, 8000, true)
    pluck(st, step * 0.5, midi(84 + s * 2), amp * 0.55, 0.4)
  }
}

// ---------------------------------------------------------------- harmony ----

const CHORDS = [
  { root: midi(45), tones: [midi(57), midi(60), midi(64), midi(67)] }, // Am9
  { root: midi(41), tones: [midi(53), midi(57), midi(60), midi(64)] }, // Fmaj7
  { root: midi(48), tones: [midi(55), midi(59), midi(62), midi(64)] }, // Cmaj7
  { root: midi(43), tones: [midi(55), midi(59), midi(62), midi(64)] }, // G6
]

const BAR = 2

const MELODY = [
  [0.0, 0.42, 69], [0.5, 0.42, 72], [1.0, 0.85, 76],
  [2.0, 0.42, 65], [2.5, 0.42, 69], [3.0, 0.85, 72],
  [4.0, 0.42, 76], [4.5, 0.42, 79], [5.0, 1.0, 83],
  [6.0, 0.42, 74], [6.5, 0.42, 76], [7.0, 1.0, 79],
  [8.0, 0.42, 72], [8.5, 0.42, 76], [9.0, 0.85, 81],
  [10.0, 0.42, 69], [10.5, 0.42, 72], [11.0, 0.85, 76],
  [12.0, 0.42, 79], [12.5, 0.42, 83], [13.0, 1.0, 84],
  [14.0, 0.42, 76], [14.5, 0.42, 79], [15.0, 1.1, 81],
]

// ---------------------------------------------------------------- score ----

for (let bar = 0; bar < 11; bar++) {
  const ch = CHORDS[bar % 4]
  const t0 = bar * BAR
  const energy = bar >= 6 && bar <= 8 ? 1 : bar >= 3 ? 0.7 : bar >= 1 ? 0.45 : 0

  // pad, filter opening across the whole piece
  const cutoff = 560 + bar * 60
  for (const f of ch.tones) pad(t0, BAR * 0.98, f, 0.05, Math.min(cutoff, 1250))

  if (bar === 0) continue

  // bass: 8ths, octave jump on the offbeat for drive
  for (let e = 0; e < 8; e++) {
    const f = e % 4 === 3 ? ch.root * 2 : ch.root
    bass(t0 + e * 0.25, 0.2, f, e % 2 === 0 ? 0.23 : 0.15)
  }

  // drums: four on the floor once the energy lifts
  kick(t0, 0.4)
  kick(t0 + 1.0, 0.36)
  if (energy >= 0.7) {
    kick(t0 + 0.5, 0.3)
    kick(t0 + 1.5, 0.3)
  }
  if (energy >= 0.45) {
    clap(t0 + 0.5, 0.1)
    clap(t0 + 1.5, 0.1)
  }

  // hats: 8ths early, 16ths when hot
  if (energy > 0) {
    const div = energy >= 0.7 ? 16 : 8
    for (let s = 0; s < div; s++) {
      const off = s / div
      const amp = s % 2 === 0 ? 0.03 : 0.017
      noiseHit(t0 + off * 2, 0.04, amp, 80, 9500, true)
    }
  }

  // arp: 8th-note chord tones, sits under the melody
  if (energy >= 0.45) {
    for (let e = 0; e < 8; e++) {
      const f = ch.tones[e % 4] * (e >= 4 ? 2 : 1)
      pluck(t0 + e * 0.25, 0.16, f, 0.035, 0.6)
    }
  }

  // ending: drums drop, long pad + shimmer
  if (bar === 10) {
    for (const f of [ch.tones[0], ch.tones[1], ch.tones[2], ch.tones[3] * 2]) {
      pad(t0, 3.2, f, 0.045, 1050, 0.05, 1.5)
    }
  }
}

// melody from 2 s
for (const [off, dur, n] of MELODY) pluck(2.0 + off, dur, midi(n), 0.08)

// effects: risers into every cut, impacts on the cut
for (const t of [6.0, 12.0, 18.0]) riser(t - 1.0, 1.0, 0.09)
for (const t of [2.0, 6.0, 12.0, 18.0]) impact(t, t === 18 ? 0.55 : 0.4)
for (const t of [2.0, 6.0, 12.0, 18.0]) whoosh(t - 0.12, 0.13)

// card cuts: stutter glitch on 12 / 14 / 16
for (const t of [12.0, 14.0, 16.0]) {
  stutter(t, 0.26, 5, 0.09)
  kick(t, 0.3)
}

// last-bar sparkle
for (let k = 0; k < 8; k++) {
  pluck(18.2 + k * 0.2, 0.1, midi(84 + (k % 4) * 3), 0.045, 1.2)
}

// ---------------------------------------------------------------- delay ----

const delaySamples = Math.floor(0.375 * SR)
const fb = 0.4
const wet = 0.3
const dlp = makeLP2(2800)
for (let i = 0; i < N; i++) {
  const d = i - delaySamples
  if (d >= 0) send[i] += dlp(send[d]) * fb
  buf[i] += (d >= 0 ? send[d] : 0) * wet
}

// ---------------------------------------------------------------- master ----

// sidechain: duck everything briefly after each kick (pumping)
const duckLen = Math.floor(0.11 * SR)
for (const kt of kicks) {
  const i0 = Math.floor(kt * SR)
  for (let i = 0; i < duckLen; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const p = i / duckLen
    buf[idx] *= 0.55 + 0.45 * p * p
  }
}

for (let i = 0; i < N; i++) {
  const t = i / SR
  let g = 1
  if (t < 0.1) g = t / 0.1
  if (t > DUR - 1.5) g = Math.max(0, (DUR - t) / 1.5)
  buf[i] = soft(buf[i]) * g
}

let peak = 0
for (let i = 0; i < N; i++) peak = Math.max(peak, Math.abs(buf[i]))
const gain = peak > 0 ? 0.9 / peak : 1
const pcm = Buffer.alloc(N * 2)
for (let i = 0; i < N; i++) {
  pcm.writeInt16LE(Math.round(clamp(buf[i] * gain, -1, 1) * 32767), i * 2)
}

const header = Buffer.alloc(44)
header.write("RIFF", 0)
header.writeUInt32LE(36 + pcm.length, 4)
header.write("WAVE", 8)
header.write("fmt ", 12)
header.writeUInt32LE(16, 16)
header.writeUInt16LE(1, 20)
header.writeUInt16LE(1, 22)
header.writeUInt32LE(SR, 24)
header.writeUInt32LE(SR * 2, 28)
header.writeUInt16LE(2, 32)
header.writeUInt16LE(16, 34)
header.write("data", 36)
header.writeUInt32LE(pcm.length, 40)

const out = process.argv[2] || "promo_audio.wav"
writeFileSync(out, Buffer.concat([header, pcm]))
console.log(`wrote ${out} (${DUR}s, peak gain ${gain.toFixed(2)}, kicks ${kicks.length})`)
