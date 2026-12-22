// Hearing the person. Three ways in, one interface:
//   browser  the browser's own speech service: live words, needs a connection
//   device   Whisper running here: private, works offline once downloaded
//   gemini   the person's own Gemini key: best with mixed languages
const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
export const mobile = /Android|iPhone|iPad|iPod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
export const support = { live: !!SR, mic: !!navigator.mediaDevices?.getUserMedia };
export const RATE = 16000;

export class HearError extends Error { constructor(code, message) { super(message); this.code = code; } }
const micError = e => ({
  NotAllowedError: new HearError('blocked', 'Cadence can’t use the microphone. Allow it in your browser’s site settings, then try again.'),
  NotFoundError: new HearError('nomic', 'No microphone found. Connect one and try again.'),
  NotReadableError: new HearError('busy', 'Another app is using the microphone. Close it and try again.'),
}[e.name] || new HearError('mic', 'The microphone didn’t start. Try again.'));

// One AudioContext for the whole app. Browsers cap how many can exist, and phones only wake it inside a tap.
let ctx = null;
export function wakeAudio() {
  try { ctx ||= new (window.AudioContext || window.webkitAudioContext)(); if (ctx.state !== 'running') ctx.resume().catch(() => {}); } catch { ctx = null; }
  return ctx;
}
export function chime(kind) {
  const c = wakeAudio(); if (!c) return;
  const t = c.currentTime, notes = kind === 'start' ? [523, 784] : [659, 440];
  notes.forEach((f, i) => { const o = c.createOscillator(), g = c.createGain(), s = t + i * .07; o.frequency.value = f; g.gain.setValueAtTime(0, s); g.gain.linearRampToValueAtTime(.05, s + .01); g.gain.exponentialRampToValueAtTime(.0001, s + .16); o.connect(g).connect(c.destination); o.start(s); o.stop(s + .18); });
}

