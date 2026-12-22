import { cleanUp, diffWords, findCorrection } from './cleanup.js';
import * as store from './store.js';
import { state, save, uid, PLACES, TONES } from './store.js';
import * as speech from './speech.js';
import * as ai from './ai.js';
import { findTodo, pickHighlights, googleCalendar, ics } from './todos.js';
import { h, ic, $, put, toast, openSheet, closeSheet, sheetOpen, drawWave, print, clock, length, dayKey, dayName, timeOf, download, copy, hush } from './ui.js';

const LANGS = { 'en-IN': 'English (India)', 'en-US': 'English (US)', 'en-GB': 'English (UK)', 'hi-IN': 'Hindi, हिन्दी', 'kn-IN': 'Kannada, ಕನ್ನಡ', 'ta-IN': 'Tamil, தமிழ்', 'te-IN': 'Telugu, తెలుగు', 'ml-IN': 'Malayalam, മലയാളം', 'mr-IN': 'Marathi, मराठी', 'bn-IN': 'Bengali, বাংলা', 'gu-IN': 'Gujarati, ગુજરાતી', 'es-ES': 'Spanish', 'fr-FR': 'French', 'de-DE': 'German', 'pt-BR': 'Portuguese', 'it-IT': 'Italian', 'ja-JP': 'Japanese', 'ko-KR': 'Korean', 'ar-SA': 'Arabic', 'id-ID': 'Indonesian' };
const MODELS_G = ['gemini-3.5-flash-lite', 'gemini-3.8-flash'];
const DEVICE = speech.mobile ? 'On this phone' : 'On this computer';
const framed = window.top !== window;
const place = () => PLACES.find(p => p.id === state.place), tone = (id = state.place) => state.tones[id] || PLACES.find(p => p.id === id).tone;
const hasKey = () => !!state.key, cfg = () => ({ key: state.key, model: state.model });
const LOGO = h`<svg viewBox="48 60 440 384" aria-hidden="true"><path d="M388 196C388 338 306 416 186 416H86a14 14 0 0 1-8-25c62-42 90-108 94-195a108 108 0 0 1 216 0z"/><path class="beak" d="M394 168l54 26a8 8 0 0 1 0 14l-54 26z"/><circle class="beak" cx="304" cy="184" r="33"/><circle class="pupil" cx="312" cy="184" r="15"/><path class="wing" d="M214 312v32M254 280v80M294 302v36"/></svg>`;

// Short-lived things that never need saving.
let rec = null, meet = null, busy = null, reply = '', offerTodo = null, offerWord = null, showDiff = false, past = [], find = '', openMeeting = null, mtab = 'lines', wtab = 'words', shown = 30, wake = null, sel = null, clipUrl = null, player = null, lastPcm = null;

// ---------- Frame ----------
const TABS = [['dictate', 'Dictate', 'audio-lines'], ['meetings', 'Meetings', 'users'], ['todos', 'To-do', 'list-todo'], ['words', 'Words', 'book-a']];
function frame() {
  put($('#top'), h`<span class="brand">${LOGO}Cadence</span><span class="row"><button class="ico" data-do="guide" aria-label="What you can say">${ic('circle-help')}</button><button class="ico" data-do="settings" aria-label="Settings">${ic('settings')}</button></span>`);
  put($('#dock'), h`<button class="micbtn" id="mic" aria-label="${meet ? 'Go to the meeting being recorded' : 'Start dictating'}">${ic('mic')}</button><span class="hint">Press Space to talk</span>`);
  nav();
}
function nav() {
  const open = state.todos.filter(t => !t.done).length;
  put($('#nav'), h`${TABS.map(([id, n, i]) => h`<button data-do="tab" data-id="${id}" ${state.tab === id ? h`aria-current="page"` : ''}>${ic(i)}<span>${n}</span>${id === 'todos' && open ? h`<span class="n">${open > 99 ? '99+' : open}<span class="sr"> open</span></span>` : ''}</button>`)}<button class="extra first" data-do="guide">${ic('circle-help')}<span>What you can say</span></button><button class="extra" data-do="settings">${ic('settings')}<span>Settings</span></button>`);
}
const VIEWS = { dictate: viewDictate, meetings: viewMeetings, todos: viewTodos, words: viewWords };
function render() { put($('#main'), VIEWS[state.tab]()); nav(); if (state.tab === 'dictate') size(); }
const size = () => { const t = $('#draft'); if (t && !CSS.supports('field-sizing', 'content')) { t.style.height = 'auto'; t.style.height = t.scrollHeight + 'px'; } };
function theme() {
  const dark = state.theme === 'dark' || (state.theme === 'system' && matchMedia('(prefers-color-scheme:dark)').matches);
  document.documentElement.dataset.theme = dark ? 'dark' : 'light'; $('meta[name=theme-color]').content = rec || busy ? '#FFB31A' : dark ? '#170C1F' : '#FBFAFC';
}
matchMedia('(prefers-color-scheme:dark)').addEventListener('change', theme);

// ---------- Dictate ----------
const SAMPLES = [
  { place: 'message', name: 'Change your mind mid-sentence', raw: 'um hey team lets meet at 2 pm actually 3 pm tomorrow to uh review the budget' },
  { place: 'note', name: 'Speak a list', raw: 'for the launch we need number one a landing page number two a demo video and number three ten early users' },
  { place: 'code', name: 'Say code names', raw: 'refactor camel case get user profile in app tsx and update snake case max retry count inside auth py', files: ['src/App.tsx', 'api/auth.py'] },
  { place: 'message', name: 'Mix languages', raw: 'bro kal 5 pm actually 6 pm milte hain coffee ke liye near JP Nagar' },
  { place: 'note', name: 'Set a reminder', raw: 'remind me to send the invoice to Priya tomorrow at 10 am' },
];
const options = (files = state.files) => ({ rules: state.rules, dictionary: state.dictionary, snippets: state.snippets, tone: tone(), code: place().code, files, script: state.script });

function viewDictate() {
  const d = state.draft, entry = d && state.history.find(x => x.id === d.id), changed = d?.raw && d.raw.trim() !== d.text.trim();
  return h`<div class="seg places" role="group" aria-label="Where this is going">${PLACES.map(p => h`<button data-do="place" data-id="${p.id}" aria-pressed="${p.id === state.place}">${p.name}</button>`)}</div>
  ${reply && h`<div class="replying">${ic('reply')}<span>Replying to: ${reply}</span><button class="ico" data-do="replyclear" aria-label="Stop replying to this">${ic('x')}</button></div>`}
  ${d ? h`<section class="paper"><label class="sr" for="draft">Your text</label><textarea id="draft" rows="3" spellcheck="true" placeholder="Your words appear here.">${d.text}</textarea>
    <div class="acts"><button class="btn solid" data-do="copy">${ic('copy')}Copy</button>${navigator.share && h`<button class="btn" data-do="share">${ic('share-2')}Share</button>`}<button class="btn" data-do="rewrite">${ic('wand-sparkles')}Rewrite</button><button class="btn" data-do="more">${ic('mic')}Add more</button>${past.length ? h`<button class="ico" data-do="undo" aria-label="Undo">${ic('undo-2')}</button>` : ''}<button class="ico" data-do="done" aria-label="Close this text">${ic('x')}</button></div>
    <div id="offers">${offers()}</div>
    <div class="made wrap">${entry?.audio && h`<button class="link" data-do="play" data-id="${entry.id}">${ic(player ? 'pause' : 'play')}${player ? 'Stop' : 'Play recording'}</button>`}${changed && h`<button class="link" data-do="diff" aria-expanded="${showDiff}">${showDiff ? 'Hide what changed' : 'See what changed'}</button>`}</div>
    ${changed && showDiff ? h`<div class="diff">${diffWords(d.raw, d.text).map(x => x.t === 'del' ? h`<del>${x.s}</del>` : x.t === 'add' ? h`<ins>${x.s}</ins>` : x.s)}</div><button class="link" data-do="useraw">Use my exact words</button>` : ''}
  </section>` : h`<section class="hero"><h1>${state.history.length ? 'What do you want to say?' : 'Tap the microphone and talk.'}</h1><p>${state.history.length ? toneLine() : 'Cadence drops the ums, follows your corrections and hands back text you can paste anywhere.'}</p>${!reply && h`<button class="link" data-do="reply">${ic('reply')}Reply to a message</button>`}</section>`}
  ${state.history.length ? h`${!d && stats()}${log()}` : !d ? h`<section><h3>Or see it work first</h3><div class="samples">${SAMPLES.map((s, i) => h`<button data-do="sample" data-id="${i}"><span>${s.name}<small>“${s.raw.length > 62 ? s.raw.slice(0, 60).replace(/\s\S*$/, '') + '…' : s.raw}”</small></span>${ic('play')}</button>`)}</div></section>` : ''}`;
}
const toneLine = () => ({ message: 'Natural and quick, ready to paste into a chat.', email: 'Full sentences, ready to send.', note: 'Tidy notes in your own words.', code: 'Say “camel case” or a file name and it comes out as code.' })[state.place];
function offers() {
  return h`${offerWord && h`<div class="offer"><div>Always write <b>${offerWord.term}</b> when Cadence hears “${offerWord.heard}”?</div><button class="btn" data-do="learn">Always</button><button class="ico" data-do="nolearn" aria-label="No">${ic('x')}</button></div>`}
  ${offerTodo && h`<div class="offer"><div>${offerTodo.title}<div class="dim small">${dueText(offerTodo) || 'No date'}${offerTodo.who ? `, for ${offerTodo.who}` : ''}</div></div><button class="btn" data-do="addtodo">${ic('plus')}Add to-do</button><button class="ico" data-do="notodo" aria-label="Dismiss">${ic('x')}</button></div>`}`;
}
function log() {
  const q = find.toLowerCase(), all = state.history.filter(x => x.id !== state.draft?.id && (!q || (x.text + ' ' + x.raw).toLowerCase().includes(q)));
  const groups = []; for (const x of all.slice(0, shown)) { const k = dayName(x.at); if (groups[groups.length - 1]?.k !== k) groups.push({ k, v: [] }); groups[groups.length - 1].v.push(x); }
  return h`<section class="days" id="log">${state.history.length > 6 ? h`<div class="find">${ic('search')}<input class="in" id="find" type="search" placeholder="Search what you’ve said" aria-label="Search what you’ve said" value="${find}"></div>` : ''}<div id="loglist">${groups.map(g => h`<h3>${g.k}</h3>${g.v.map(x => x.failed ? h`<div class="item"><div class="open"><div class="t">This one wasn’t written down.</div><div class="dim small">${x.failed}</div><div class="row wrap" style="margin-top:8px"><button class="btn" data-do="retry" data-id="${x.id}">${ic('rotate-cw')}Try again</button><button class="btn plain" data-do="drop" data-id="${x.id}">Delete</button></div></div></div>` : h`<div class="item"><button class="open" data-do="open" data-id="${x.id}"><span class="t">${x.text}</span><span class="m">${print(x.print)}<span>${timeOf(x.at)}, ${PLACES.find(p => p.id === x.place).name.toLowerCase()}</span></span></button><button class="ico" data-do="copyitem" data-id="${x.id}" aria-label="Copy">${ic('copy')}</button></div>`)}`)}${!all.length && q ? h`<p class="empty">Nothing matches “${find}”.</p>` : ''}${all.length > shown ? h`<button class="btn" data-do="older" style="margin-top:14px">Show older</button>` : ''}</div></section>`;
}
function summary() {
  const { words, secs, days } = state.totals, start = new Date(); start.setDate(start.getDate() - 6); let week = 0; for (const [k, v] of Object.entries(days)) if (k >= dayKey(start)) week += v;
  let streak = 0; const d = new Date(); if (!days[dayKey(d)]) d.setDate(d.getDate() - 1); while (days[dayKey(d)]) { streak++; d.setDate(d.getDate() - 1); }
  return { words, week, streak, wpm: secs > 20 ? Math.round(words / secs * 60) : 0, saved: Math.max(0, words / 40 - secs / 60) };
}
function stats() { const s = summary(); return s.words ? h`<button class="sumline" data-do="stats"><span><b>${s.week.toLocaleString()} words</b> this week${s.saved >= 1 ? `, about ${length(s.saved * 60)} saved in all` : ''}</span>${ic('chevron-right')}</button>` : ''; }

