// Soundtrack for the storyboard promo (52 s, A minor, 120 BPM / 2 s bars).
// Same mature palette as make_audio.mjs (detuned saw pads, filtered pluck +
// delay, sub bass), but scored to the seven storyboard acts:
//   0-4     opening hook          flash-cut ticks, riser -> impact, logo pad
//   4-9     ocean                 underwater pad, slow arp, bubbles, no drums
//   9-10    drain                 descending sweep + noise fall
//   10-14   timeline              8th pulses, tick hats, milestone blips
//   14-18   motivation            drums lift, chord stabs, riser
//   18-20.7 bomb                   drone, fuse hiss, heartbeat, clock, gap
//   20.7    explosion             sub drop + noise burst + long tail
//   21.6-24 what it is            warm pad, light arp
//   24-27   limits                stamp hits, dissonant stabs, ticks
//   27-30   alternatives          bright plucks
//   30-40   workflow              lo-fi chalk ticks, steady build
//   40-46   AIprite-Video         playful mechanical groove, shutter clicks
//   46-52   ending                boing, footsteps, final chord, fade
// Pure JS, no dependencies.
//   node examples/make_promo_canvas_audio.mjs <out.wav>
import { writeFileSync } from "node:fs"

const SR = 44100
const DUR = 52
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
    const fc = 250 + 1800 * Math.sin(Math.PI * Math.min(1, p * 1.1))
    const a = 1 - Math.exp((-TAU * fc) / SR)
    const n = Math.random() * 2 - 1
    y += a * (n - y)
    buf[idx] += (n - y) * amp * Math.sin(Math.PI * p) ** 1.4 * 2
  }
}

function riser(t0, dur = 1.0, amp = 0.1) {
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(dur * SR)
  let y = 0
  let phase = 0
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const p = i / len
    const fc = 300 + 4200 * p * p
    const a = 1 - Math.exp((-TAU * fc) / SR)
    const n = Math.random() * 2 - 1
    y += a * (n - y)
    const hp = n - y
    phase += (220 + 1100 * p) / SR
    const env = p * p
    buf[idx] += (hp * 0.75 + sine(phase) * 0.25) * amp * env
  }
}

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
  noiseHit(t0, 0.18, amp * 0.28, 22, 2800)
}

// ---------------------------------------------------------------- extras ----

// underwater bubble: short sine blip gliding up
function bubble(t0, amp = 0.05) {
  const dur = 0.09
  const i0 = Math.floor(t0 * SR)
  let phase = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const p = t / dur
    phase += (500 + 900 * p) / SR
    buf[idx] += sine(phase) * amp * Math.sin(Math.PI * p)
  }
}

// dry tick (clock / chalk / UI click)
function tick(t0, amp = 0.05, fc = 8000) {
  noiseHit(t0, 0.03, amp, 120, fc, true)
}

// descending sweep + noise fall (the drain)
function sweepDown(t0, dur = 0.6, amp = 0.2) {
  const i0 = Math.floor(t0 * SR)
  let phase = 0
  let y = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const p = t / dur
    phase += (900 * Math.exp(-3.5 * p) + 70) / SR
    const fc = 5000 * Math.exp(-4 * p) + 200
    const a = 1 - Math.exp((-TAU * fc) / SR)
    const n = Math.random() * 2 - 1
    y += a * (n - y)
    const env = Math.min(1, p * 8) * (1 - p)
    buf[idx] += (sine(phase) * 0.6 + (n - y) * 0.5) * amp * env
  }
}

// low detuned drone (bomb tension)
function drone(t0, dur, freq, amp = 0.14) {
  const phases = [0, 0.4]
  const lp = makeLP2(260)
  const i0 = Math.floor(t0 * SR)
  const len = Math.floor(dur * SR)
  for (let i = 0; i < len; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    let env = Math.min(1, t / 0.5)
    const tail = dur - t
    if (tail < 0.25) env *= Math.max(0, tail / 0.25)
    let s = 0
    for (let v = 0; v < 2; v++) {
      phases[v] += (freq * (v === 0 ? 1 : 1.007)) / SR
      s += saw(phases[v])
    }
    const lfo = 0.85 + 0.15 * sine(t * 3.1)
    buf[idx] += lp(s / 2) * amp * env * lfo
  }
}

