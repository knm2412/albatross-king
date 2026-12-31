// Recordings from the Mac game. The small knocks are made here.
const REC = ['woodPerfect', 'woodGood', 'woodLeft', 'woodRight', 'ironPerfect', 'ironGood', 'ironLeft', 'ironRight', 'putt', 'swing', 'cup', 'cheer', 'big'], tau = Math.PI * 2;
const MADE = { bounce: [.2, (t, w) => Math.sin(tau * 95 * t) * Math.exp(-t * 32) * .9 + w(700) * Math.exp(-t * 45)], sand: [.35, (t, w) => w(3000) * Math.exp(-t * 15) * .8], splash: [1.1, (t, w) => w(2200) * Math.min(t * 40, 1) * Math.exp(-t * 5) + (t > .2 ? Math.sin(tau * (500 + 900 * t) * t) * Math.exp(-(t - .2) * 12) * .15 : 0)], lip: [.5, t => { let y = 0; for (const [a, g] of [[0, 1], [.075, .6], [.135, .42], [.18, .3]]) if (t >= a) { const q = t - a; y += g * Math.sin(tau * 510 * q) * Math.exp(-q * 48); } return y * .7; }], leaves: [.4, (t, w) => w(9000) * Math.sin(Math.min(t / .4, 1) * Math.PI) * .3], wood: [.25, (t, w) => Math.sin(tau * 330 * t) * Math.exp(-t * 38) * .8 + w(2000) * Math.exp(-t * 120)], pin: [.7, t => (Math.sin(tau * 1130 * t) * .5 + Math.sin(tau * 2710 * t) * .3) * Math.exp(-t * 9) * .6], tick: [.03, t => Math.sin(tau * 2100 * t) * Math.exp(-t * 220) * .16], click: [.09, t => Math.sin(tau * 880 * t) * Math.exp(-t * 60) * .22], aww: [.9, t => Math.sin(tau * (260 - 60 * t) * t) * Math.sin(t / .9 * Math.PI) * .18] };
export class Sound {
  constructor() { this.on = localStorage.akSound !== '0'; this.b = {}; }
  async start() {
    if (this.x) { if (this.x.state !== 'running') this.x.resume(); return; } const x = this.x = new (window.AudioContext || window.webkitAudioContext)(); this.out = x.createGain(); this.out.connect(x.destination); this.set(this.on); x.resume();
    for (const [k, [s, f]] of Object.entries(MADE)) { const n = Math.floor(s * x.sampleRate), b = x.createBuffer(1, n, x.sampleRate), d = b.getChannelData(0); let y = 0; const w = hz => y += (Math.random() * 2 - 1 - y) * Math.min(hz * tau / x.sampleRate, 1); for (let i = 0; i < n; i++) { const t = i / x.sampleRate; d[i] = Math.tanh(f(t, w)) * Math.min(1, (s - t) * 60); } this.b[k] = b; }
    for (const k of REC) fetch(`data/air/${k}.wav`).then(r => r.arrayBuffer()).then(b => x.decodeAudioData(b)).then(b => this.b[k] = b).catch(() => {});
  }
  set(on) { this.on = on; localStorage.akSound = on ? '1' : '0'; if (this.out) this.out.gain.value = on ? 1 : 0; }
  play(k, v) { const b = this.b[k]; if (!b || !this.on || this.x.state !== 'running') return; const s = this.x.createBufferSource(), g = this.x.createGain(); s.buffer = b; g.gain.value = v; s.connect(g).connect(this.out); s.start(); }
}