function setDraft(text, raw, id, keepPast) { if (!keepPast) past = []; showDiff = false; offerWord = null; state.draft = { text, raw, id }; if (raw && cleanUp(raw, options()).text === text) state.draft.auto = text; save(); }
function remember(text) { if (state.draft && state.draft.text !== text) past.push(state.draft.text); if (past.length > 30) past.shift(); }
function writeDraft(text) { const d = state.draft; d.text = text; const e = state.history.find(x => x.id === d.id); if (e) e.text = text; save(); }

let base = '', learnTimer = 0;
document.addEventListener('focusin', e => { if (e.target.id === 'draft') base = e.target.value; });
document.addEventListener('selectionchange', () => { const t = document.activeElement; if (t?.id === 'draft') sel = t.selectionEnd > t.selectionStart ? [t.selectionStart, t.selectionEnd] : null; });
document.addEventListener('input', e => {
  const t = e.target;
  if (t.id === 'draft') { writeDraft(t.value); size(); clearTimeout(learnTimer); learnTimer = setTimeout(() => { const w = findCorrection(base, t.value); if (w && !state.dictionary.some(x => x.term === w.term && x.heard.toLowerCase() === w.heard.toLowerCase())) { offerWord = w; const o = $('#offers'); if (o) put(o, offers()); } }, 1100); }
  else if (t.id === 'find') { find = t.value; shown = 30; const box = document.createElement('div'); put(box, log()); $('#loglist').replaceWith($('#loglist', box)); }
  else if (t.id === 'mtitle') { openMeeting.title = t.value; save(); } else if (t.id === 'mnotes') { openMeeting.notes = t.value; save(); }
});

// ---------- Recording ----------
async function stayAwake(on) { try { if (on) wake ||= await navigator.wakeLock?.request('screen'); else { await wake?.release(); wake = null; } } catch { wake = null; } }
document.addEventListener('visibilitychange', () => { if (document.hidden) store.saveNow(); else if (rec || meet) { wake = null; stayAwake(true); } });
addEventListener('pagehide', store.saveNow);

function ready(engine) {
  if (engine === 'gemini' && !hasKey()) { settings('hear'); toast('Add your Gemini key first, or choose another way to listen.'); return false; }
  if (engine === 'device' && !state.device.ready[state.device.model]) { settings('hear'); toast('Download the speech model first. It only happens once.'); return false; }
  return true;
}
const explain = e => framed && ['blocked', 'insecure', 'mic', 'service'].includes(e.code) ? 'The microphone is off inside this preview. Try one of the samples, or open Cadence at its own address.' : e.message;

async function startRec(mode = 'new', command = false) {
  if (rec || busy) return; if (meet) { goMeeting(meet.m); return; } if (!ready(state.engine)) return;
  stopPlay(); closeSheet(); hush(); speech.wakeAudio(); const engine = state.engine;
  const s = new speech.Session({ engine, lang: state.lang, boost: state.boost, silence: state.silence, maxSecs: engine === 'browser' ? 0 : 300, onsilence: () => stopRec(), onlimit: () => { toast('That’s five minutes, so Cadence stopped to write it up.'); stopRec(); },
    onwords: (t, live) => { const p = $('#stage .words'); if (p && rec?.s === s) { put(p, h`<p>${t} <em>${live}</em></p>`); p.scrollTop = p.scrollHeight; } },
    onfatal: e => { if (rec?.s !== s) return; if (s.live?.text || s.mic?.secs > 1) { toast(explain(e)); stopRec(); } else { cancelRec(); toast(explain(e)); } } });
  rec = { s, mode, command, engine }; stage(); stayAwake(true); if (state.sounds) speech.chime('start'); navigator.vibrate?.(12);
  try { await s.start(); if (rec?.s === s) loop(); } catch (e) { if (rec?.s === s) { endStage(); rec = null; stayAwake(false); theme(); if (e.code !== 'cancelled') toast(explain(e), e.code === 'nolive' ? { label: 'Settings', fn: () => settings('hear') } : null); } }
}
function stage() {
  const el = $('#stage'), live = rec.engine === 'browser'; el.hidden = false; el.className = 'in'; theme();
  put(el, h`<div class="bar"><span>${rec.command ? 'Say how to change it' : rec.mode === 'add' ? 'Adding to your text' : reply ? 'Replying' : place().name}</span><button class="ico" data-do="cancelrec" aria-label="Cancel recording">${ic('x')}</button></div>
  <div class="words"><p>Listening<span class="tip" style="display:block">${rec.command ? '“Make it shorter”, “turn this into bullets”, “translate to Kannada”.' : live ? 'Your words appear here as you speak.' : 'Talk as long as you like. The words appear when you stop.'}</span></p></div>
  <canvas></canvas><div class="foot"><time>0:00</time><button class="stopbtn" data-do="stoprec" aria-label="Stop and write it up"><i></i></button><span class="small">${LANGS[state.lang].split(/[ ,(]/)[0]}</span></div>`);
  $('.stopbtn', el).focus({ preventScroll: true });
}
function loop() { if (!rec) return; const c = $('#stage canvas'); if (c) { drawWave(c, rec.s.levels, true); const t = $('#stage time'), v = clock(rec.s.secs); if (t.textContent !== v) t.textContent = v; } requestAnimationFrame(loop); }
const endStage = () => { $('#stage').hidden = true; $('#stage').innerHTML = ''; if (document.activeElement === document.body) $('#mic')?.focus({ preventScroll: true }); };
function cancelRec() { if (busy) { busy.abort(); speech.cancelDevice(); return; } if (!rec) return; rec.s.cancel(); rec = null; endStage(); stayAwake(false); theme(); }