// long hiss with a slow rise (fuse burning)
function fuse(t0, dur, amp = 0.035) {
  const i0 = Math.floor(t0 * SR)
  let y = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const p = i / (dur * SR)
    const n = Math.random() * 2 - 1
    y = n * 0.2 + y * 0.8 // bright crackly noise
    buf[idx] += (n - y) * amp * (0.6 + 0.4 * p)
  }
}

// heavy stamp (limits section)
function stamp(t0, amp = 0.4) {
  impact(t0, amp)
  noiseHit(t0, 0.12, amp * 0.5, 30, 1400)
  tick(t0 + 0.01, amp * 0.4, 5000)
}

// cartoon boing: sine up-slide then wobble down
function boing(t0, amp = 0.22) {
  const dur = 0.55
  const i0 = Math.floor(t0 * SR)
  let phase = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const p = t / dur
    const f = p < 0.25 ? 260 + 700 * (p / 0.25) : 960 - 640 * ((p - 0.25) / 0.75)
    phase += f / SR
    const vib = 1 + 0.04 * sine(t * 40)
    phase += (f * (vib - 1)) / SR
    buf[idx] += tri(phase) * amp * Math.exp(-4.5 * t) * Math.min(1, t / 0.01)
  }
}

// soft footstep thud
function step(t0, amp = 0.14) {
  const dur = 0.12
  const i0 = Math.floor(t0 * SR)
  let phase = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const f = 150 * Math.exp(-18 * t) + 55
    phase += f / SR
    buf[idx] += sine(phase) * amp * Math.exp(-26 * t)
  }
  noiseHit(t0, 0.05, amp * 0.3, 60, 900)
}

// explosion: sub drop + burst + long rumbling tail
function explosion(t0) {
  const dur = 1.6
  const i0 = Math.floor(t0 * SR)
  let phase = 0
  for (let i = 0; i < dur * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const f = 130 * Math.exp(-2.6 * t) + 26
    phase += f / SR
    buf[idx] += sine(phase) * 0.6 * Math.exp(-2.2 * t)
  }
  noiseHit(t0, 0.4, 0.5, 7, 4200)
  // rumble tail
  const lp = makeLP2(500 * Math.exp(-1.2) + 120)
  let y = 0
  for (let i = 0; i < 2.2 * SR; i++) {
    const idx = i0 + i
    if (idx < 0 || idx >= N) continue
    const t = i / SR
    const n = Math.random() * 2 - 1
    y += 0.04 * (n - y)
    buf[idx] += y * 1.6 * Math.exp(-1.8 * t)
  }
  // debris crackles
  for (let k = 0; k < 9; k++) {
    noiseHit(t0 + 0.08 + Math.random() * 0.9, 0.05, 0.06 + Math.random() * 0.05, 60, 3000 + Math.random() * 4000, true)
  }
}

// ---------------------------------------------------------------- harmony ----

const CHORDS = {
  Am9: { root: midi(45), tones: [midi(57), midi(60), midi(64), midi(67)] },
  Fmaj7: { root: midi(41), tones: [midi(53), midi(57), midi(60), midi(64)] },
  Cmaj7: { root: midi(48), tones: [midi(55), midi(59), midi(62), midi(64)] },
  G6: { root: midi(43), tones: [midi(55), midi(59), midi(62), midi(64)] },
}
const PROG = [CHORDS.Am9, CHORDS.Fmaj7, CHORDS.Cmaj7, CHORDS.G6]
const chordAt = (t) => PROG[Math.floor(t / 2) % 4]

