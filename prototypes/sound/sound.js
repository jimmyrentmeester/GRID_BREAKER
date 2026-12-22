// The adaptive sound of GRID_BREAKER for the web prototypes. Same files, same rules as
// App/GRID_BREAKER/Audio in the app.
export const SR = 44100, BAR = 84000, MARGIN = 8192;
export const LAYERS = ['atmos', 'bass', 'beat', 'tops', 'arp', 'hype'];
export const SECTORS = ['skyline', 'undertow', 'kernel', 'warden'];
/// The sound as built into the app, and three directions to choose from. A direction has one
/// track so far, which plays in every sector.
export const KITS = {
  now: { bar: BAR, dir: '' },
  nightdrive: { bar: 98000, dir: 'kits/nightdrive/', single: true },
  chrome: { bar: 84000, dir: 'kits/chrome/', single: true },
  raincity: { bar: 112000, dir: 'kits/raincity/', single: true },
};
const BARS = { atmos: 16, bass: 16, beat: 8, tops: 8, arp: 16, hype: 16, danger: 4 };
const HEAVY = { core_breach: .3, win: .3, cut: .4, game_over: .15, fever: .6 };   // how far the music steps back

const clamp = x => Math.max(0, Math.min(1, x));
const ramp = (x, a, b) => clamp((x - a) / (b - a));

/// Which layers sound, given how intense the game is (0..1).
export function mix({ energy = 0, danger = 0, scene = 'menu' }) {
  if (scene === 'silent') return { atmos: 0, bass: 0, beat: 0, tops: 0, arp: 0, hype: 0, danger: 0 };
  if (scene === 'menu') return { atmos: 1, bass: 0, beat: 0, tops: 0, arp: .5, hype: 0, danger: 0 };
  if (scene === 'draft') return { atmos: 1, bass: .55, beat: 0, tops: .5, arp: .6, hype: 0, danger: 0 };
  return {
    atmos: 1 - .35 * ramp(energy, .6, 1),
    bass: ramp(energy, .10, .24),
    beat: ramp(energy, .20, .34) * (1 - .25 * danger),
    tops: ramp(energy, .38, .52),
    arp: ramp(energy, .50, .68) * (1 - .4 * danger),
    hype: ramp(energy, .82, .94) * (1 - .5 * danger),
    danger,
  };
}

/// A BREACH run turned into sector and energy.
export function breachScore({ layer, boss, chain, heat, fever, ramFraction }) {
  const cycle = Math.floor((layer - 1) / 4), step = (layer - 1) % 4;
  const sector = boss ? 'warden' : cycle < 3 ? SECTORS[cycle] : SECTORS[1 + cycle % 2];
  const base = (boss ? .66 : .36 + .12 * step) + Math.min(.14, cycle * .06);
  return {
    sector,
    energy: fever ? 1 : clamp(base + .22 * Math.min(1, chain / 8) + .14 * heat),
    danger: fever ? 0 : 1 - ramp(ramFraction, .16, .30),
  };
}