async function stopRec() {
  if (!rec || rec.stopping) return; const r = rec; r.stopping = true;
  if (!r.s.t0) { cancelRec(); return; }
  const stop = $('#stage .stopbtn'); stop?.classList.add('busy'); stop?.setAttribute('aria-label', 'Writing it up'); if (state.sounds) speech.chime('stop'); navigator.vibrate?.(8);
  if (r.engine !== 'browser') { const w = $('#stage .words'); if (w) put(w, h`<p>Writing it up</p>`); }
  const res = await r.s.stop(); rec = null; busy = new AbortController(); const mine = busy;
  try { r.command ? await finishCommand(r, res, mine.signal) : await finish(r, res, mine.signal); } catch (e) { if (!mine.signal.aborted) toast(e.message || 'Something went wrong. Try again.'); }
  busy = null; stayAwake(false); endStage(); theme(); if (!r.command) state.tab = 'dictate'; render(); if (res.error && res.text) toast(explain(res.error));
}
/** Speech to raw words with whichever engine heard it. Gemini also returns finished text. */
async function transcribe(engine, res, signal, ctx) {
  if (engine === 'browser') return { raw: res.text || '' };
  if (!res.pcm || speech.isSilent(res.pcm)) return { raw: '' };
  if (engine === 'device') return { raw: await speech.hearOnDevice(res.pcm, { model: state.device.model, lang: state.lang }) };
  return ai.hearWithGemini(cfg(), speech.toWav(res.pcm), ctx, signal);
}
const context = () => ({ tone: tone(), code: place().code, placeName: place().name.toLowerCase() + ' (' + place().hint + ')', files: state.files, dictionary: state.dictionary, snippets: state.snippets, script: state.script, langName: LANGS[state.lang], reply });

async function finish(r, res, signal, id = uid('h')) {
  let heard;
  try { heard = await transcribe(r.engine, res, signal, context()); } catch (e) {
    if (signal.aborted || e.code === 'cancelled') return;
    lastPcm = { id, pcm: res.pcm, r, secs: res.secs, print: res.print }; const entry = { id, at: Date.now(), place: state.place, raw: '', text: '', secs: res.secs, words: 0, print: res.print, audio: false, failed: e.message };
    if (state.save) try { await store.putClip(id, speech.toWav(res.pcm)); entry.audio = true; } catch { /* kept in memory instead */ }
    if (!state.history.some(x => x.id === id)) state.history.unshift(entry); else state.history.find(x => x.id === id).failed = e.message; save(); toast('Your recording is safe. You can try again from the list.'); return;
  }
  if (signal.aborted) return;
  const raw = heard.raw.trim();
  if (!raw && !heard.text) { if (!res.error) toast('Cadence didn’t hear any words. Check your microphone and try again.'); else throw new Error(explain(res.error)); return; }
  let text = heard.text || cleanUp(raw, options()).text;
  if (!heard.text && hasKey() && state.polish) try { text = await ai.polish(cfg(), raw, context(), signal); } catch (e) { if (signal.aborted) return; toast(`${e.message} Cadence tidied it here instead.`); }
  if (!text) { toast('There was nothing left to write once the ums were gone.'); return; }
  land(text, raw, r, res, id);
  if (state.save && state.keepAudio && res.pcm && r.mode !== 'add') { const e = state.history.find(x => x.id === id); try { if (e) { await store.putClip(id, speech.toWav(res.pcm)); e.audio = true; store.trimClips(); } } catch { /* no room for audio, the text is what matters */ } }
  else if (state.save) store.dropClip(id);
}
function land(text, raw, r, res, id) {
  const words = text.trim().split(/\s+/).length, old = state.history.findIndex(x => x.id === id && x.failed); if (old >= 0) state.history.splice(old, 1);
  if (state.save) { const k = dayKey(Date.now()); state.totals.words += words; state.totals.secs += res.secs; state.totals.days[k] = (state.totals.days[k] || 0) + words; }
  if (r.mode === 'add' && state.draft) { remember(''); const d = state.draft, join = /\n$/.test(d.text) || !d.text ? '' : /^\d+\. /.test(text) ? '\n' : ' '; past[past.length - 1] = d.text; d.raw = (d.raw + ' ' + raw).trim(); writeDraft(d.text + join + text); const e = state.history.find(x => x.id === d.id); if (e) { e.raw = d.raw; e.words += words; e.secs += res.secs; } }
  else { if (state.save) state.history.unshift({ id, at: Date.now(), place: state.place, raw, text, secs: res.secs, words, print: res.print || [], audio: false, failed: '' }); if (state.history.length > 1000) state.history.pop(); setDraft(text, raw, state.save ? id : ''); }
  offerTodo = findTodo(text); find = ''; save(); scrollTo(0, 0);
  if (state.autocopy) copy(state.draft.text).then(ok => ok && toast('Copied. Paste it anywhere.'));
}
async function retry(id) {
  const e = state.history.find(x => x.id === id); if (!e || busy) return; const engine = state.engine === 'browser' ? (hasKey() ? 'gemini' : 'device') : state.engine; if (!ready(engine)) return;
  let pcm = lastPcm?.id === id ? lastPcm.pcm : null; if (!pcm) { const b = await store.getClip(id).catch(() => null); if (!b) { toast('That recording is no longer on this device.'); return; } pcm = await speech.fromWav(b); }
  rec = { s: { levels: [], secs: e.secs }, engine, mode: 'new' }; stage(); rec = null; $('#stage .stopbtn').classList.add('busy'); put($('#stage .words'), h`<p>Writing it up</p>`); busy = new AbortController(); state.place = e.place;
  try { await finish({ engine, mode: 'new' }, { pcm, secs: e.secs, print: e.print }, busy.signal, id); } catch (x) { toast(x.message); } busy = null; endStage(); theme(); render();
}

// The microphone button: tap to start and stop, or hold while talking.
let press = 0, held = false;
document.addEventListener('pointerdown', e => { if (!e.target.closest?.('#mic') || e.button) return; held = false; speech.wakeAudio(); press = setTimeout(() => { press = 0; held = true; if (!meet) startRec(); }, 380); });
const lift = () => { if (press) { clearTimeout(press); press = 0; } else if (held) { setTimeout(() => { held = false; }, 60); if (rec) stopRec(); } };
document.addEventListener('pointerup', lift); document.addEventListener('pointercancel', () => { if (!held) lift(); }); document.addEventListener('touchend', () => { if (held) lift(); });
document.addEventListener('contextmenu', e => { if (e.target.closest?.('#mic')) e.preventDefault(); });
document.addEventListener('keydown', e => {
  const field = e.target.closest?.('input,textarea,select,[contenteditable]'), btn = e.target.closest?.('button,a,summary');
  if (e.key === 'Escape' && (rec || busy)) { e.preventDefault(); cancelRec(); }
  else if (e.code === 'Space' && !e.repeat && !sheetOpen() && (e.ctrlKey || (!field && (!btn || rec)))) { e.preventDefault(); rec ? stopRec() : startRec(); }
  else if ((e.ctrlKey || e.metaKey) && e.key === 'Enter' && e.target.id === 'draft') DO.copy();
});

function sample(i) {
  const s = SAMPLES[i]; closeSheet(); hush(); state.place = s.place; state.tab = 'dictate'; rec = { s: { levels: [] }, engine: 'browser', mode: 'new' }; stage(); const el = $('#stage'); $('.bar span', el).textContent = 'Sample'; $('.foot .small', el).textContent = 'No microphone';
  const words = s.raw.split(' '); let n = 0; const levels = [], my = rec, t0 = Date.now(); const tick = setInterval(() => { if (rec !== my) { clearInterval(tick); return; } levels.push(.2 + .65 * Math.abs(Math.sin(levels.length * .5) * Math.sin(levels.length * .13 + 1))); drawWave($('canvas', el), levels, true); $('time', el).textContent = clock((Date.now() - t0) / 1000);
    if (levels.length % 4 === 0) { n++; put($('.words', el), h`<p>${words.slice(0, n - 1).join(' ')} <em>${words[n - 1] || ''}</em></p>`); if (n > words.length + 2) my.finish(); } }, 50);
  my.finish = () => { clearInterval(tick); rec = null; endStage(); theme(); setDraft(cleanUp(s.raw, options(s.files || state.files)).text, s.raw, ''); showDiff = true; offerTodo = findTodo(state.draft.text); render(); scrollTo(0, 0); };
  my.s = { levels, secs: 0, cancel() { clearInterval(tick); }, t0: 0 }; my.stopping = true;
}