// ---------------------------------------------------------------- score ----
// All storyboard timings in one place.
const T = {
  open: 0, ocean: 4, drain: 9, timeline: 10, motive: 14, bomb: 18,
  gap: 20.48, boom: 20.7, intro: 21.6, limits: 24, alts: 27, board: 30,
  video: 40, end: 46, out: 52,
}
const MILESTONES = [10.3, 10.85, 11.4, 11.95, 12.5, 13.1]
const CHALK = [31.4, 32.4, 33.4, 34.4, 35.4, 36.8, 38.4]
const STEPS_AT = [25.5, 27.0]

// ---- opening 0-4: hook! flash-cut ticks, logo impact, quick pad ----
for (let i = 0; i < 3; i++) {
  tick(0.3 + i * 0.3, 0.05, 3200)
  noiseHit(0.3 + i * 0.3, 0.05, 0.07, 90, 5000)
}
riser(0.4, 0.8, 0.1)
impact(1.2, 0.5)
pad(1.3, 2.0, CHORDS.Am9.tones[0], 0.045, 640, 0.2, 0.5)
pad(1.3, 2.0, CHORDS.Am9.tones[1], 0.03, 720, 0.3, 0.5)
pluck(1.6, 0.4, midi(76), 0.07)
pluck(2.1, 0.4, midi(81), 0.065)
pluck(2.6, 0.8, midi(84), 0.07)
for (let i = 0; i < 6; i++) tick(1.5 + i * 0.25, 0.016 + i * 0.002)
riser(3.2, 0.7, 0.1)
whoosh(T.ocean - 0.12, 0.13)
impact(T.ocean, 0.5)

// ---- ocean 4-9: underwater, no drums ----
for (let b = 0; b < 2.5; b++) {
  const t0 = T.ocean + b * 2
  const ch = chordAt(t0)
  for (const f of ch.tones) pad(t0, 1.9, f, 0.042, 620, 0.5, 0.7)
  // slow quarter arp
  for (let q = 0; q < 4; q++) {
    pluck(t0 + q * 0.5, 0.4, ch.tones[q % 4] * (q >= 2 ? 2 : 1), 0.028, 0.9)
  }
}
drone(4, 4.5, midi(33), 0.05)
for (const t of [4.5, 5.3, 6.1, 6.9, 7.6, 8.3]) {
  bubble(t + Math.random() * 0.2, 0.035 + Math.random() * 0.02)
}

// ---- drain 9-10 ----
sweepDown(9.0, 0.7, 0.2)
whoosh(8.95, 0.1)

// ---- timeline 10-14: pulses + milestone blips, building ----
for (let b = 0; b < 2; b++) {
  const t0 = T.timeline + 0.4 + b * 2 // align to 10.4 / 12.4
  const ch = chordAt(t0)
  for (const f of ch.tones) pad(t0, 1.9, f, 0.03, 700, 0.4, 0.5)
  const amp = 0.1 + b * 0.04
  for (let e = 0; e < 8; e++) bass(t0 + e * 0.25, 0.18, ch.root, e % 2 === 0 ? amp : amp * 0.6)
  const div = b === 1 ? 16 : 8
  for (let s = 0; s < div; s++) {
    noiseHit(t0 + (s * 2) / div, 0.03, s % 2 === 0 ? 0.028 : 0.014, 90, 9500, true)
  }
  if (b >= 1) {
    kick(t0, 0.28)
    kick(t0 + 1.0, 0.26)
    kick(t0 + 0.5, 0.22)
    kick(t0 + 1.5, 0.22)
    clap(t0 + 0.5, 0.08)
    clap(t0 + 1.5, 0.08)
  }
}
MILESTONES.forEach((t, i) => {
  pluck(t, 0.22, midi([76, 79, 81, 84, 88, 91][i]), 0.05 + i * 0.008, 1.2)
  tick(t, 0.05)
})
riser(13.0, 0.9, 0.12)
whoosh(13.88, 0.12)
impact(14.0, 0.45)

