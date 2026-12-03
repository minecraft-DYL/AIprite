// Chiptune soundtrack for the AIprite promo (22 s, 120 BPM, A minor).
// Pure JS: synthesizes a mono 16-bit WAV, no dependencies.
//   node examples/make_audio.mjs <out.wav>
import { writeFileSync } from "node:fs"

const SR = 44100
const DUR = 22
const N = Math.floor(SR * DUR)
const buf = new Float32Array(N)

// ---------------------------------------------------------------- helpers ----

const TAU = Math.PI * 2
const clamp = (x, a, b) => (x < a ? a : x > b ? b : x)

function square(phase, duty = 0.5) {
  const p = phase % 1
  return p < duty ? 1 : -1
}
function saw(phase) {
  return 2 * (phase % 1) - 1
}
function tri(phase) {
  const p = phase % 1
  return 1 - 4 * Math.abs(p - 0.5)
}
function sine(phase) {
  return Math.sin(TAU * (phase % 1))
}

// add a note: fn(phase) oscillator, exp decay envelope
function note(t0, dur, freq, fn, amp, decay = 6, attack = 0.004) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(dur * SR)
  let phase = 0
  const inc = freq / SR
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    let env = t < attack ? t / attack : Math.exp(-decay * (t - attack))
    // tiny release so notes don't click
    const rel = 0.008
    if (t > dur - rel) env *= Math.max(0, (dur - t) / rel)
    buf[idx] += fn(phase) * amp * env
    phase += inc
  }
}

function noise(t0, dur, amp, envFn) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(dur * SR)
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    buf[idx] += (Math.random() * 2 - 1) * amp * envFn(i / SR, dur)
  }
}

function kick(t0, amp = 0.55) {
  const dur = 0.2
  const i0 = Math.floor(t0 * SR)
  let phase = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const f = 130 * Math.exp(-18 * t) + 42
    phase += f / SR
    buf[idx] += sine(phase) * amp * Math.exp(-14 * t)
  }
}

// one-pole lowpass applied to a noise burst, with cutoff sweep
function whoosh(t0, amp = 0.22) {
  const dur = 0.55
  const i0 = Math.floor(t0 * SR)
  let y = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const p = t / dur
    // cutoff up then down
    const fc = 200 + 2600 * Math.sin(Math.PI * Math.min(1, p * 1.15))
    const a = 1 - Math.exp((-TAU * fc) / SR)
    y += a * (Math.random() * 2 - 1 - y)
    const env = Math.sin(Math.PI * p) ** 1.5
    buf[idx] += y * amp * env * 2.2
  }
}

// ---------------------------------------------------------------- score ----

// 120 BPM -> beat 0.5 s, bar 2 s. 11 bars = 22 s.
const CHORDS = [
  { bass: 110.0, tones: [220.0, 261.63, 329.63] }, // Am
  { bass: 87.31, tones: [174.61, 220.0, 261.63] }, // F
  { bass: 130.81, tones: [261.63, 329.63, 392.0] }, // C
  { bass: 98.0, tones: [196.0, 246.94, 293.66] }, // G
]

const ARP = [0, 1, 2, 1, 0, 2, 1, 2]
const EIGHTH = 0.25

for (let bar = 0; bar < 11; bar++) {
  const ch = CHORDS[bar % 4]
  const t0 = bar * 2

  // bass: 8th notes, root with octave hop on the offbeat
  for (let e = 0; e < 8; e++) {
    const f = e % 2 === 0 ? ch.bass : ch.bass * 2
    note(t0 + e * EIGHTH, 0.22, f, (p) => tri(p), 0.17, 5)
  }

  // lead arpeggio: 16ths in the last two bars for lift
  const step = bar >= 9 ? 0.125 : EIGHTH
  const count = Math.floor(2 / step)
  for (let i = 0; i < count; i++) {
    const idx = ARP[i % ARP.length]
    const oct = i % 8 >= 4 ? 2 : 1
    const f = ch.tones[idx] * oct
    const amp = bar >= 9 ? 0.1 : 0.13
    note(t0 + i * step, step * 0.9, f, (p) => square(p, 0.25), amp, 9)
  }

  // drums
  for (let b = 0; b < 4; b++) {
    if (b % 2 === 0) kick(t0 + b * 0.5)
    else noise(t0 + b * 0.5, 0.12, 0.16, (t, d) => Math.exp(-30 * t) * (1 - t / d))
  }
  // hats on 8ths
  for (let e = 0; e < 8; e++) {
    noise(t0 + e * EIGHTH, 0.035, 0.05, (t, d) => Math.exp(-60 * t))
  }
}

// scene-change whooshes (wipes start at 2 / 6 / 12 / 18 s)
for (const t of [2.0, 6.0, 12.0, 18.0]) whoosh(t - 0.12)

// logo typing blips: one per letter, every 0.4 s from 2.0 s
const PENTA = [523.25, 587.33, 659.25, 783.99, 880.0]
for (let k = 0; k < 7; k++) {
  note(2.0 + k * 0.4, 0.05, PENTA[k % PENTA.length], (p) => square(p, 0.5), 0.07, 40)
}

// drawing progress ticks: 6 -> 12 s, every 0.5 s, rising pitch
for (let k = 0; k < 12; k++) {
  note(6.0 + k * 0.5, 0.045, 880 + k * 40, (p) => square(p, 0.35), 0.05, 45)
}

// card transitions: small upward blip at 12 / 14 / 16 s
for (let k = 0; k < 3; k++) {
  note(12.0 + k * 2 + 0.05, 0.12, 392 * Math.pow(1.26, k), (p) => square(p, 0.3), 0.09, 12)
}

// ending: sustained A minor chord + sparkle, fade out
for (const f of [220.0, 261.63, 329.63, 440.0]) {
  note(18.2, 3.4, f, (p) => square(p, 0.5), 0.055, 0.9, 0.02)
}
for (let k = 0; k < 8; k++) {
  note(18.4 + k * 0.12, 0.06, 880 + (k % 3) * 220, (p) => sine(p), 0.05, 25)
}

// ---------------------------------------------------------------- master ----

// gentle fade in/out
for (let i = 0; i < N; i++) {
  const t = i / SR
  let g = 1
  if (t < 0.08) g = t / 0.08
  if (t > DUR - 1.2) g = Math.max(0, (DUR - t) / 1.2)
  buf[i] *= g
}

// peak normalize with soft clip
let peak = 0
for (let i = 0; i < N; i++) peak = Math.max(peak, Math.abs(buf[i]))
const gain = peak > 0 ? 0.9 / peak : 1
const pcm = Buffer.alloc(N * 2)
for (let i = 0; i < N; i++) {
  const v = clamp(buf[i] * gain, -1, 1)
  pcm.writeInt16LE(Math.round(v * 32767), i * 2)
}

// WAV header
const header = Buffer.alloc(44)
header.write("RIFF", 0)
header.writeUInt32LE(36 + pcm.length, 4)
header.write("WAVE", 8)
header.write("fmt ", 12)
header.writeUInt32LE(16, 16)
header.writeUInt16LE(1, 20) // PCM
header.writeUInt16LE(1, 22) // mono
header.writeUInt32LE(SR, 24)
header.writeUInt32LE(SR * 2, 28)
header.writeUInt16LE(2, 32)
header.writeUInt16LE(16, 34)
header.write("data", 36)
header.writeUInt32LE(pcm.length, 40)

const out = process.argv[2] || "promo_audio.wav"
writeFileSync(out, Buffer.concat([header, pcm]))
console.log(`wrote ${out} (${DUR}s, peak gain ${gain.toFixed(2)})`)