// ---------- Raw microphone capture ----------
class Mic {
  constructor({ boost }) { this.boost = boost; this.parts = []; this.length = 0; this.level = 0; }
  async start() {
    if (!support.mic) throw new HearError('insecure', 'The microphone only works on a secure (https) address.');
    const c = wakeAudio(); if (!c) throw new HearError('mic', 'This browser can’t record audio.');
    try { this.stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: true, autoGainControl: true, noiseSuppression: !this.boost } }); } catch (e) { throw micError(e); }
    try {
      if (c.state !== 'running') await Promise.race([c.resume(), new Promise(r => setTimeout(r, 800))]);
      this.src = c.createMediaStreamSource(this.stream); this.gain = c.createGain(); this.gain.gain.value = this.boost ? 3 : 1;
      this.rate = c.sampleRate;
      if (!c.pcmReady) c.pcmReady = c.audioWorklet.addModule(new URL('./pcm-worklet.js', import.meta.url));
      await c.pcmReady;
      this.node = new AudioWorkletNode(c, 'pcm', { numberOfOutputs: 1 }); this.mute = c.createGain(); this.mute.gain.value = 0;
      this.node.port.onmessage = e => { const d = e.data; if (this.keep !== false) { this.parts.push(d); this.length += d.length; } let s = 0; for (let i = 0; i < d.length; i++) s += d[i] * d[i]; this.level = Math.max(this.level * .82, Math.min(1, Math.sqrt(s / d.length) * 7)); };
      this.src.connect(this.gain).connect(this.node).connect(this.mute).connect(c.destination);
      this.stream.getAudioTracks()[0].onended = () => this.onlost?.();
    } catch (e) { this.stop(); throw new HearError('mic', 'The microphone didn’t start. Try again.'); }
  }
  /** Hands over what was recorded since the last call. */
  take() { const out = new Float32Array(this.length); let o = 0; for (const p of this.parts) { out.set(p, o); o += p.length; } this.parts = []; this.length = 0; return out; }
  get secs() { return this.length / (this.rate || 48000); }
  stop() { this.stream?.getTracks().forEach(t => { t.onended = null; t.stop(); }); for (const n of [this.src, this.gain, this.node, this.mute]) try { n?.disconnect(); } catch { /* already gone */ } if (this.node) this.node.port.onmessage = null; }
}
export async function to16k(pcm, rate) {
  if (rate === RATE || !pcm.length) return pcm;
  const off = new OfflineAudioContext(1, Math.max(1, Math.ceil(pcm.length * RATE / rate)), RATE), b = off.createBuffer(1, pcm.length, rate);
  b.copyToChannel(pcm, 0); const s = off.createBufferSource(); s.buffer = b; s.connect(off.destination); s.start();
  return (await off.startRendering()).getChannelData(0);
}
export function toWav(pcm) {
  const v = new DataView(new ArrayBuffer(44 + pcm.length * 2)), w = (o, s) => [...s].forEach((c, i) => v.setUint8(o + i, c.charCodeAt(0)));
  w(0, 'RIFF'); v.setUint32(4, 36 + pcm.length * 2, true); w(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, RATE, true); v.setUint32(28, RATE * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true); w(36, 'data'); v.setUint32(40, pcm.length * 2, true);
  for (let i = 0; i < pcm.length; i++) { const s = Math.max(-1, Math.min(1, pcm[i])); v.setInt16(44 + i * 2, s < 0 ? s * 0x8000 : s * 0x7FFF, true); }
  return new Blob([v], { type: 'audio/wav' });
}
export async function fromWav(blob) { const v = new DataView(await blob.arrayBuffer()), n = (v.byteLength - 44) >> 1, out = new Float32Array(n); for (let i = 0; i < n; i++) out[i] = v.getInt16(44 + i * 2, true) / 0x8000; return out; }
/** Speech models invent words when given silence, so never send them any. */
export function isSilent(pcm) { const n = 1600; let loud = 0; for (let i = 0; i + n <= pcm.length; i += n) { let s = 0; for (let k = i; k < i + n; k++) s += pcm[k] * pcm[k]; if (Math.sqrt(s / n) > .006 && ++loud >= 2) return false; } return true; }