// ---- motivation 14-18: full drums, stabs ----
for (let b = 0; b < 2; b++) {
  const t0 = T.motive + b * 2
  const ch = chordAt(t0)
  for (const f of ch.tones) pad(t0, 1.9, f, 0.045, 950, 0.2, 0.4)
  for (let e = 0; e < 8; e++) bass(t0 + e * 0.25, 0.2, e % 4 === 3 ? ch.root * 2 : ch.root, e % 2 === 0 ? 0.22 : 0.14)
  kick(t0, 0.4)
  kick(t0 + 1.0, 0.36)
  kick(t0 + 0.5, 0.28)
  kick(t0 + 1.5, 0.28)
  clap(t0 + 0.5, 0.11)
  clap(t0 + 1.5, 0.11)
  for (let s = 0; s < 16; s++) noiseHit(t0 + (s * 2) / 16, 0.04, s % 2 === 0 ? 0.03 : 0.016, 80, 9500, true)
  // chord stab on the downbeat
  for (const f of ch.tones) pluck(t0, 0.18, f * 2, 0.035, 0.5)
}
// short motif
pluck(14.5, 0.4, midi(76), 0.08)
pluck(15.0, 0.4, midi(72), 0.08)
pluck(15.5, 0.7, midi(69), 0.09)
pluck(16.5, 0.4, midi(74), 0.08)
pluck(17.0, 0.9, midi(76), 0.09)
riser(17.0, 0.9, 0.14)
whoosh(17.88, 0.14)
impact(18.0, 0.5)

// ---- bomb 18-20.7: tension, hard stop at 20.48 ----
drone(18.0, 2.5, midi(33), 0.15)
fuse(18.3, 2.2, 0.03)
// heartbeat: lub-dub pairs, accelerating
const HB = [[18.3, 18.62], [19.0, 19.34], [19.65, 19.99], [20.25, 20.6]]
for (const [a, b] of HB) {
  kick(a, 0.3)
  kick(b, 0.2)
}
for (let t = 18.0; t < 20.4; t += 0.5) tick(t, 0.045, 6500)
// uneasy high cluster creeping in
pluck(19.0, 0.3, midi(80), 0.035, 0.4)
pluck(19.7, 0.3, midi(81), 0.04, 0.4)
pluck(20.2, 0.3, midi(83), 0.045, 0.4)
riser(20.1, 0.5, 0.12)

// ---- explosion 20.7 ----
explosion(20.7)

// ---- intro 21.6-24: warm, medium ----
for (let b = 0; b < 2; b++) {
  const t0 = T.intro + b * 2
  const ch = chordAt(t0 + 0.5)
  for (const f of ch.tones) pad(t0, 1.9, f, 0.05, 950, 0.3, 0.5)
  for (let e = 0; e < 8; e++) pluck(t0 + e * 0.25, 0.16, ch.tones[e % 4] * (e >= 4 ? 2 : 1), 0.032, 0.6)
  if (b >= 1) {
    kick(t0, 0.26)
    kick(t0 + 1.0, 0.24)
    clap(t0 + 1.0, 0.08)
    for (let s = 0; s < 8; s++) noiseHit(t0 + (s * 2) / 8, 0.035, s % 2 === 0 ? 0.024 : 0.012, 85, 9000, true)
    for (let e = 0; e < 8; e++) bass(t0 + e * 0.25, 0.18, ch.root, e % 2 === 0 ? 0.18 : 0.11)
  }
}
pluck(22.0, 0.4, midi(72), 0.07)
pluck(22.6, 0.4, midi(76), 0.07)
pluck(23.2, 0.7, midi(79), 0.075)