// ---------- Rewriting ----------
const LOCAL = {
  bullets: t => t.split(/\n+|(?<=[.!?])\s+/).map(s => s.trim().replace(/^(?:[-•*]|\d+[.)])\s*/, '')).filter(Boolean).map(s => '- ' + s.replace(/\.$/, '')).join('\n'),
  formal: t => cleanUp(t, { tone: 'formal', rules: { punctuation: false, fillers: false, backtrack: false, lists: false, snippets: false } }).text,
  para: t => t.split('\n').map(s => s.trim().replace(/^(?:[-•*]|\d+[.)])\s*/, '')).filter(Boolean).map(s => /[.!?:]$/.test(s) ? s : s + '.').join(' '),
};
const ASK = [['Shorter', 'Make it about half as long without losing any fact.'], ['Friendlier', 'Make it warmer and more personal, without gushing.'], ['Clearer', 'Make it clearer and easier to follow. Keep the tone.'], ['As an email', 'Turn it into a complete email with a subject line, greeting and sign-off. Leave the sender name as [your name] if it is unknown.'], ['As a prompt', 'Turn it into a clear, structured prompt for an AI coding assistant: goal, context, requirements.'], ['In English', 'Translate it into natural English.'], ['In Kannada', 'Translate it into natural, everyday Kannada in Kannada script.'], ['In Hindi', 'Translate it into natural, everyday Hindi in Devanagari script.']];
function rewriteSheet() {
  const part = sel && state.draft.text.slice(...sel).trim();
  openSheet('Rewrite', h`${part && h`<p class="note">Only the part you selected: “${part.slice(0, 90)}${part.length > 90 ? '…' : ''}”</p>`}
  <div class="sec"><div class="menu"><button data-do="local" data-id="bullets">${ic('list-todo')}<span>Bullet points</span></button><button data-do="local" data-id="para">${ic('audio-lines')}<span>One paragraph</span></button><button data-do="local" data-id="formal">${ic('book-a')}<span>Formal wording<small>Writes out “can’t”, “we’ll” and similar</small></span></button></div></div>
  <div class="sec"><h3>With Gemini</h3>${hasKey() ? h`<div class="who" style="margin:0 0 16px">${ASK.map(([n], i) => h`<button class="chip" data-do="ask" data-id="${i}">${n}</button>`)}</div><form data-form="ask" class="row"><input class="in" name="q" placeholder="Or say what to change" aria-label="What to change" autocomplete="off" required><button class="btn solid">Change</button><button type="button" class="btn mic" data-do="saycmd" aria-label="Say it instead" style="padding:0 13px">${ic('mic')}</button></form>` : h`<p class="dim">Shorten, change tone, translate, or ask for anything in your own words. This needs a Gemini key of your own.</p><button class="btn" data-do="hearset" style="margin-top:12px">${ic('key-round')}Add a key</button>`}</div>`);
}
function applyRewrite(out) { const t = state.draft.text, s = sel; remember(null); writeDraft(s ? t.slice(0, s[0]) + out + t.slice(s[1]) : out); sel = null; closeSheet(); render(); toast('Changed.', { label: 'Undo', fn: DO.undo }); }
async function askGemini(q) {
  const t = sel ? state.draft.text.slice(...sel) : state.draft.text; if (!t.trim()) return; const id = state.draft.id, before = state.draft.text;
  openSheet('Rewrite', h`<p class="note">Asking Gemini. This usually takes a few seconds.</p>`);
  try { const out = await ai.rewrite(cfg(), t, q); if (state.draft?.id !== id || state.draft.text !== before) { closeSheet(); toast('Your text changed in the meantime, so the rewrite was dropped.'); return; } applyRewrite(out); } catch (e) { closeSheet(); toast(e.message); }
}
async function finishCommand(r, res, signal) { const { raw } = await transcribe(r.engine, res, signal, { ...context(), reply: '', tone: 'casual' }); if (signal.aborted) return; if (!raw.trim()) { toast('Cadence didn’t catch that. Try again.'); return; } setTimeout(() => askGemini(raw)); }

// ---------- Meetings ----------
function viewMeetings() {
  if (openMeeting) return viewMeeting(openMeeting);
  return h`<div class="head"><h1>Meetings</h1>${state.meetings.length ? h`<button class="btn mic" data-do="newmeeting">${ic('mic')}Record</button>` : ''}</div>${state.meetings.length ? h`<div class="list">${state.meetings.map(m => h`<button class="mrow" data-do="meeting" data-id="${m.id}"><span class="grow"><h3>${m.title || 'Untitled meeting'}</h3><small>${meet?.m === m ? 'Recording now' : `${dayName(m.at)}, ${length(m.secs)}`}</small></span>${ic('chevron-right')}</button>`)}</div>` : h`<div class="empty"><p>Put your phone or laptop on the table and record. Cadence writes the conversation down, keeps your notes beside it and pulls out who agreed to do what. Nothing joins the call.</p><p style="margin-top:12px">Ask everyone first. In many places recording needs their consent.</p><button class="btn mic" data-do="newmeeting">${ic('mic')}Record a meeting</button></div>`}`;
}
function viewMeeting(m) {
  const on = meet?.m === m;
  return h`<button class="back" data-do="meetings">${ic('chevron-left')}Meetings</button><input class="title" id="mtitle" value="${m.title}" placeholder="Untitled meeting" aria-label="Meeting title">
  ${on ? h`<div class="live"><time>${clock(m.secs)}</time><canvas></canvas><button class="stopbtn" data-do="stopmeeting" aria-label="Stop recording"><i></i></button></div><div class="small dim">Who’s talking? Tap a name as people take turns.</div><div class="who">${['Me', ...m.people].map(p => h`<button class="chip" data-do="who" data-id="${p}" aria-pressed="${meet.who === p}">${p}</button>`)}<button class="chip" data-do="addperson">${ic('plus')}Person</button></div>` : h`<div class="row wrap" style="margin:14px 0 16px"><span class="dim grow">${dayName(m.at)}, ${length(m.secs)}</span><button class="btn" data-do="resume">${ic('mic')}Continue</button><button class="ico" data-do="sharemeeting" aria-label="Copy or share this meeting">${ic('share-2')}</button><button class="ico" data-do="dropmeeting" aria-label="Delete this meeting">${ic('trash-2')}</button></div>`}
  <div class="seg" role="tablist" style="margin:12px 0 14px">${[['lines', 'Transcript'], ['notes', 'My notes'], ['recap', 'Recap']].map(([id, n]) => h`<button role="tab" data-do="mtab" data-id="${id}" aria-selected="${mtab === id}">${n}</button>`)}</div><div id="mbody">${mbody(m)}</div>`;
}
function mbody(m) {
  if (mtab === 'notes') return h`<textarea class="in" id="mnotes" rows="12" placeholder="Only you see these. They help the recap know what mattered." aria-label="My notes">${m.notes}</textarea>`;
  if (mtab === 'recap') {
    if (!m.lines.length) return h`<p class="empty">Record something first and the recap will appear here.</p>`;
    const r = m.recap, button = hasKey() ? h`<button class="btn ${r?.by === 'gemini' ? '' : 'solid'}" data-do="recap">${ic('wand-sparkles')}${r?.by === 'gemini' ? 'Write it again' : 'Write a recap with Gemini'}</button>` : h`<button class="btn" data-do="hearset">${ic('key-round')}Add a Gemini key for a written recap</button>`;
    return h`<div class="recap">${r ? h`${r.by === 'device' ? h`<p class="dim small" style="margin-bottom:16px">These are lines picked out of the transcript, word for word.</p>` : ''}${r.points.length ? h`<h3>${r.by === 'device' ? 'Worth a look' : 'What was said'}</h3><ul>${r.points.map(p => h`<li>${p}</li>`)}</ul>` : ''}${r.decisions.length ? h`<h3>Decided</h3><ul>${r.decisions.map(p => h`<li>${p}</li>`)}</ul>` : ''}${r.actions.length ? h`<h3>To do</h3><div class="list" style="margin:4px 0 20px">${r.actions.map((a, i) => h`<div class="word"><div>${a.text}${a.who ? h`<small>${a.who}</small>` : ''}</div>${a.sent ? h`<span class="dim small">Added</span>` : h`<button class="btn" data-do="acttodo" data-id="${i}">${ic('plus')}To-do</button>`}</div>`)}</div>` : ''}${!r.points.length && !r.decisions.length && !r.actions.length ? h`<p class="dim" style="margin-bottom:16px">Nothing stood out. The full transcript is one tab over.</p>` : ''}` : ''}${button}</div>`;
  }
  return m.lines.length ? h`<div>${m.lines.map(l => h`<div class="line"><time>${clock(l.t)}</time><button data-do="line" data-id="${l.id}">${l.who ? h`<b>${l.who}</b>` : ''}${l.text}</button></div>`)}</div>` : h`<p class="empty">${meet?.m === m ? (state.engine === 'browser' ? 'Words appear here as people talk.' : 'Words appear here every half minute or so.') : 'Nothing recorded yet.'}</p>`;
}
const goMeeting = m => { openMeeting = m; state.tab = 'meetings'; render(); scrollTo(0, 0); };
function heardInMeeting(M, text, t, who) {
  text = cleanUp(text, { ...options([]), tone: 'casual', code: false, rules: { ...state.rules, backtrack: false, lists: false, snippets: false } }).text; if (!text) return;
  const last = M.m.lines[M.m.lines.length - 1]; if (last && last.who === who && t - last.t < 45 && last.text.length < 260) last.text += ' ' + text; else M.m.lines.push({ id: uid('l'), who, t, text });
  save(); if (openMeeting === M.m && mtab === 'lines' && state.tab === 'meetings') { const near = innerHeight + scrollY > document.body.scrollHeight - 160; put($('#mbody'), mbody(M.m)); if (near) scrollTo(0, document.body.scrollHeight); }
}
async function startMeeting(m) {
  if (meet || rec) return; if (!ready(state.engine)) return; stopPlay(); hush(); speech.wakeAudio();
  if (!m) { m = { id: uid('m'), title: '', at: Date.now(), secs: 0, notes: '', people: [], lines: [], recap: null }; }
  const engine = state.engine, from = m.secs, M = { m, who: 'Me', from, used: 0, queue: Promise.resolve(), engine, said: 0, failed: 0 };
  const settle = all => { const t = all.slice(M.used).trim(); if (t) { M.used = all.length; heardInMeeting(M, t, from + s.secs - 3, M.who); } };
  const s = M.s = new speech.Session({ engine, lang: state.lang, boost: state.boost, silence: 0, onwords: all => settle(all), onfatal: e => { toast(explain(e)); if (meet === M) stopMeeting(); } });
  meet = M; try { await s.start(); } catch (e) { meet = null; if (e.code !== 'cancelled') toast(explain(e)); render(); return; }
  if (s.live && s.mic) s.mic.keep = false;
  if (!state.meetings.includes(m)) state.meetings.unshift(m); stayAwake(true); mtab = m.lines.length ? 'lines' : mtab === 'recap' ? 'lines' : mtab; if (state.sounds) speech.chime('start'); frame(); goMeeting(m);
  M.piece = () => { if (!s.mic || s.live) return; const at = from + s.secs - s.mic.secs, rate = s.mic.rate, who = M.who, pcm = s.mic.take(); M.queue = M.queue.then(async () => { const p = await speech.to16k(pcm, rate); if (speech.isSilent(p)) return; try { const x = await transcribe(engine, { pcm: p }, undefined, { ...context(), reply: '', placeName: 'a meeting transcript', tone: 'casual', snippets: [] }); if (x.raw) heardInMeeting(M, x.text || x.raw, at, who); } catch (e) { if (!M.failed++) toast(`Part of the meeting couldn’t be written down. ${e.message}`); M.m.lines.push({ id: uid('l'), who: '', t: at, text: '[This part wasn’t written down.]' }); } }); };
  M.tick = setInterval(() => { m.secs = Math.round(from + s.secs); const c = $('.live canvas'); if (c && openMeeting === m) { drawWave(c, s.levels, true); $('.live time').textContent = clock(m.secs); } if (s.levels.length > 5000) s.levels.splice(0, 4000); if (s.mic && !s.live && ((s.mic.secs > 20 && s.level < .06) || s.mic.secs > 32)) M.piece(); if (m.secs % 10 === 0) save(); }, 100);
}
async function stopMeeting() {
  const M = meet; if (!M || M.stopping) return; M.stopping = true; clearInterval(M.tick); if (state.sounds) speech.chime('stop'); M.piece(); toast(M.engine === 'browser' ? 'Meeting saved.' : 'Writing down the last part.');
  const r = await M.s.stop(); if (r.text && r.text.length > M.used) heardInMeeting(M, r.text.slice(M.used), M.m.secs, M.who); meet = null; stayAwake(false); frame(); if (state.tab === 'meetings') render();
  await M.queue; if (M.m.lines.length) { M.m.recap = pickHighlights(M.m); if (!M.m.title) M.m.title = `Meeting, ${new Date(M.m.at).toLocaleDateString(undefined, { day: 'numeric', month: 'short' })} ${timeOf(M.m.at)}`; } save(); if (state.tab === 'meetings') render();
}
const meetingText = m => `${m.title || 'Meeting'}\n${dayName(m.at)}, ${length(m.secs)}\n${m.recap ? `${m.recap.points.length ? '\nSummary\n' + m.recap.points.map(p => '- ' + p).join('\n') + '\n' : ''}${m.recap.decisions.length ? '\nDecided\n' + m.recap.decisions.map(p => '- ' + p).join('\n') + '\n' : ''}${m.recap.actions.length ? '\nTo do\n' + m.recap.actions.map(a => '- ' + a.text + (a.who ? ` (${a.who})` : '')).join('\n') + '\n' : ''}` : ''}\nTranscript\n${m.lines.map(l => `[${clock(l.t)}] ${l.who ? l.who + ': ' : ''}${l.text}`).join('\n')}\n`;