// ---------- Live words from the browser ----------
class Live {
  constructor({ lang, onwords, onfatal, local }) { Object.assign(this, { lang, onwords, onfatal, local }); this.done = []; this.interim = ''; this.quick = 0; this.on = false; this.lastWord = Date.now(); this.beats = []; }
  start() { this.on = true; this.t0 = Date.now(); this.open(); }
  open() {
    const r = this.r = new SR(); r.lang = this.lang; r.interimResults = true;
    // Android repeats earlier words when left in continuous mode, so take one phrase at a time and reopen.
    r.continuous = !mobile;
    if (this.local) try { r.processLocally = true; } catch { /* older browser */ }
    let finals = []; const opened = Date.now();
    r.onresult = e => {
      if (this.r !== r) return;
      finals = []; let live = '';
      for (let i = 0; i < e.results.length; i++) { const s = e.results[i][0].transcript.trim(); if (!s) continue; if (e.results[i].isFinal) finals.push(s); else live += ' ' + s; }
      // Some phones send each final as "everything so far". Keep only the fullest one.
      if (mobile && finals.length > 1) finals = finals.filter((s, i) => !finals.slice(i + 1).some(n => n.toLowerCase().startsWith(s.toLowerCase())));
      this.phrase = finals.join(' '); this.interim = live.trim(); this.lastWord = Date.now(); this.quick = 0; this.beats.push(Date.now() - this.t0); this.emit();
    };
    r.onerror = e => {
      if (e.error === 'no-speech' || e.error === 'aborted') return;
      this.fatal = { 'not-allowed': new HearError('blocked', 'Cadence can’t use the microphone. Allow it in your browser’s site settings, then try again.'), 'service-not-allowed': new HearError('service', 'Speech recognition is turned off on this device. Switch to On this phone or Gemini in Settings.'),
        network: new HearError('network', 'Live words need a connection. You can switch to On this device in Settings to dictate offline.'), 'audio-capture': new HearError('nomic', 'No microphone found. Connect one and try again.'),
        'language-not-supported': new HearError('lang', 'Your browser can’t listen in this language. Pick another, or switch how Cadence hears you in Settings.') }[e.error] || new HearError(e.error, 'Listening stopped unexpectedly. Try again.');
    };
    r.onend = () => {
      if (this.r !== r) return;
      const tail = [this.phrase, this.interim].filter(Boolean).join(' '); if (tail) this.done.push(tail); this.phrase = this.interim = '';
      if (this.on && !this.fatal) {
        this.quick = Date.now() - opened < 900 ? this.quick + 1 : 0;
        if (this.quick < 6) { this.timer = setTimeout(() => this.on && this.open(), Math.min(1500, 120 * 2 ** this.quick)); return; }
        this.fatal = new HearError('stuck', 'Listening kept stopping. Check that no other app is using the microphone.');
      }
      this.on = false; this.emit(); this.ended?.(); if (this.fatal && !this.ended) this.onfatal?.(this.fatal);
    };
    try { r.start(); } catch { this.fatal = new HearError('mic', 'Listening didn’t start. Try again.'); this.on = false; setTimeout(() => this.onfatal?.(this.fatal)); }
  }
  get text() { return [...this.done, this.phrase].filter(Boolean).join(' '); }
  emit() { this.onwords?.(this.text, this.interim); }
  /** Moves settled words out, for meetings that run for an hour. */
  take() { const t = this.done.join(' '); this.done = []; return t; }
  stop() {
    this.on = false; clearTimeout(this.timer);
    return new Promise(ok => { const fin = () => { clearTimeout(t); if (this.r) { this.r.onend = this.r.onresult = null; } const all = [this.text, this.interim].filter(Boolean).join(' '); ok(all); }; const t = setTimeout(fin, 1800); this.ended = fin; try { this.r.stop(); } catch { fin(); } if (!this.r) fin(); });
  }
  cancel() { this.on = false; clearTimeout(this.timer); if (this.r) { this.r.onend = this.r.onresult = this.r.onerror = null; try { this.r.abort(); } catch { /* not running */ } } }
}
export async function localLive(lang) { try { return SR?.available ? (await SR.available({ langs: [lang], processLocally: true })) : 'unavailable'; } catch { return 'unavailable'; } }
export async function installLocalLive(lang) { try { return await SR.install({ langs: [lang], processLocally: true }); } catch { return false; } }