// ---- limits 24-27: mechanical, stamps ----
whoosh(23.88, 0.12)
impact(24.0, 0.4)
drone(24, 3, midi(38), 0.07)
for (const t of STEPS_AT) stamp(t, 0.42)
// dissonant stabs
const DISS = [[24.3, 69, 75], [24.9, 70, 76], [25.6, 69, 75], [26.4, 70, 77]]
for (const [t, n1, n2] of DISS) {
  pluck(t, 0.16, midi(n1), 0.055, 0.3)
  pluck(t, 0.16, midi(n2), 0.045, 0.3)
}
for (let s = 0; s < 6; s++) tick(24 + s * 0.5, 0.03, 7000)
for (let e = 0; e < 6; e++) bass(24 + e * 0.5, 0.22, midi(33), 0.14)

// ---- alternatives 27-30: brighter ----
for (let b = 0; b < 1.5; b++) {
  const t0 = T.alts + b * 2
  const ch = chordAt(t0 + 0.5)
  for (const f of ch.tones) pad(t0, 1.9, f, 0.045, 1250, 0.2, 0.4)
  for (let e = 0; e < 8; e++) pluck(t0 + e * 0.25, 0.16, ch.tones[e % 4] * 2, 0.04, 0.9)
  kick(t0, 0.24)
  kick(t0 + 1.0, 0.22)
  for (let s = 0; s < 8; s++) noiseHit(t0 + (s * 2) / 8, 0.035, s % 2 === 0 ? 0.022 : 0.011, 85, 9500, true)
}
pluck(27.5, 0.4, midi(84), 0.06)
pluck(28.3, 0.4, midi(81), 0.06)
pluck(29.1, 0.8, midi(84), 0.07)

// ---- blackboard 30-40: lo-fi chalk, steady build ----
whoosh(29.88, 0.12)
impact(30.0, 0.4)
for (let b = 0; b < 5; b++) {
  const t0 = T.board + b * 2
  const ch = chordAt(t0)
  const lift = t0 >= 36 ? 1 : 0
  for (const f of ch.tones) pad(t0, 1.9, f, 0.042 + lift * 0.008, 720 + lift * 250, 0.3, 0.5)
  // soft chalk plucks on quarters
  for (let q = 0; q < 4; q++) {
    pluck(t0 + q * 0.5, 0.35, ch.tones[(q + 1) % 4] * (lift && q >= 2 ? 2 : 1), 0.04, 0.5)
  }
  // drums from the first bar so the section never dips
  kick(t0, 0.28)
  kick(t0 + 1.0, 0.26)
  if (b >= 1) {
    clap(t0 + 1.0, 0.08)
    for (let e = 0; e < 8; e++) bass(t0 + e * 0.25, 0.18, ch.root, e % 2 === 0 ? 0.16 : 0.1)
  }
  const div = lift ? 16 : 8
  for (let s = 0; s < div; s++) {
    noiseHit(t0 + (s * 2) / div, 0.035, s % 2 === 0 ? 0.022 : 0.011, 85, 9000, true)
  }
}
// chalk write ticks
for (const t0 of CHALK) {
  for (let k = 0; k < 3; k++) tick(t0 + k * 0.07, 0.035, 5000)
  noiseHit(t0 + 0.02, 0.1, 0.02, 40, 4500)
}
riser(39.0, 0.9, 0.12)
whoosh(39.88, 0.13)
impact(40.0, 0.45)

// ---- AIprite-Video 40-46: playful mechanical groove ----
for (let b = 0; b < 3; b++) {
  const t0 = T.video + b * 2
  const ch = chordAt(t0)
  for (const f of ch.tones) pad(t0, 1.9, f, 0.05, 1200, 0.15, 0.4)
  for (let e = 0; e < 8; e++) pluck(t0 + e * 0.25, 0.12, ch.tones[e % 4] * (e % 4 === 3 ? 2 : 1), 0.035, 0.8)
  for (let q = 0; q < 4; q++) tick(t0 + q * 0.5, 0.032, 9000)
  kick(t0, 0.3)
  kick(t0 + 1.0, 0.28)
  clap(t0 + 0.5, 0.09)
  for (let s = 0; s < 8; s++) noiseHit(t0 + (s * 2) / 8, 0.03, s % 2 === 0 ? 0.022 : 0.011, 95, 10000, true)
  for (let e = 0; e < 8; e++) bass(t0 + e * 0.25, 0.16, ch.root, e % 2 === 0 ? 0.17 : 0.1)
}
// camera-shutter clicks: one per card
for (const t of [40.7, 41.9, 43.1]) {
  tick(t, 0.09, 3200)
  noiseHit(t, 0.05, 0.07, 90, 5000)
}
// little "render done" chime + riser into the ending
pluck(44.4, 0.4, midi(84), 0.06, 1.1)
pluck(44.9, 0.4, midi(88), 0.06, 1.1)
riser(45.0, 0.9, 0.12)
whoosh(45.88, 0.13)
impact(46.0, 0.45)