// ---------- To-dos ----------
const dueText = t => t.due ? (() => { const k = Math.round((new Date(dayKey(t.due) + 'T12:00') - new Date(dayKey(Date.now()) + 'T12:00')) / 864e5), d = k === 0 ? 'Today' : k === 1 ? 'Tomorrow' : k === -1 ? 'Yesterday' : k > 1 && k < 7 ? new Date(t.due).toLocaleDateString(undefined, { weekday: 'long' }) : new Date(t.due).toLocaleDateString(undefined, { day: 'numeric', month: 'short' }); return t.timed ? `${d} at ${timeOf(t.due)}` : d; })() : '';
const late = t => !t.done && t.due && (t.timed ? t.due < Date.now() : dayKey(t.due) < dayKey(Date.now()));
function viewTodos() {
  const open = state.todos.filter(t => !t.done).sort((a, b) => (a.due || 9e15) - (b.due || 9e15) || b.at - a.at), done = state.todos.filter(t => t.done);
  const row = t => h`<div class="todo ${t.done ? 'done' : ''}"><button class="tick" data-do="tick" data-id="${t.id}" role="checkbox" aria-checked="${t.done}" aria-label="${t.title}"><i>${ic('check')}</i></button><div class="tt">${t.title}<div class="small dim ${late(t) ? 'late' : ''}">${[dueText(t), t.who && `for ${t.who}`, t.kind === 'ticket' && 'ticket'].filter(Boolean).join(', ')}</div></div><button class="ico" data-do="todo" data-id="${t.id}" aria-label="Options for ${t.title}">${ic(t.due ? 'calendar-plus' : 'share-2')}</button></div>`;
  return h`<div class="head"><h1>To-do</h1></div><form data-form="todo" class="row"><input class="in" name="q" placeholder="Call Priya tomorrow at 4 pm" aria-label="New to-do" autocomplete="off" required><button class="btn solid">Add</button></form>
  ${open.length ? h`<div class="list" style="margin-top:14px">${open.map(row)}</div>` : h`<p class="empty">${done.length ? 'All done.' : 'Say “remind me to…”, “schedule a call with…” or “create a ticket for…” while dictating and Cadence offers to put it here, with the date worked out.'}</p>`}
  ${done.length ? h`<div class="head" style="margin-top:20px"><h3>Done</h3><button class="link" data-do="cleardone">Clear</button></div><div class="list">${done.slice(0, 30).map(row)}</div>` : ''}`;
}
function todoSheet(t) { openSheet(t.title, h`<p class="dim">${[dueText(t), t.who && `for ${t.who}`].filter(Boolean).join(', ') || 'No date'}</p><div class="menu" style="margin-top:10px">${t.due ? h`<button data-do="gcal" data-id="${t.id}">${ic('calendar-plus')}<span>Add to Google Calendar</span></button><button data-do="ics" data-id="${t.id}">${ic('download')}<span>Calendar file<small>For Apple Calendar, Outlook and others</small></span></button>` : ''}${t.kind === 'ticket' ? h`<button data-do="linear" data-id="${t.id}">${ic('external-link')}<span>Open as a new Linear issue</span></button>` : ''}<button data-do="sharetodo" data-id="${t.id}">${ic(navigator.share ? 'share-2' : 'copy')}<span>${navigator.share ? 'Share' : 'Copy'}</span></button><button data-do="droptodo" data-id="${t.id}">${ic('trash-2')}<span>Delete</span></button></div>`); }
const addTodo = t => { state.todos.unshift({ id: uid('t'), kind: 'task', who: '', due: null, timed: false, from: '', done: false, at: Date.now(), ...t }); save(); nav(); };

// ---------- Words ----------
function viewWords() {
  const w = wtab === 'words';
  return h`<div class="head"><h1>Words</h1></div><div class="seg" role="tablist" style="margin-bottom:16px"><button role="tab" data-do="wtab" data-id="words" aria-selected="${w}">Names and spellings</button><button role="tab" data-do="wtab" data-id="snips" aria-selected="${!w}">Snippets</button></div>
  ${w ? h`<form data-form="word" class="add"><label class="fld"><span>Write it like this</span><input class="in" name="term" placeholder="Supabase" autocomplete="off" autocapitalize="off" maxlength="80" required></label><label class="fld"><span>When Cadence hears <span class="dim">(optional)</span></span><input class="in" name="heard" placeholder="super base" autocomplete="off" autocapitalize="off" maxlength="80"></label><button class="btn solid">Add word</button></form>
  ${state.dictionary.length ? h`<div class="list">${state.dictionary.map(d => h`<div class="word"><div>${d.term}${d.heard ? h`<small>heard as “${d.heard}”</small>` : ''}</div><button class="ico" data-do="dropword" data-id="${d.id}" aria-label="Remove ${d.term}">${ic('x')}</button></div>`)}</div>` : h`<p class="empty">Add names, products and jargon Cadence should spell your way. It also offers to learn when you fix a word in your text.</p>`}`
  : h`<form data-form="snip" class="add"><label class="fld"><span>When you say</span><input class="in" name="cue" placeholder="my calendar link" autocomplete="off" maxlength="80" required></label><label class="fld"><span>Write this</span><textarea class="in" name="text" rows="3" placeholder="https://cal.com/you/30min" required></textarea></label><button class="btn solid">Add snippet</button></form>
  ${state.snippets.length ? h`<div class="list">${state.snippets.map(d => h`<div class="word"><div>“${d.cue}”<small>${d.text}</small></div><button class="ico" data-do="dropsnip" data-id="${d.id}" aria-label="Remove ${d.cue}">${ic('x')}</button></div>`)}</div>` : h`<p class="empty">Links, addresses, sign-offs: anything you type often. Say the cue while dictating and the full text appears.</p>`}`}`;
}

