// Everything the person makes stays in this browser: text in localStorage, audio in IndexedDB.
const KEY = 'cadence.v4', OLD = 'cadence_v3_editorial_state';
export const uid = p => p + Date.now().toString(36) + Math.random().toString(36).slice(2, 7);

export const PLACES = [
  { id: 'message', name: 'Message', hint: 'WhatsApp, Slack, texts', tone: 'casual', code: false },
  { id: 'email', name: 'Email', hint: 'Full sentences', tone: 'formal', code: false },
  { id: 'note', name: 'Note', hint: 'Docs and journals', tone: 'casual', code: false },
  { id: 'code', name: 'Code', hint: 'Prompts, commits, PRs', tone: 'casual', code: true },
];
export const TONES = { relaxed: 'Relaxed, all lowercase', casual: 'Natural', formal: 'Formal', upbeat: 'Upbeat' };

const fresh = () => ({
  v: 4, welcomed: false, tab: 'dictate', theme: 'system', place: 'message', tones: {},
  engine: 'browser', device: { model: 'base', ready: {} }, key: '', model: 'gemini-3.5-flash-lite', polish: true,
  lang: '', script: 'native', silence: 0, sounds: true, boost: false, autocopy: true, save: true, keepAudio: true,
  rules: { punctuation: true, fillers: true, backtrack: true, lists: true, snippets: true },
  files: [], dictionary: [], snippets: [], history: [], meetings: [], todos: [], totals: { words: 0, secs: 0, days: {} },
  draft: null,
});

const str = (v, n = 20000) => (typeof v === 'string' ? v.slice(0, n) : '');
const num = v => (Number.isFinite(+v) ? +v : 0);
const arr = v => (Array.isArray(v) ? v : []);
const id = (v, p) => (/^[\w-]{1,60}$/.test(v) ? v : uid(p));
const pick = (v, list, d) => (list.includes(v) ? v : d);

// Nothing from storage or an imported file is trusted until it has been through here.
export function normalise(x) {
  const d = fresh(); if (!x || typeof x !== 'object') return d;
  const o = { ...d };
  for (const k of ['welcomed', 'polish', 'sounds', 'boost', 'autocopy', 'save', 'keepAudio']) if (typeof x[k] === 'boolean') o[k] = x[k];
  o.tab = pick(x.tab, ['dictate', 'meetings', 'todos', 'words'], 'dictate');
  o.theme = pick(x.theme, ['system', 'light', 'dark'], 'system'); o.engine = pick(x.engine, ['browser', 'device', 'gemini'], 'browser');
  o.place = pick(x.place, PLACES.map(p => p.id), 'message'); o.script = pick(x.script, ['native', 'roman'], 'native');
  o.lang = /^[a-z]{2,3}(-[A-Za-z]{2,4})?$/.test(x.lang) ? x.lang : ''; o.silence = pick(num(x.silence), [0, 2, 4, 8], 0);
  o.key = str(x.key, 200); o.model = /^[\w.-]{3,80}$/.test(x.model) ? x.model : d.model;
  o.device = { model: pick(x.device?.model, ['tiny', 'base'], 'base'), ready: { tiny: !!x.device?.ready?.tiny, base: !!x.device?.ready?.base } };
  for (const p of PLACES) if (TONES[x.tones?.[p.id]]) o.tones = { ...o.tones, [p.id]: x.tones[p.id] };
  for (const k in d.rules) if (typeof x.rules?.[k] === 'boolean') o.rules = { ...o.rules, [k]: x.rules[k] };
  o.files = arr(x.files).map(f => str(f, 200)).filter(Boolean).slice(0, 200);
  o.dictionary = arr(x.dictionary).map(w => ({ id: id(w?.id, 'w'), term: str(w?.term, 80).trim(), heard: str(w?.heard, 80).trim() })).filter(w => w.term);
  o.snippets = arr(x.snippets).map(s => ({ id: id(s?.id, 's'), cue: str(s?.cue, 80).trim(), text: str(s?.text, 5000) })).filter(s => s.cue && s.text);
  o.history = arr(x.history).map(h => ({ id: id(h?.id, 'h'), at: num(h?.at) || Date.now(), place: pick(h?.place, PLACES.map(p => p.id), 'note'), raw: str(h?.raw), text: str(h?.text), secs: num(h?.secs), words: num(h?.words), print: arr(h?.print).map(num).slice(0, 48), audio: !!h?.audio, failed: str(h?.failed, 300), pinned: !!h?.pinned })).filter(h => h.text || h.failed).slice(0, 1000);
  o.meetings = arr(x.meetings).map(m => ({ id: id(m?.id, 'm'), title: str(m?.title, 200), at: num(m?.at) || Date.now(), secs: num(m?.secs), notes: str(m?.notes), people: arr(m?.people).map(p => str(p, 60)).filter(Boolean),
    lines: arr(m?.lines).map(l => ({ id: id(l?.id, 'l'), who: str(l?.who, 60), t: num(l?.t), text: str(l?.text, 5000) })).filter(l => l.text),
    recap: m?.recap ? { by: pick(m.recap.by, ['gemini', 'device'], 'device'), points: arr(m.recap.points).map(p => str(p, 1000)).filter(Boolean), decisions: arr(m.recap.decisions).map(p => str(p, 1000)).filter(Boolean), actions: arr(m.recap.actions).map(a => ({ text: str(a?.text, 500), who: str(a?.who, 80), sent: !!a?.sent })).filter(a => a.text) } : null }));
  o.todos = arr(x.todos).map(t => ({ id: id(t?.id, 't'), kind: pick(t?.kind, ['task', 'event', 'ticket'], 'task'), title: str(t?.title, 300), who: str(t?.who, 80), due: num(t?.due) || null, timed: !!t?.timed, done: !!t?.done, from: str(t?.from, 500), at: num(t?.at) || Date.now() })).filter(t => t.title);
  const days = {}; for (const [k, v] of Object.entries(x.totals?.days || {})) if (/^\d{4}-\d\d-\d\d$/.test(k)) days[k] = num(v);
  o.totals = { words: num(x.totals?.words), secs: num(x.totals?.secs), days };
  if (x.draft && typeof x.draft === 'object') o.draft = { raw: str(x.draft.raw), text: str(x.draft.text), id: str(x.draft.id, 60) };
  return o;
}