// ---------- One recording, whichever engine is hearing it ----------
export class Session {
  /** @param {{engine:string,lang:string,boost:boolean,silence:number,maxSecs?:number,onwords?:Function,onsilence?:Function,onfatal?:Function,onlimit?:Function}} o */
  constructor(o) { this.o = o; this.levels = []; this.t0 = 0; }
  async start() {
    const { engine } = this.o, live = engine === 'browser';
    if (live && !support.live) throw new HearError('nolive', 'This browser has no live speech. Choose On this device or Gemini in Settings.');
    // Phones give the microphone to one listener at a time, so live words there go without a second recorder.
    if (!live || !mobile) {
      this.mic = new Mic(this.o); this.mic.onlost = () => this.o.onfatal?.(new HearError('lost', 'The microphone was disconnected.'));
      try { await this.mic.start(); } catch (e) { this.mic = null; if (!live || e.code === 'blocked') throw e; }
      if (this.dead) { this.mic?.stop(); throw new HearError('cancelled', ''); }
    }
    if (live) {
      const local = !mobile && (await localLive(this.o.lang)) === 'available';
      if (this.dead) { this.mic?.stop(); throw new HearError('cancelled', ''); }
      this.local = local;
      this.live = new Live({ lang: this.o.lang, local, onwords: this.o.onwords, onfatal: e => this.o.onfatal?.(e) }); this.live.start();
    }
    this.t0 = Date.now(); this.heard = false; this.quietSince = Date.now(); let floor = .02;
    this.tick = setInterval(() => {
      const l = this.level; this.levels.push(l); const now = Date.now();
      if (this.mic) { floor = Math.min(floor * 1.01 + .0002, Math.max(.01, l * .9 + floor * .1), .08); if (l > floor * 2.2 + .03) { this.heard = true; this.quietSince = now; } }
      if (this.live) { if (this.live.lastWord > this.t0) this.heard = true; if (this.live.lastWord > this.quietSince) this.quietSince = this.live.lastWord; }
      if (this.o.silence && this.heard && now - this.quietSince > this.o.silence * 1000) { this.quietSince = Infinity; this.o.onsilence?.(); }
      if (this.o.maxSecs && this.secs >= this.o.maxSecs && !this.limited) { this.limited = true; this.o.onlimit?.(); }
    }, 60);
  }
  get secs() { return this.t0 ? (Date.now() - this.t0) / 1000 : 0; }
  /** 0 to 1. Without a second recorder, the shape follows the arrival of words. */
  get level() { if (this.mic) return this.mic.level; const since = Date.now() - (this.live?.lastWord || 0); return since < 700 && this.live?.beats.length ? .25 + .5 * (1 - since / 700) * (.6 + .4 * Math.sin(Date.now() / 90)) : .04; }
  async stop() {
    clearInterval(this.tick); this.dead = true; const secs = this.secs; let pcm = null;
    const text = this.live ? await this.live.stop() : null;
    if (this.mic) { const raw = this.mic.take(), rate = this.mic.rate; this.mic.stop(); pcm = await to16k(raw, rate); }
    return { text, pcm, secs, print: shape(this.levels), error: this.live?.fatal };
  }
  cancel() { this.dead = true; clearInterval(this.tick); this.live?.cancel(); this.mic?.stop(); }
}
/** 48 bars that sum up how the recording sounded. */
export function shape(levels, n = 48) {
  if (levels.length < 4) return []; const out = [];
  for (let i = 0; i < n; i++) { const a = Math.floor(i * levels.length / n), b = Math.max(a + 1, Math.floor((i + 1) * levels.length / n)); let m = 0; for (let k = a; k < b; k++) m = Math.max(m, levels[k] || 0); out.push(m); }
  const top = Math.max(...out); return top < .05 ? [] : out.map(x => +(Math.max(.06, x / top)).toFixed(2));
}

// ---------- Whisper on this device ----------
export const MODELS = { tiny: { name: 'Small', size: 42 }, base: { name: 'Better', size: 78 } };
let worker = null, jobs = new Map(), n = 0, onprogress = null;
function ask(msg, transfer) {
  if (!worker) {
    worker = new Worker(new URL('./whisper-worker.js', import.meta.url), { type: 'module' });
    worker.onmessage = ({ data }) => { if (data.progress) { onprogress?.(data.progress); return; } const j = jobs.get(data.id); jobs.delete(data.id); if (j) data.error ? j.no(new HearError('device', data.error)) : j.ok(data.result); };
    worker.onerror = e => { e.preventDefault(); for (const j of jobs.values()) j.no(new HearError('device', 'On-device speech couldn’t start in this browser.')); jobs.clear(); worker.terminate(); worker = null; };
  }
  return new Promise((ok, no) => { const id = ++n; jobs.set(id, { ok, no }); worker.postMessage({ id, ...msg }, transfer || []); });
}
export const prepareDevice = (model, progress) => { onprogress = progress; return ask({ do: 'load', model }); };
export const cancelDevice = () => { worker?.terminate(); worker = null; for (const j of jobs.values()) j.no(new HearError('cancelled', 'Stopped.')); jobs.clear(); };
export function hearOnDevice(pcm, { model, lang }) { const copy = pcm.slice(); return ask({ do: 'hear', model, lang: (lang || 'en').split('-')[0], pcm: copy }, [copy.buffer]); }