// ---------- Settings ----------
let dl = null;
const setRow = (k, name, small, on = state[k]) => h`<label class="set"><span>${name}${small ? h`<small>${small}</small>` : ''}</span><input type="checkbox" class="sw" data-set="${k}" ${on ? 'checked' : ''}></label>`;
function hearing() {
  const e = state.engine, md = speech.MODELS[state.device.model], ok = state.device.ready[state.device.model];
  const opt = (id, name, text, i, where, off) => h`<label><input type="radio" name="engine" value="${id}" data-set="engine" ${e === id ? 'checked' : ''} ${off ? 'disabled' : ''}><b>${name}</b><small>${text}</small><span class="where">${ic(i)}${where}</span></label>`;
  return h`<div class="pickone">${opt('browser', 'Live words', speech.support.live ? 'Words appear as you speak. Free, nothing to set up. Needs a connection.' : 'This browser doesn’t offer it. Chrome, Edge and Safari do.', 'cloud', 'Your browser’s speech service hears the audio, usually Google or Apple', !speech.support.live)}
  ${opt('device', DEVICE, 'Works offline after one download. Best in English; weaker in Hindi and Kannada. Takes a few seconds after you stop.', 'lock', 'Audio never leaves this device')}
  ${opt('gemini', 'Gemini', 'Most accurate, especially when you mix languages. Listens and tidies in one go. Uses your own key.', 'key-round', 'Audio goes to Google under your key')}</div>
  ${e === 'device' ? h`<div class="under"><div class="seg">${Object.entries(speech.MODELS).map(([k, m]) => h`<button data-do="model" data-id="${k}" aria-pressed="${state.device.model === k}">${m.name}, ${m.size} MB</button>`)}</div>${dl ? h`<div><progress max="1" value="${dl.v}" id="dlbar"></progress><div class="row" style="justify-content:space-between"><span class="dim small" id="dltext">Downloading</span><button class="link" data-do="stopdl">Cancel</button></div></div>` : ok ? h`<p class="row">${ic('check')}Ready. Works without a connection.</p>` : h`<button class="btn solid" data-do="getmodel">${ic('download')}Download ${md.size} MB</button>`}</div>` : ''}
  ${e === 'gemini' || hasKey() ? keyBox() : ''}`;
}
const keyBox = () => h`<div class="under"><form data-form="key" class="stack"><label class="fld"><span>Gemini key</span><input class="in" name="key" type="password" autocomplete="off" spellcheck="false" placeholder="${hasKey() ? 'Saved. Paste a new one to replace it' : 'Paste your key'}"></label><div class="row wrap"><button class="btn solid">Save and check</button>${hasKey() ? h`<button type="button" class="btn plain" data-do="dropkey">Remove</button>` : ''}<a class="link" href="https://aistudio.google.com/apikey" target="_blank" rel="noopener">Get a key ${ic('external-link')}</a></div></form>
  ${hasKey() ? h`<label class="fld"><span>Model</span><select data-set="model">${[...new Set([state.model, ...MODELS_G, ...(models || [])])].map(m => h`<option ${m === state.model ? 'selected' : ''}>${m}</option>`)}</select></label>` : ''}<p class="dim small">A key is separate from a Gemini Pro subscription. Google has a free allowance, and may use what you send on it to improve its products. Paid use costs a small fraction of a cent per minute of speech on Flash-Lite. The key is kept in this browser and sent only to Google.</p></div>`;
let models = null;
const langPick = () => h`<select data-set="lang" aria-label="Language">${Object.entries(LANGS).map(([k, n]) => h`<option value="${k}" ${state.lang === k ? 'selected' : ''}>${n}</option>`)}</select>`;
function settings(at) {
  openSheet('Settings', h`<section class="sec" id="s-hear"><h3>How Cadence hears you</h3><div id="hearing">${hearing()}</div></section>
  <section class="sec stack"><h3 style="margin:0">Language</h3>${langPick()}<label class="fld"><span>Write Hindi and Kannada in</span><select data-set="script"><option value="native" ${state.script === 'native' ? 'selected' : ''}>Their own script</option><option value="roman" ${state.script === 'roman' ? 'selected' : ''}>Roman letters, as in chat</option></select></label></section>
  <section class="sec"><h3>Tidying up</h3>${hasKey() && state.engine !== 'gemini' ? setRow('polish', 'Polish with Gemini', 'Sends the words, not the audio') : ''}${[['fillers', 'Remove ums and repeats'], ['backtrack', 'Follow corrections', '“At 2, actually 3” becomes “at 3”'], ['punctuation', 'Understand spoken punctuation', '“New paragraph”, “question mark”'], ['lists', 'Make numbered lists', '“Number one… number two…”'], ['snippets', 'Expand snippets']].map(([k, n, s]) => setRow('rules.' + k, n, s, state.rules[k]))}</section>
  <section class="sec stack"><h3 style="margin:0">Tone</h3>${PLACES.map(p => h`<label class="fld"><span>${p.name}</span><select data-set="tones.${p.id}">${Object.entries(TONES).map(([k, n]) => h`<option value="${k}" ${tone(p.id) === k ? 'selected' : ''}>${n}</option>`)}</select></label>`)}</section>
  <section class="sec"><h3>Files you mention in Code</h3><form data-form="file" class="row"><input class="in" name="f" placeholder="src/App.tsx" aria-label="File path" autocomplete="off" autocapitalize="off" spellcheck="false" required><button class="btn solid">Add</button></form><div class="who" id="files">${files()}</div><p class="dim small">Say “app tsx” and Cadence writes @src/App.tsx.</p></section>
  <section class="sec"><h3>While recording</h3><label class="fld" style="display:block;margin-bottom:8px"><span>Stop by itself</span><select data-set="silence">${[[0, 'Only when I tap stop'], [2, 'After 2 seconds of quiet'], [4, 'After 4 seconds of quiet'], [8, 'After 8 seconds of quiet']].map(([v, n]) => h`<option value="${v}" ${state.silence === v ? 'selected' : ''}>${n}</option>`)}</select></label>${setRow('autocopy', 'Copy when done', 'Ready to paste into any app')}${setRow('sounds', 'Start and stop sounds')}${setRow('boost', 'Whisper boost', `Turns the microphone up for quiet talking. Works with ${DEVICE} and Gemini`)}</section>
  <section class="sec"><h3>Privacy</h3>${setRow('save', 'Keep what I say', 'Off means nothing you dictate is stored, here or anywhere')}${setRow('keepAudio', 'Keep recordings', `The last ${store.CLIP_LIMIT}, on this device only`)}<div class="row wrap" style="margin-top:10px"><button class="btn" data-do="export">${ic('download')}Back up</button><button class="btn" data-do="import">${ic('upload')}Restore</button><button class="btn bad" data-do="wipe">${ic('trash-2')}Delete everything</button></div><input type="file" id="file" accept=".json,application/json" hidden></section>
  <section class="sec"><h3>Look</h3><div class="seg">${[['system', 'Match device'], ['light', 'Light'], ['dark', 'Dark']].map(([k, n]) => h`<button data-do="theme" data-id="${k}" aria-pressed="${state.theme === k}">${n}</button>`)}</div></section>`, { full: true, closed: render });
  if (at) $('#s-' + at)?.scrollIntoView();
  if (hasKey() && !models) ai.listModels(state.key).then(m => { models = m; }).catch(() => {});
}
const files = () => state.files.map((f, i) => h`<button class="chip" data-do="dropfile" data-id="${i}" aria-label="Remove ${f}">${f}${ic('x')}</button>`);
const rehear = () => { const b = $('#hearing'); if (b) put(b, hearing()); };
async function getModel() {
  const m = state.device.model, size = speech.MODELS[m].size * 1e6; dl = { v: 0 }; rehear();
  try { await speech.prepareDevice(m, p => { if (!dl) return; dl.v = Math.min(.99, p.loaded / size); const b = $('#dlbar'); if (b) { b.value = dl.v; $('#dltext').textContent = dl.v > .97 ? 'Getting ready' : `${Math.round(p.loaded / 1e6)} of about ${speech.MODELS[m].size} MB`; } }); state.device.ready[m] = true; navigator.storage?.persist?.(); toast('Ready. Cadence can now listen without a connection.'); } catch (e) { if (e.code !== 'cancelled') toast(e.message); }
  dl = null; save(); rehear();
}
document.addEventListener('change', e => {
  const t = e.target, k = t.dataset?.set;
  if (t.id === 'file') { restore(t.files[0]); t.value = ''; return; } if (!k) return;
  const v = t.type === 'checkbox' ? t.checked : k === 'silence' ? +t.value : t.value, [a, b] = k.split('.'); if (b) state[a][b] = v; else state[a] = v;
  if (k === 'engine') rehear(); if (k === 'save' && !v) toast('From now on, nothing you dictate is stored.', state.history.length ? { label: 'Delete earlier ones too', fn: () => { state.history = []; state.draft = null; store.clearClips(); store.saveNow(); toast('Deleted.'); } } : null);
  if (k === 'keepAudio' && !v) { store.clearClips(); state.history.forEach(x => { if (!x.failed) x.audio = false; }); } save();
});
async function restore(f) { if (!f) return; try { if (f.size > 3e7) throw 0; const x = JSON.parse(await f.text()); if (!x || typeof x !== 'object' || (!Array.isArray(x.history) && !Array.isArray(x.dictionary))) throw 0; const old = state, n = store.parseBackup(x); n.key ||= old.key; n.welcomed = true; n.lang ||= old.lang; n.history.forEach(e => { e.audio = false; }); store.replaceState(n); past = []; openMeeting = null; theme(); closeSheet(); render(); toast(`Restored ${n.history.length} dictations and ${n.dictionary.length} words.`, { label: 'Undo', fn: () => { store.replaceState(old); theme(); render(); } }); } catch { toast('That file isn’t a Cadence backup.'); } }