// The first version shipped invented people and dictations. Bring over only what the person added.
const SAMPLE = /^(d[1-6]|s[1-4]|h_sample|act_sample|m_sample)$/;
export function fromFirstVersion(x) {
  return normalise({ welcomed: false, key: x.byokKey, theme: x.theme, engine: x.engineMode === 'hybrid' && x.byokKey ? 'gemini' : 'browser', lang: x.language,
    dictionary: arr(x.dictionary).filter(d => !SAMPLE.test(d.id)).map(d => ({ term: d.term, heard: d.heardAs })), snippets: arr(x.snippets).filter(s => !SAMPLE.test(s.id)),
    history: arr(x.history).filter(h => !SAMPLE.test(h.id)).map(h => ({ at: +String(h.id).replace(/\D/g, '') || Date.now(), place: { cursor: 'code', gmail: 'email', slack: 'message', whatsapp: 'message' }[h.appId] || 'note', raw: h.raw, text: h.polished, words: h.words })),
    meetings: arr(x.meetings).filter(m => !SAMPLE.test(m.id)).map(m => ({ title: m.title, at: +String(m.id).replace(/\D/g, ''), secs: m.durationSec, notes: m.notes, lines: arr(m.transcript).map(l => ({ who: l.speaker, text: l.text })) })),
    todos: arr(x.actions).filter(a => !SAMPLE.test(a.id)).map(a => ({ title: a.title, who: a.assignee, done: a.status === 'executed' })) });
}
export const parseBackup = x => (x && (x.byokKey !== undefined || x.activeAppId) ? fromFirstVersion(x) : normalise(x));

export let state = fresh();
let failed = null; export const onSaveError = fn => { failed = fn; };
export function load() {
  try {
    const now = localStorage.getItem(KEY); if (now) { state = normalise(JSON.parse(now)); return; }
    const old = localStorage.getItem(OLD); if (old) state = fromFirstVersion(JSON.parse(old));
  } catch { /* blocked or damaged storage: start clean */ }
}
let timer = 0;
export function saveNow() {
  clearTimeout(timer); timer = 0;
  try { localStorage.setItem(KEY, JSON.stringify(state.save ? state : { ...state, draft: null })); } catch (e) { failed?.(e); }
}
export const save = () => { if (!timer) timer = setTimeout(saveNow, 250); };
export const replaceState = s => { state = s; saveNow(); };
export function backup() { const { key, draft, ...rest } = state; return JSON.stringify({ app: 'cadence', ...rest }, null, 2); }

// ---------- Recordings ----------
const DB = 'cadence-audio';
const db = () => new Promise((ok, no) => { const r = indexedDB.open(DB, 1); r.onupgradeneeded = () => r.result.createObjectStore('clips'); r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
const run = async (mode, fn) => { const d = await db(); try { return await new Promise((ok, no) => { const t = d.transaction('clips', mode), r = fn(t.objectStore('clips')); t.oncomplete = () => ok(r?.result); t.onerror = t.onabort = () => no(t.error); }); } finally { d.close(); } };
export const putClip = (k, blob) => run('readwrite', s => s.put(blob, k));
export const getClip = k => run('readonly', s => s.get(k));
export const dropClip = k => run('readwrite', s => s.delete(k)).catch(() => {});
export const clearClips = () => run('readwrite', s => s.clear()).catch(() => {});
export const CLIP_LIMIT = 30;
export function trimClips() { state.history.filter(h => h.audio && !h.failed).slice(CLIP_LIMIT).forEach(h => { h.audio = false; dropClip(h.id); }); }
