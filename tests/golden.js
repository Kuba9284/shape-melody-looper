// node tests/golden.js
// Runs the REAL script from index.html (DOM stubbed, same approach as AGENTS.md section 7)
// on a fixed, seeded corpus and writes tests/golden/*.json:
//   { name, settings, T, notes:[{t,f,hue}], layout:{ actors, caves, pegs, ev } }
// The native iOS port (ios/SMLCore) must reproduce every layout EXACTLY.
// Nothing here uses Math.random(): the corpus is reproducible.
const fs = require('fs'), path = require('path');
let src = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8').match(/<script>([\s\S]*)<\/script>/)[1];
src += `;return{get S(){return S},DEF,build,mulberry,analyze,pick,
  setT:t=>{T=t},getF:()=>({F,PF,SR}),
  setState:(h,t)=>{ALL=h;T=t;F=new Float32Array(10)},
  get:()=>({actors,ev,caves,pegs,U,SQ,PW,PH,SEED})}`;

const ctx = new Proxy({}, { get: (t, k) => k === 'createPattern' ? () => ({ setTransform() {} }) :
  k === 'createRadialGradient' || k === 'createLinearGradient' ? () => ({ addColorStop() {} }) : (k in t) ? t[k] : () => {}, set: (t, k, v) => (t[k] = v, true) });
const canvas = () => ({ style: {}, width: 600, height: 600, getContext: () => ctx, addEventListener() {}, toDataURL: () => 'data:' });
const mk = () => new Proxy(function () {}, { get: (t, k) => k === 'style' ? {} : k === 'classList' ? { add() {}, remove() {}, toggle() {}, contains() { return false } } :
  k === 'children' ? [] : k === 'length' ? 0 : k === Symbol.toPrimitive ? () => 0 : mk(), set: () => true, apply: () => mk() });
Object.assign(global, { window: global, innerWidth: 800, innerHeight: 1200, devicePixelRatio: 3, requestAnimationFrame() {}, performance: { now: () => 0 },
  localStorage: { getItem: () => null, setItem() {}, removeItem() {} }, matchMedia: () => ({ matches: false }), addEventListener() {},
  Image: class { set src(v) {} }, DOMMatrix: class { constructor(a) { this.a = a } }, URL: { createObjectURL: () => 'x', revokeObjectURL() {} },
  document: { getElementById: id => id === 'c' ? canvas() : mk(), createElement: t => t === 'canvas' ? canvas() : mk(), addEventListener() {}, documentElement: mk(), hidden: false } });
Object.defineProperty(global, 'navigator', { value: { userAgent: 'iPhone', platform: 'iPhone', maxTouchPoints: 5, standalone: false }, configurable: true });

const out = new Function(src)();
const mulberry = a => () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296 };

// synthetic song: n notes with gaps in [a,b] seconds; pitch walks a pentatonic-ish set so hues vary
function song(seed, n, a, b) {
  const r = mulberry(seed), semis = [0, 2, 4, 7, 9, 12, 14, 16], notes = [];
  let t = .3;
  for (let i = 0; i < n; i++) {
    t += a + r() * (b - a);
    const f = 261.63 * Math.pow(2, semis[(r() * semis.length) | 0] / 12), pc = ((12 * Math.log2(f / 261.63)) % 12 + 12) % 12;
    notes.push({ t, f, hue: Math.round(pc / 12 * 360) });
  }
  return { notes, T: t + 1 };
}

const BASE = { speed: 250, size: 22, helpers: 2, gap: .1, turn: 18, sens: .5, pegs: 'rainbow' };
const CASES = [
  ['medium',        1, 60,  .25, .6,  {}],
  ['sparse-nohelp', 2, 30,  .4, 1.0,  { helpers: 0 }],
  ['fast-helpers',  3, 200, .04, .12, {}],
  ['long-fast',     4, 600, .04, .2,  { helpers: 3 }],
  ['turn-zero',     5, 80,  .15, .4,  { turn: 0 }],
  ['turn-max',      6, 80,  .15, .4,  { turn: 60 }],
  ['pegs-pitch',    7, 70,  .12, .35, { pegs: 'pitch' }],
  ['pegs-mono',     8, 70,  .12, .35, { pegs: 'mono' }],
  ['big-cube',      9, 60,  .2, .5,   { size: 40, speed: 160 }],
  ['small-cube',   10, 90,  .1, .3,   { size: 14, speed: 420 }],
  ['gap-wide',     11, 120, .05, .15, { gap: .3, helpers: 4 }],
  ['gap-tight',    12, 120, .05, .15, { gap: .06, helpers: 1 }],
  ['dense-trill',  13, 150, .03, .07, { helpers: 4 }],
];