const GUIDE = [['Fix as you go', ['“Meet at 2, actually 3 pm”', '“Send it to Priya, no wait, to Rahul”', '“Scratch that” drops the sentence']], ['Shape the text', ['“New line”, “new paragraph”', '“Question mark”, “exclamation mark”', '“Number one… number two…” makes a list']], ['Get things done', ['“Remind me to call mom tomorrow at 6”', '“Schedule a call with Maya on Thursday at 2 pm”', '“Create a ticket for Dev to fix the login”']], ['In Code', ['“Camel case get user profile” becomes getUserProfile', 'Also snake, kebab, pascal and constant case', 'File names you’ve added become @paths']]];
function guide() {
  const phone = speech.mobile;
  openSheet('What you can say', h`${GUIDE.map(([t, v]) => h`<section class="sec"><h3>${t}</h3>${v.map(x => h`<p style="padding:3px 0">${x}</p>`)}</section>`)}<section class="sec"><h3>See it work</h3><div class="samples">${SAMPLES.map((s, i) => h`<button data-do="sample" data-id="${i}"><span>${s.name}</span>${ic('play')}</button>`)}</div></section>
  <section class="sec"><h3>${phone ? 'On your phone' : 'Keyboard'}</h3>${(phone ? ['Tap the microphone to start and stop, or hold it while you talk.', 'Add Cadence to your home screen from the browser menu. It opens full screen and works offline.', 'On Android, share a message to Cadence from any chat to reply to it by voice.', 'When you stop, the text is already copied. Go back to your app and paste.'] : ['Space starts and stops. Ctrl and Space works while you’re typing.', 'Esc cancels a recording.', 'Ctrl and Enter copies your text.']).map(x => h`<p style="padding:3px 0">${x}</p>`)}</section>`, { full: true });
}
function statsSheet() {
  const s = summary(), days = [...Array(14)].map((_, i) => { const d = new Date(); d.setDate(d.getDate() - 13 + i); return { d, n: state.totals.days[dayKey(d)] || 0 }; }), top = Math.max(1, ...days.map(x => x.n));
  openSheet('Your voice', h`<div class="figs"><div><b>${s.words.toLocaleString()}</b><span>words spoken in all</span></div><div><b>${s.wpm || '–'}</b><span>words a minute</span></div><div><b>${length(s.saved * 60)}</b><span>saved, against typing at 40 words a minute</span></div><div><b>${s.streak}</b><span>${s.streak === 1 ? 'day' : 'days'} in a row</span></div></div>
  <section class="sec" style="margin-top:22px"><h3>Words a day, last two weeks</h3><div class="chart" role="img" aria-label="${days.map(x => `${x.d.toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}: ${x.n}`).join(', ')}">${days.map((x, i) => h`<div title="${x.d.toLocaleDateString(undefined, { day: 'numeric', month: 'long' })}: ${x.n} words">${x.n === top && x.n > 1 ? h`<em>${x.n.toLocaleString()}</em>` : ''}<i class="${x.n ? '' : 'zero'}" style="height:${Math.round(x.n / top * 100)}px"></i><span>${i % 2 ? x.d.getDate() : h`&nbsp;`}</span></div>`)}</div></section>`);
}
function welcome() {
  openSheet('Welcome to Cadence', h`<div class="welcome"><h1>Talk. It’s written.</h1><p><del>Um so</del> Let’s meet at <del>2 actually</del> 3 pm.</p></div><div class="stack" style="margin-bottom:24px"><h3>I’ll mostly speak</h3>${langPick()}</div><div class="stack"><h3>How should Cadence hear you?</h3><div id="hearing">${hearing()}</div><p class="dim small">You can change this any time in Settings.</p></div><div class="go"><button class="btn solid" data-do="begin">Start using Cadence</button></div>`, { full: true, head: false, closed: () => { state.welcomed = true; save(); render(); } });
}

// ---------- Playing recordings ----------
function stopPlay() { player?.pause(); player = null; if (clipUrl) URL.revokeObjectURL(clipUrl); clipUrl = null; }
async function play(id) { if (player) { stopPlay(); render(); return; } const b = await store.getClip(id).catch(() => null); if (!b) { toast('That recording is no longer on this device.'); return; } clipUrl = URL.createObjectURL(b); player = new Audio(clipUrl); player.onended = () => { stopPlay(); if (state.tab === 'dictate') render(); }; try { await player.play(); } catch { stopPlay(); toast('This recording couldn’t be played.'); } render(); }