// ---- ending 46-52: boing, footsteps, final chord, fade ----
// quiet bed under the boing/steps so the gaps don't read as signal dropouts
pad(46.6, 2.4, CHORDS.G6.tones[0], 0.02, 900, 0.3, 1.0)
pad(46.6, 2.4, CHORDS.G6.tones[1] * 2, 0.014, 1100, 0.35, 1.0)
boing(47.2, 0.2)
for (const t of [48.3, 48.7, 49.1, 49.5]) step(t, 0.13)
// final warm chord + shimmer (brighter tops so the ending doesn't collapse to rumble)
const fin = CHORDS.Am9
pad(50.0, 1.6, fin.tones[0], 0.05, 1600, 0.3, 1.2)
pad(50.0, 1.6, fin.tones[1], 0.045, 1600, 0.4, 1.2)
pad(50.0, 1.6, fin.tones[2], 0.04, 1600, 0.5, 1.2)
pad(50.0, 1.6, fin.tones[3] * 2, 0.03, 2000, 0.6, 1.2)
bass(50.0, 1.4, fin.root, 0.14)
for (let k = 0; k < 6; k++) pluck(50.4 + k * 0.22, 0.4, midi([88, 84, 81, 88, 91, 84][k]), 0.035, 1.3)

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

// brief silence before the explosion lands harder
{
  const g0 = Math.floor(T.gap * SR)
  const g1 = Math.floor(T.boom * SR)
  for (let i = g0; i < g1; i++) buf[i] *= (i - g0) / (g1 - g0)
}

for (let i = 0; i < N; i++) {
  const t = i / SR
  let g = 1
  if (t < 0.08) g = t / 0.08
  if (t > DUR - 3) g = Math.max(0, (DUR - t) / 3) ** 0.8
  buf[i] = soft(buf[i]) * g
}

let sum = 0
for (let i = 0; i < N; i++) sum += buf[i] * buf[i]
const rms = Math.sqrt(sum / N)
const gain = rms > 0 ? 0.205 / rms : 1
for (let i = 0; i < N; i++) buf[i] *= gain

// look-ahead brickwall limiter: instant attack, slow release, no hard clipping,
// so the waveform keeps round tops and AAC has little to ring on
const CEIL = 0.57
const LA = Math.floor(0.002 * SR)
const gr = new Float32Array(N)
for (let i = 0; i < N; i++) {
  let p = 0
  const end = Math.min(N, i + LA)
  for (let k = i; k < end; k++) {
    const a = buf[k] < 0 ? -buf[k] : buf[k]
    if (a > p) p = a
  }
  gr[i] = p > CEIL ? CEIL / p : 1
}
let g2 = 1
const pcm = Buffer.alloc(N * 2)
for (let i = 0; i < N; i++) {
  if (gr[i] < g2) g2 = gr[i]
  else g2 += (gr[i] - g2) * 0.0012
  pcm.writeInt16LE(Math.round(clamp(buf[i] * g2, -1, 1) * 32767), i * 2)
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

const out = process.argv[2] || "promo_canvas_audio.wav"
writeFileSync(out, Buffer.concat([header, pcm]))
console.log(`wrote ${out} (${DUR}s, peak gain ${gain.toFixed(2)}, kicks ${kicks.length})`)