const num = v => v === Infinity ? null : v;
fs.mkdirSync(path.join(__dirname, 'golden'), { recursive: true });
let fails = 0;
for (const [name, seed, n, a, b, over] of CASES) {
  const settings = Object.assign({}, BASE, over), { notes, T } = song(seed, n, a, b);
  Object.assign(out.S, out.DEF, settings);
  out.setState(notes, T);
  if (!out.build()) { console.log(name.padEnd(14), 'BUILD FAILED (not written)'); fails++; continue }
  const { actors, ev, caves, pegs, U, SQ, PW, PH, SEED } = out.get();
  const layout = {
    U, SQ, PW, PH, SEED,
    actors: actors.map(A => ({ sq: A.sq, pw: A.pw, ph: A.ph, small: !!A.small, spawnT: A.spawnT, endT: A.endT, mp: A.mp || null, noteCount: A.notes.length, pts: A.pts })),
    caves: caves.map(c => ({ r: c.r, t: num(c.t), hue: c.hue, sm: !!c.sm })),
    pegs: pegs.map(p => ({ r: p.r, t: num(p.t), hue: p.hue, sm: !!p.sm })),
    ev,
  };
  fs.writeFileSync(path.join(__dirname, 'golden', name + '.json'), JSON.stringify({ name, settings, T, notes, layout }));
  console.log(name.padEnd(14), `${n} notes -> ${ev.length} played | actors ${actors.length} caves ${caves.length} pegs ${pegs.length} | SEED ${SEED}`);
}

// ---- extra vectors for unit-level parity (RNG, V8 sort draw order, detector) ----
const rngVectors = [0, 1, 7, 501657, 2147483648, 4294967295].map(seed => { const r = out.mulberry(seed); const values = Array.from({ length: 24 }, () => r()); return { seed, values, ints: values.map(v => v * 4294967296) } });
fs.writeFileSync(path.join(__dirname, 'golden', '_rng.json'), JSON.stringify(rngVectors));

const sortVectors = [];
for (let seed = 1; seed <= 300; seed++) {
  const r = out.mulberry(seed), arr = [[1, 1], [1, -1], [-1, 1], [-1, -1]]; let calls = 0;
  arr.sort(() => (calls++, r() - .5));
  sortVectors.push({ seed, calls, order: arr });
}
fs.writeFileSync(path.join(__dirname, 'golden', '_sort.json'), JSON.stringify(sortVectors));

// detector: deterministic plucked-note audio, stored as raw Float32 so Swift analyses the exact same samples
const SRd = 22050, secs = 3, nS = SRd * secs, samples = new Float32Array(nS), rr = mulberry(99);
const plucks = [.2, .55, .9, 1.1, 1.5, 1.62, 2.0, 2.4, 2.7].map(t => [t, [262, 330, 392, 440, 523][(rr() * 5) | 0]]);
for (const [t0, f] of plucks) for (let i = Math.floor(t0 * SRd); i < nS; i++) { const t = i / SRd - t0; if (t > .5) break; samples[i] += .5 * Math.exp(-9 * t) * Math.sin(2 * Math.PI * f * t) + .15 * Math.exp(-14 * t) * Math.sin(4 * Math.PI * f * t) }
const buf = { sampleRate: SRd, length: nS, numberOfChannels: 1, getChannelData: () => samples };
out.setT(secs); out.analyze(buf);
const { F: Fa, PF: PFa } = out.getF();
const b64 = a => Buffer.from(new Uint8Array(a.buffer, a.byteOffset, a.byteLength)).toString('base64');
const picks = {}; for (const sens of [0.1, 0.5, 0.8]) picks[sens] = out.pick(sens);
fs.writeFileSync(path.join(__dirname, 'golden', '_detector.json'), JSON.stringify({ sampleRate: SRd, duration: secs, samples: b64(samples), F: b64(Fa), PF: b64(PFa), frames: Fa.length, picks }));
console.log('detector       frames', Fa.length, '| picks@0.1/0.5/0.8:', [0.1, 0.5, 0.8].map(k => picks[k].length).join('/'));
process.exitCode = fails ? 1 : 0;