// ---------- Everything you can tap ----------
const by = (list, id) => state[list].find(x => x.id === id);
const share = async (text, title) => { try { if (navigator.share) { await navigator.share({ text, title }); return; } } catch (e) { if (e.name === 'AbortError') return; } toast(await copy(text) ? 'Copied.' : 'Copying is blocked in this browser.'); };
const removed = (list, item, msg) => { const i = state[list].indexOf(item); if (i < 0) return; state[list].splice(i, 1); save(); render(); toast(msg, { label: 'Undo', fn: () => { state[list].splice(i, 0, item); save(); render(); } }); };
const DO = {
  tab: id => { if (state.tab === id && id === 'meetings') openMeeting = null; state.tab = id; save(); render(); scrollTo(0, 0); }, close: closeSheet, guide, settings: () => settings(), stats: statsSheet, hearset: () => settings('hear'),
  place: id => { state.place = id; const d = state.draft; if (d?.raw && d.auto === d.text) { writeDraft(cleanUp(d.raw, options()).text); d.auto = d.text; const x = by('history', d.id); if (x) x.place = id; } save(); render(); },
  sample: i => sample(+i), stoprec: stopRec, cancelrec: cancelRec, more: () => startRec('add'),
  copy: async () => toast(await copy(state.draft.text) ? 'Copied. Paste it anywhere.' : 'Copying is blocked in this browser. Select the text and copy it.'), share: () => share(state.draft.text), rewrite: rewriteSheet,
  undo: () => { if (past.length) { writeDraft(past.pop()); render(); } }, done: () => { if (state.draft?.id && !state.draft.text.trim()) { const e = by('history', state.draft.id); if (e) state.history.splice(state.history.indexOf(e), 1); } stopPlay(); state.draft = null; offerTodo = offerWord = null; past = []; save(); render(); },
  diff: () => { showDiff = !showDiff; render(); }, useraw: () => { remember(null); writeDraft(state.draft.raw); showDiff = false; render(); }, play,
  learn: () => { state.dictionary.unshift({ id: uid('w'), ...offerWord }); toast(`Cadence will write ${offerWord.term} from now on.`); offerWord = null; save(); put($('#offers'), offers()); }, nolearn: () => { offerWord = null; base = state.draft.text; put($('#offers'), offers()); },
  addtodo: () => { addTodo(offerTodo); offerTodo = null; put($('#offers'), offers()); toast('Added to your to-dos.', { label: 'See it', fn: () => DO.tab('todos') }); }, notodo: () => { offerTodo = null; put($('#offers'), offers()); },
  open: id => { const e = by('history', id); state.place = e.place; setDraft(e.text, e.raw, e.id); offerTodo = null; render(); scrollTo(0, 0); }, copyitem: async id => toast(await copy(by('history', id).text) ? 'Copied.' : 'Copying is blocked in this browser.'), older: () => { shown += 50; render(); }, retry, drop: id => { store.dropClip(id); state.history = state.history.filter(x => x.id !== id); save(); render(); },
  reply: () => openSheet('Reply to a message', h`<form data-form="reply" class="stack"><p class="dim">Paste what they wrote. ${hasKey() ? 'Then just say the gist and Gemini writes the reply to fit.' : 'It stays on screen while you speak your reply. With a Gemini key, saying the gist is enough.'}</p><textarea class="in" name="q" rows="6" placeholder="Paste their message" aria-label="Their message" required></textarea><button class="btn solid">Use this</button></form>`), replyclear: () => { reply = ''; render(); },
  local: id => { const t = sel ? state.draft.text.slice(...sel) : state.draft.text; if (t.trim()) applyRewrite(LOCAL[id](t)); }, ask: i => askGemini(ASK[+i][1]), saycmd: () => startRec('new', true),
  newmeeting: () => startMeeting(), resume: () => startMeeting(openMeeting), stopmeeting: stopMeeting, meetings: () => { openMeeting = null; render(); }, meeting: id => { mtab = 'lines'; const m = by('meetings', id); if (m.recap && meet?.m !== m) mtab = 'recap'; goMeeting(m); }, mtab: id => { mtab = id; render(); }, who: id => { meet.piece(); meet.who = id; render(); },
  addperson: () => openSheet('Who else is here?', h`<form data-form="person" class="stack"><input class="in" name="q" placeholder="Name" aria-label="Name" maxlength="60" autocomplete="off" required autofocus><button class="btn solid">Add</button></form>`),
  line: id => { const l = openMeeting.lines.find(x => x.id === id); openSheet('Edit this line', h`<form data-form="line" data-id="${id}" class="stack"><label class="fld"><span>Who said it</span><input class="in" name="who" value="${l.who}" list="ppl" autocomplete="off" maxlength="60"></label><datalist id="ppl">${['Me', ...openMeeting.people].map(p => h`<option>${p}</option>`)}</datalist><label class="fld"><span>What they said</span><textarea class="in" name="text" rows="5">${l.text}</textarea></label><button class="btn solid">Save</button></form>`); },
  recap: async () => { const m = openMeeting; put($('#mbody'), h`<p class="note">Reading the transcript. This can take up to a minute for a long meeting.</p>`); try { const r = await ai.recap(cfg(), m); m.recap = store.normalise({ meetings: [{ ...m, recap: { by: 'gemini', ...r } }] }).meetings[0].recap; save(); } catch (e) { toast(e.message); } if (openMeeting === m) render(); },
  acttodo: i => { const a = openMeeting.recap.actions[+i], f = findTodo('remind me to ' + a.text); addTodo({ title: a.text, who: a.who === 'Me' ? '' : a.who, due: f?.due || null, timed: !!f?.timed, from: openMeeting.title }); a.sent = true; save(); render(); toast('Added to your to-dos.'); },
  sharemeeting: () => share(meetingText(openMeeting), openMeeting.title), dropmeeting: () => { const m = openMeeting; openMeeting = null; removed('meetings', m, 'Meeting deleted.'); },
  tick: id => { const t = by('todos', id); t.done = !t.done; save(); render(); }, todo: id => todoSheet(by('todos', id)), cleardone: () => { const old = state.todos; state.todos = old.filter(t => !t.done); save(); render(); toast('Cleared.', { label: 'Undo', fn: () => { state.todos = old; save(); render(); } }); },
  gcal: id => { window.open(googleCalendar(by('todos', id)), '_blank', 'noopener'); closeSheet(); }, ics: id => { const t = by('todos', id); download(t.title.replace(/[^\p{L}\p{N}]+/gu, '-').slice(0, 40) + '.ics', ics(t), 'text/calendar'); closeSheet(); }, linear: id => { const t = by('todos', id); window.open('https://linear.new?' + new URLSearchParams({ title: t.title, description: t.from }), '_blank', 'noopener'); closeSheet(); }, sharetodo: id => { const t = by('todos', id); closeSheet(); share([t.title, dueText(t)].filter(Boolean).join(', ')); }, droptodo: id => { closeSheet(); removed('todos', by('todos', id), 'Deleted.'); },
  wtab: id => { wtab = id; render(); }, dropword: id => removed('dictionary', by('dictionary', id), 'Removed.'), dropsnip: id => removed('snippets', by('snippets', id), 'Removed.'), dropfile: i => { state.files.splice(+i, 1); save(); put($('#files'), files()); },
  model: id => { if (dl) return; state.device.model = id; save(); rehear(); }, getmodel: getModel, stopdl: () => speech.cancelDevice(), dropkey: () => { state.key = ''; if (state.engine === 'gemini') state.engine = speech.support.live ? 'browser' : 'device'; store.saveNow(); rehear(); toast('Key removed.'); }, theme: id => { state.theme = id; save(); theme(); document.querySelectorAll('[data-do=theme]').forEach(b => b.setAttribute('aria-pressed', b.dataset.id === id)); },
  export: () => { download(`cadence-backup-${dayKey(Date.now())}.json`, store.backup(), 'application/json'); toast('Backed up. Your Gemini key and recordings aren’t in the file.'); }, import: () => $('#file').click(),
  wipe: () => openSheet('Delete everything?', h`<p>Every dictation, recording, meeting, to-do, word and your Gemini key will be removed from this device. This can’t be undone.</p><div class="row wrap" style="margin-top:20px"><button class="btn bad" data-do="wipeyes">Delete everything</button><button class="btn" data-do="close">Keep it</button></div>`), wipeyes: async () => { await store.clearClips(); try { await caches.delete('transformers-cache'); } catch { /* none */ } store.replaceState(store.normalise({})); state.lang = guessLang(); reply = ''; past = []; openMeeting = null; theme(); closeSheet(); render(); welcome(); },
  begin: () => { closeSheet(); if (!ready(state.engine)) return; },
};
document.addEventListener('click', e => {
  if (e.target.closest('#mic')) { if (held) { held = false; return; } meet ? goMeeting(meet.m) : startRec(); return; }
  const b = e.target.closest('[data-do]'); if (b && !b.disabled) DO[b.dataset.do]?.(b.dataset.id);
});
const FORM = {
  ask: d => askGemini(d.q), reply: d => { reply = d.q.trim().slice(0, 6000); closeSheet(); render(); }, todo: d => { const t = findTodo('remind me to ' + d.q.replace(/^remind me (?:to )?/i, '')) || { title: d.q }, k = findTodo(d.q); addTodo(k?.kind && k.kind !== 'task' ? k : { ...t, from: '' }); render(); $('[data-form=todo] input').focus(); },
  word: d => { state.dictionary.unshift({ id: uid('w'), term: d.term.trim(), heard: d.heard.trim() }); save(); render(); $('[name=term]').focus(); }, snip: d => { state.snippets.unshift({ id: uid('s'), cue: d.cue.trim(), text: d.text }); save(); render(); }, file: (d, f) => { const v = d.f.trim(); if (!state.files.includes(v)) state.files.push(v); f.reset(); save(); put($('#files'), files()); },
  person: d => { const p = d.q.trim(); if (!openMeeting.people.includes(p)) openMeeting.people.push(p); if (meet) { meet.piece(); meet.who = p; } save(); closeSheet(); render(); }, line: (d, f) => { const l = openMeeting.lines.find(x => x.id === f.dataset.id); l.who = d.who.trim(); if (d.text.trim()) l.text = d.text.trim(); else openMeeting.lines.splice(openMeeting.lines.indexOf(l), 1); save(); closeSheet(); render(); },
  key: async (d, f) => { const k = d.key.trim() || state.key; if (!k) return; const b = $('button', f); b.disabled = true; b.textContent = 'Checking'; try { models = await ai.listModels(k); state.key = k; if (models.length && !models.includes(state.model)) state.model = MODELS_G.find(m => models.includes(m)) || models.find(m => /flash-lite/.test(m)) || models[0]; store.saveNow(); toast('Gemini is ready.'); } catch (e) { toast(e.message); } rehear(); },
};
document.addEventListener('submit', e => { const f = e.target.closest('[data-form]'); if (!f) return; e.preventDefault(); FORM[f.dataset.form](Object.fromEntries(new FormData(f)), f); });

// ---------- Start ----------
const guessLang = () => { const l = navigator.language || 'en-US'; return LANGS[l] ? l : Object.keys(LANGS).find(k => k.startsWith(l.split('-')[0] + '-')) || 'en-IN'; };
let full = false; store.onSaveError(() => { if (!full) { full = true; toast('This browser isn’t letting Cadence save. Back up your words from Settings.'); } });
store.load(); if (!LANGS[state.lang]) state.lang = guessLang(); if (!speech.support.live && state.engine === 'browser') state.engine = 'device'; theme(); frame(); render();
const q = new URLSearchParams(location.search), shared = [q.get('title'), q.get('text'), q.get('url')].filter(Boolean).join('\n').trim(), go = q.get('go');
if (location.search) try { history.replaceState(null, '', location.pathname); } catch { /* preview frame */ }
if (shared) { reply = shared.slice(0, 6000); state.tab = 'dictate'; state.draft = null; state.welcomed ||= true; render(); } else if (go === 'meeting') { state.tab = 'meetings'; render(); } else if (go === 'dictate' && state.welcomed) startRec();
if (!state.welcomed) welcome();
if ('serviceWorker' in navigator && !framed) navigator.serviceWorker.register('sw.js').then(r => {
  const offer = w => toast('A new version of Cadence is ready.', { label: 'Update', fn: () => w.postMessage('update') }); let reloading = false; const had = !!navigator.serviceWorker.controller;
  if (r.waiting && had) offer(r.waiting); r.addEventListener('updatefound', () => { const w = r.installing; w.addEventListener('statechange', () => { if (w.state === 'installed' && had) offer(w); }); });
  navigator.serviceWorker.addEventListener('controllerchange', () => { if (had && !reloading) { reloading = true; store.saveNow(); location.reload(); } });
}).catch(() => { /* Cadence still works, just not offline */ });