export class Sound {
  constructor(base = '', kit = 'now') {
    this.kit = kit; this.effects = {};
    this.base = base; this.loops = {}; this.playing = null; this.pos = 0; this.rate = 1;
    this.state = { sector: 'skyline', energy: 0, danger: 0, scene: 'menu' }; this.slow = 0; this.muted = false;
    this.gains = {}; this.level = {};
  }
  /// Call from a tap: browsers only allow sound after one.
  async unlock() {
    if (this.ac) { this.ac.resume(); return this.ready; }
    const ac = this.ac = new (window.AudioContext || window.webkitAudioContext)({ sampleRate: SR });
    ac.resume();
    this.out = ac.createDynamicsCompressor();
    Object.entries({ threshold: -4, knee: 3, ratio: 14, attack: .002, release: .12 }).forEach(([k, v]) => this.out[k].value = v);
    this.master = ac.createGain(); this.out.connect(this.master).connect(ac.destination);
    this.lp = ac.createBiquadFilter(); this.lp.frequency.value = 20000; this.lp.Q.value = .8;
    this.duck = ac.createGain(); this.music = ac.createGain(); this.music.gain.value = .8;
    this.lp.connect(this.duck).connect(this.music).connect(this.out);
    this.sfx = ac.createGain(); this.sfx.gain.value = .85; this.sfx.connect(this.out);
    return this.ready = this.load();
  }
  async get(path) {
    const r = await fetch(this.base + path);
    if (!r.ok) throw new Error(path + ' ' + r.status);
    return this.ac.decodeAudioData(await r.arrayBuffer());
  }
  /// Effects of the chosen kit.
  get fx() { return this.effects[this.kit]?.done || {}; }
  key(sector = this.state.sector, kit = this.kit) { return kit + '/' + (KITS[kit].single ? 'single' : sector); }
  async load() {
    await this.loadKit(this.kit);
    if (!this.playing) await this.begin(this.key(), this.ac.currentTime + .05);
    if (this.kit === 'now') for (const s of SECTORS) this.loadTrack('now/' + s);
  }
  loadKit(kit) { return Promise.all([this.loadEffects(kit), this.loadTrack(this.key(this.state.sector, kit))]); }
  /// Switch to another kit; the music follows on the next bar.
  async use(kit) { await this.unlock(); await this.loadKit(kit); this.kit = kit; if (kit === 'now') for (const s of SECTORS) this.loadTrack('now/' + s); }
  loadEffects(kit) {
    const dir = KITS[kit].dir;
    return this.effects[kit] ||= Promise.all([this.get(dir + 'sfx.flac'), fetch(this.base + dir + 'sfx.json').then(r => r.json())]).then(([all, index]) => {
      const fx = {};
      for (const [name, [at, n]] of Object.entries(index)) {
        const b = this.ac.createBuffer(2, n, SR), [, family, step] = name.match(/^(.*?)(?:_(\d\d))?$/);
        for (const ch of [0, 1]) b.copyToChannel(all.getChannelData(ch).subarray(at, at + n), ch);
        (fx[family] ||= [])[+(step || 0)] = b;
      }
      this.effects[kit].done = fx;
    });
  }
  loadTrack(key) {
    const [kit, sector] = key.split('/'), { dir, single } = KITS[kit];
    const file = l => single ? l : l === 'danger' ? 'common_danger' : `${sector}_${l}`, all = [...LAYERS, 'danger'];
    return this.loops[key] ||= Promise.all(all.map(l => this.get(`${dir}music/${file(l)}.mp3`)))
      .then(b => (this.loops[key].done = Object.fromEntries(all.map((l, i) => [l, b[i]]))));
  }
  async begin(key, when) {
    const bufs = await this.loadTrack(key), ac = this.ac, bar = KITS[key.split('/')[0]].bar, set = { key, bar, nodes: {}, when };
    const target = mix(this.state);
    for (const [l, b] of Object.entries(bufs)) {
      const n = ac.createBufferSource(), g = ac.createGain();
      n.buffer = b; n.loop = true; n.loopStart = MARGIN / SR; n.loopEnd = (MARGIN + BARS[l] * bar) / SR;
      n.playbackRate.value = this.rate;
      g.gain.setValueAtTime(this.playing ? this.level[l] ?? 0 : 0, when);
      const an = ac.createAnalyser(); an.fftSize = 1024;
      n.connect(g).connect(an).connect(this.lp); n.start(Math.max(when, ac.currentTime), MARGIN / SR);
      set.nodes[l] = { n, g, an };
      if (!this.playing) this.level[l] = 0;
    }
    const old = this.playing;
    if (old) for (const { n, g } of Object.values(old.nodes)) {
      g.gain.cancelScheduledValues(when - .02); g.gain.setTargetAtTime(0, when - .02, .05); n.stop(when + .6);
    }
    this.playing = set; this.pos = -(when - ac.currentTime) * SR; this.lastT = ac.currentTime; this.target = target; this.switching = false;
  }
  /// Call every frame.
  tick() {
    if (!this.playing) return;
    const ac = this.ac, now = ac.currentTime, dt = Math.min(.25, now - this.lastT); this.lastT = now;
    this.pos += dt * SR * this.rate;
    const wantRate = 1 - .42 * this.slow;
    if (Math.abs(wantRate - this.rate) > .002) {
      this.rate += (wantRate - this.rate) * (1 - Math.exp(-dt * (wantRate < this.rate ? 18 : 7)));
      if (Math.abs(wantRate - this.rate) < .004) this.rate = wantRate;
      for (const { n } of Object.values(this.playing.nodes)) n.playbackRate.setValueAtTime(this.rate, now + .01);
    }
    this.lp.frequency.setTargetAtTime(20000 * Math.pow(.035, this.slow), now, .05);
    const want = mix(this.state);
    if (now >= this.playing.when) for (const [l, v] of Object.entries(want)) {
      const cur = this.level[l] ?? 0, k = v > cur ? 8 : 2.6;
      this.level[l] = Math.abs(v - cur) < .003 ? v : cur + (v - cur) * (1 - Math.exp(-dt * k));
      this.playing.nodes[l].g.gain.setTargetAtTime(this.level[l], now, .015);
    }
    // A new sector comes in on the bar, from its own first beat.
    const key = this.key();
    if (key !== this.playing.key && !this.switching && this.loops[key]?.done && this.pos > 0) {
      const wait = (this.playing.bar - this.pos % this.playing.bar) / SR / this.rate;
      if (wait < .25 && wait > .03) { this.switching = true; this.begin(key, now + wait); }
    }
  }
  set(state) { Object.assign(this.state, state); }
  mute(on) { this.muted = on; this.master?.gain.setTargetAtTime(on ? 0 : 1, this.ac.currentTime, .02); }
  play(name, step = 0, gain = 1) {
    const bufs = this.fx[name]; if (!bufs || this.ac.state !== 'running') return;
    const n = this.ac.createBufferSource(), g = this.ac.createGain(), t = this.ac.currentTime;
    n.buffer = bufs[Math.min(bufs.length - 1, Math.max(0, step))]; g.gain.value = gain; n.connect(g).connect(this.sfx); n.start();
    const h = HEAVY[name];
    if (h) { const d = this.duck.gain; d.cancelScheduledValues(t); d.setTargetAtTime(h, t, .015); d.setTargetAtTime(1, t + .25, name === 'game_over' ? .9 : .35); }
  }
  bar() { return Math.floor(Math.max(0, this.pos) / (this.playing?.bar || BAR)) % 16; }
}
/// Every effect: what the player just did or saw.
Sound.prototype.names = {
  link: 'Kristal in de lijn', link_armored: 'Armored', link_cache: 'Data cache', link_worm: 'Worm',
  pop: 'Ontploffing', pop_slow: 'Ontploffing in slow motion', core_hit: 'Core geraakt', core_breach: 'Core breekt',
  slow_down: 'Tijd remt af', speed_up: 'Tijd trekt op', clutch: 'Clutch', fever: 'Fever', fever_end: 'Fever voorbij',
  sweep_warn: 'Trace komt eraan', sweep_fire: 'Trace', cut: 'Lijn geknipt', corrupt: 'Daemon bedorven', crack: 'Pantser barst', ram_low: 'RAM bijna leeg', game_over: 'Game over',
  draft: 'Exploits verschijnen', install: 'Exploit gekozen', dive: 'Duik naar volgende laag',
  start: 'Run start', count: 'Aftellen', milestone: 'Mijlpaal', record: 'Record', win: 'Core gekraakt', power_up: 'Power-up',
  decode: 'Tik raak', decode_worm: 'Worm geraakt', decode_big: 'Cache geraakt', decode_armored: 'Armored kapot', miss: 'Mis', ui_tap: 'Knop',
};
