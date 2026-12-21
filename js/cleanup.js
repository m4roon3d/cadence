// Turns raw speech-to-text into clean writing, entirely on the device.
// Pure functions, no DOM. The rule throughout: when unsure, leave the words alone.
// A missed tidy-up is a small annoyance; a changed meaning is a broken promise.

import { toRoman } from './roman.js';

const esc = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
// \b only understands ASCII, so words in Hindi or Kannada need explicit edges.
const L = '(?<![\\p{L}\\p{M}\\p{N}_])', R = '(?![\\p{L}\\p{M}\\p{N}_])';
const word = (src, flags = 'giu') => new RegExp(`${L}(?:${src})${R}`, flags);

// ---------- Protected text: snippets and code must survive later steps untouched ----------
class Vault {
  constructor() { this.items = []; }
  hide(text) { this.items.push(text); return `\uE000${this.items.length - 1}\uE001`; }
  restore(text) { return text.replace(/\uE000(\d+)\uE001/g, (_, i) => this.items[+i]); }
}

// ---------- Spoken punctuation ----------
const NOT_A_STOP = /\b(?:a|an|the|this|that|each|every|per|any|same|time|trial|grace|notice|probation|billing|class|free|long|short|waiting|cooling|reporting|transition|rest|first|last|next|second|third|one|two|three|holiday|lunch|retention|lock-in|oxford|serial|inverted)$/i;
function spokenPunctuation(text) {
  const marks = (text.match(/\b(comma|period|full stop|question mark|exclamation (?:mark|point)|new line|new paragraph|colon|semicolon)\b/gi) || []).length;
  let t = text
    .replace(/[ \t]*[,.]?[ \t]*\bnew paragraph\b[ \t]*[,.]?[ \t]*/gi, '\n\n')
    .replace(/[ \t]*[,.]?[ \t]*\b(?:new line|newline)\b(?!\s+(?:of|in|item|character|manager))[ \t]*[,.]?[ \t]*/gi, '\n')
    .replace(/\s*\bquestion mark\b[.,?]?/gi, '?')
    .replace(/\s*\bexclamation (?:mark|point)\b[.,!]?/gi, '!');
  const mark = (name, sign, notNext) => {
    t = t.replace(new RegExp(`(\\S+)([ \\t]+)${name}\\b(?=([ \\t]+\\S+)?)`, 'gi'), (m, prev, gap, next, off) => {
      const after = (next || '').trim(), rest = t.slice(off + m.length);
      const atEnd = !rest.trim() || /^\s*\n/.test(rest);
      if (NOT_A_STOP.test(prev) || (after && notNext.test(after))) return m;
      // Mid-sentence, trust it only when the speaker is clearly dictating punctuation.
      if (!atEnd && marks < 2) return m;
      return prev.replace(/[,.]$/, '') + sign;
    });
  };
  mark('full stop', '.', /^(?:to|on|at|in|for)$/i);
  mark('period', '.', /^(?:of|is|was|ends?|ended|for|when|where|starts?|started|begins?|has|had|will|in|to|and|or|piece|drama|costume|pains?|tracker|between|from|after|before)$/i);
  mark('comma', ',', /^(?:separated|delimited|splice|key|seperated)$/i);
  return t;
}

// ---------- Fillers ----------
const DOUBLED = 'the|a|an|to|of|in|on|and|i|we|is|it|for|with|my|your|our|but|so|if|at|be|are|was|they|he|she|this|will|can';
function stripFillers(text) {
  return text
    .replace(new RegExp(`[ \\t]*,?[ \\t]*${L}(?:u+m+|u+h+|u+h+m+|e+r+m*|h+m+m+|a+h+)${R}[ \\t]*[,.…]*(?=[ \\t]|$|\\n)`, 'giu'), '')
    .replace(/,[ \t]*(?:like|you know|i mean|basically|sort of|kind of)[ \t]*,/gi, '')
    .replace(/^[ \t]*(?:like|you know|i mean|basically|so basically|okay so|ok so)[ \t]*,[ \t]*/gim, '')
    .replace(/,[ \t]*(?:you know|i mean)[ \t]*(?=[.?!]|$)/gim, '')
    .replace(new RegExp(`\\b(${DOUBLED})(?:[ \\t]+\\1\\b)+`, 'gi'), '$1')
    .replace(/[ \t]{2,}/g, ' ').replace(/^[ \t]+/gm, '');
}

// ---------- Self-correction ----------
const NUM = '(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred)';
const UNIT = '(?:\\s*(?:%|percent|k|lakhs?|crores?|thousand|hundred|million|minutes?|mins?|hours?|days?|weeks?|months?|rupees|dollars|bucks|people|items|kg|km))?';
const TYPES = [
  `(?:\\d{1,2}(?:[:.]\\d{2})?\\s*(?:a\\.?m\\.?|p\\.?m\\.?|o'clock)|noon|midnight|${NUM}(?:\\s+thirty|\\s+fifteen)?\\s*(?:am|pm|o'clock))`,
  '(?:next\\s+|this\\s+)?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|today|tomorrow|tonight|yesterday)(?:\\s+(?:morning|afternoon|evening|night))?',
  '(?:january|february|march|april|may|june|july|august|september|october|november|december)(?:\\s+\\d{1,2}(?:st|nd|rd|th)?)?',
  `(?:[$₹€£]\\s*)?(?:\\d[\\d,]*(?:\\.\\d+)?|${NUM})${UNIT}`,
];
const DAYTAIL = '(?:\\s+(?:on\\s+)?(?:today|tomorrow|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday))?';
const SEP = '\\s*(?:[,.…-]+\\s*)*';
const SOFT = `(?:(?:no\\s*,?\\s*wait|wait\\s*,?\\s*no|wait|actually\\s+no|no\\s+actually|no|actually|oh\\s+sorry|sorry|i\\s+mean|or\\s+rather|rather|make\\s+(?:that|it))${SEP})+`;
const STRONG = '(?:no\\s*,?\\s*wait|wait\\s*,?\\s*no|(?:oh\\s+)?sorry\\s*,?\\s*i\\s+mean(?:t)?|or\\s+rather|actually\\s+no|no\\s+sorry)';

function fixBacktracks(text) {
  let t = text;
  // "scratch that": drop the sentence so far.
  for (let i = 0; i < 8; i++) {
    const m = /[ \t,.]*\b(?:scratch|strike|delete) that\b[ \t,.]*/i.exec(t);
    if (!m) break;
    const head = t.slice(0, m.index), cut = Math.max(...['. ', '? ', '! ', '\n'].map(s => { const k = head.lastIndexOf(s); return k < 0 ? 0 : k + s.length; }));
    t = head.slice(0, cut) + t.slice(m.index + m[0].length);
  }
  // Like for like: a time replaced by a time, a day by a day, a number by a number.
  for (const T of TYPES) {
    const rx = new RegExp(`(?<![\\p{L}\\p{N}.:])(${T})(${DAYTAIL})${SEP}${SOFT}(?:(?:at|on|by|for|to|in)\\s+)?(${T})(?![\\p{L}\\p{N}])`, 'giu');
    for (let i = 0; i < 4; i++) { const n = t.replace(rx, (_, a, tail, b) => b + (tail || '')); if (n === t) break; t = n; }
  }
  // "7 actually 8 pm": the first number borrows the second one's unit.
  t = t.replace(new RegExp(`(?<![\\p{L}\\p{N}.:])\\d{1,2}${SEP}${SOFT}(\\d{1,2}(?::\\d{2})?\\s*(?:am|pm))\\b`, 'giu'), '$1');
  // "to Priya, no wait, to Rahul": the speaker restarts from a word they already said.
  for (let i = 0; i < 6; i++) {
    const m = new RegExp(`${SEP}(?<![\\p{L}])${STRONG}(?![\\p{L}])${SEP}`, 'iu').exec(t);
    if (!m) break;
    const before = t.slice(0, m.index), after = t.slice(m.index + m[0].length);
    if (/(?:\b(?:there is|there's|with|has|have|had)|^)$/i.test(before.trim()) || /^(?:time|list|times|one|body|problem|for|it\b|that\b|what\b)/i.test(after)) break;
    const start = Math.max(before.lastIndexOf('\n'), before.search(/[.?!]\s+[^.?!]*$/)) + 1;
    const sent = before.slice(start), words = sent.split(/(\s+)/), first = (after.match(/^[\p{L}\p{N}']+/u) || [''])[0].toLowerCase();
    let at = -1;
    for (let k = words.length - 1, seen = 0; k >= 0 && seen < 7; k--) {
      if (!words[k].trim()) continue; seen++;
      if (words[k].toLowerCase().replace(/[^\p{L}\p{N}']/gu, '') === first) { at = k; break; }
    }
    const remaining = after.split(/[.?!\n]/)[0].trim().split(/\s+/).filter(Boolean).length;
    if (at >= 0) t = before.slice(0, start) + words.slice(0, at).join('') + after;
    else if (remaining >= 1 && remaining <= 2 && sent.trim().split(/\s+/).length > 2) t = before.replace(/\S+\s*$/, '') + after;
    else break;
  }
  return t;
}

// ---------- Lists ----------
const ORD = ['first(?:ly)?', 'second(?:ly)?', 'third(?:ly)?', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth'];
const CARD = ['one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten'];
function formatLists(text) {
  return text.split('\n').map(line => {
    if (/^\s*\d+[.)]\s/.test(line) && !/\s2[.)]\s/.test(line)) return line;
    for (const [kind, min] of [['num', 2], ['ord', 3]]) {
      const hits = []; let from = 0;
      for (let n = 0; n < 10; n++) {
        const src = kind === 'num'
          ? `(?:(?:number|point|item|step)\\s+(?:${CARD[n]}|${n + 1})\\b[,:.]?|(?<![\\d.])${n + 1}[.)](?=\\s))`
          : `(?<!\\b(?:the|my|our|your|a|at|his|her|their|very|every|\\d)\\s)\\b${ORD[n]}\\b,?(?!\\s+(?:time|of|floor|class|half|quarter|name|person|day|week|thing))`;
        const rx = new RegExp(`(?:^|[\\s,.;:])(${src})\\s*`, 'giu'); rx.lastIndex = from;
        const m = rx.exec(line); if (!m) break;
        hits.push([m.index, m.index + m[0].length]); from = m.index + m[0].length;
      }
      if (hits.length < min) continue;
      const items = hits.map((h, i) => line.slice(h[1], i + 1 < hits.length ? hits[i + 1][0] : undefined)
        .trim().replace(/^(?:is|to be)\s+/i, '').replace(/[\s,;]+(?:and(?:\s+then)?|then)?[\s,;]*$/i, '').replace(/[.]$/, '').trim());
      if (items.some(x => !x)) continue;
      const intro = line.slice(0, hits[0][0]).trim().replace(/[,;:.]+$/, '');
      return (intro ? intro + ':\n' : '') + items.map((x, i) => `${i + 1}. ${x[0].toUpperCase()}${x.slice(1)}`).join('\n');
    }
    return line;
  }).join('\n');
}

// ---------- Code words ----------
const STOP = new Set('in and or inside into for to from with on at is are of the function method variable class file by when that which returns return as then so should but if using end'.split(' '));
const CASES = {
  camel: w => w[0] + w.slice(1).map(cap).join(''), pascal: w => w.map(cap).join(''),
  snake: w => w.join('_'), kebab: w => w.join('-'), constant: w => w.join('_').toUpperCase(),
};
const cap = x => x[0].toUpperCase() + x.slice(1);
function codeWords(text, files, vault) {
  let t = text;
  for (const f of [...files].sort((a, b) => b.length - a.length)) {
    const base = f.split('/').pop(), spoken = base.replace(/([a-z])([A-Z])/g, '$1 $2').split(/[^A-Za-z0-9]+/).filter(Boolean);
    const forms = [esc(f), esc(base), spoken.map(esc).join('[\\s._-]*(?:dot\\s+)?')];
    t = t.replace(new RegExp(`(?<![\\w@/])(?:at\\s+)?(?:${forms.join('|')})(?![\\w/])`, 'gi'), () => vault.hide('@' + f));
  }
  return t.replace(/\b(camel|pascal|snake|kebab|constant)[ -]?case[ \t]+((?:(?!(?:camel|pascal|snake|kebab|constant)[ \-]?case\b)[a-z0-9]+[ \t]*){1,8})/gi, (m, kind, tail) => {
    const all = tail.trim().split(/\s+/), use = [];
    for (const x of all) { const w = x.toLowerCase(); if (STOP.has(w) && use.length) break; if (use.length === 5) break; use.push(w); }
    let rest = all.slice(use.length); if (rest[0] === 'end') rest = rest.slice(1);
    return vault.hide(CASES[kind.toLowerCase()](use)) + (rest.length ? ' ' + rest.join(' ') : '') + (/\s$/.test(tail) ? ' ' : '');
  });
}

// ---------- Tone ----------
const FORMAL = [['hey', 'Hello'], ['hi', 'Hello'], ["can't", 'cannot'], ["won't", 'will not'], ["don't", 'do not'], ["didn't", 'did not'], ["doesn't", 'does not'], ["isn't", 'is not'], ["aren't", 'are not'], ["wasn't", 'was not'], ["i'm", 'I am'], ["i'll", 'I will'], ["i've", 'I have'], ["i'd like", 'I would like'], ["we're", 'we are'], ["we'll", 'we will'], ["we've", 'we have'], ["it's", 'it is'], ["that's", 'that is'], ["you're", 'you are'], ["let's", 'let us'], ['gonna', 'going to'], ['wanna', 'want to'], ['gotta', 'have to'], ['thanks', 'Thank you'], ['yeah', 'yes'], ['asap', 'as soon as possible']];
const toneFormal = t => FORMAL.reduce((s, [a, b]) => s.replace(word(esc(a).replace("'", "['’]")), (m, off) => {
  const starts = off === 0 || /[.?!\n]\s*$/.test(s.slice(0, off));
  return starts ? cap(b) : /^I\b/.test(b) ? b : b[0].toLowerCase() + b.slice(1);
}), t);

const QUESTION = /^(?:(?:hey|hi|so|and|but|ok|okay)[ ,]+)?(?:(?:can|could|would|will|do|does|did|are|is|should|have|has) (?:you|we|i|they|he|she|it|the|this|that|there|anyone|someone)\b|(?:what|where|who|why|how|when)(?:'s| is| are| do| does| did| can| should| would| will| was| were| about| much| many| long)\b)/i;

// Speech services often drop apostrophes and capitals. Only forms with one possible reading are touched.
const APOS = { im: "I'm", ive: "I've", dont: "don't", didnt: "didn't", doesnt: "doesn't", isnt: "isn't", arent: "aren't", wasnt: "wasn't", werent: "weren't", couldnt: "couldn't", wouldnt: "wouldn't", shouldnt: "shouldn't", havent: "haven't", hasnt: "hasn't", youre: "you're", theyre: "they're", thats: "that's", whats: "what's" };
const english = t => t
  .replace(/(?<![\w@/.'’-])(im|ive|dont|didnt|doesnt|isnt|arent|wasnt|werent|couldnt|wouldnt|shouldnt|havent|hasnt|youre|theyre|thats|whats)(?![\w@/'’-])/gi, m => { const f = APOS[m.toLowerCase()]; return /^\p{Lu}/u.test(m) ? cap(f) : f; })
  .replace(/(^|[.!?\n]\s*|\b(?:team|guys|all|everyone|so|then|and|ok|okay|please|yes|yeah|bro|folks),?\s+)(l)ets(?=\s+[a-z])/gi, "$1$2et's")
  .replace(/(?<![\w@/.-])(monday|tuesday|wednesday|thursday|friday|saturday|sunday|january|february|april|june|july|august|september|october|november|december)(?=s?\b)/g, cap);

function sentences(t, tone) {
  t = t.replace(/[ \t]+([.,!?;:])/g, '$1').replace(/([,;])(?=[^\s\d])/g, '$1 ').replace(/([.!?]){2,}(?!\.)/g, m => /^\.+$/.test(m) ? (m.length > 2 ? '…' : '.') : m[0])
    .replace(/,\s*([.!?])/g, '$1').replace(/[ \t]{2,}/g, ' ').replace(/[ \t]*\n[ \t]*/g, '\n').replace(/^[\s,;]+|[\s,]+$/g, '');
  if (!t) return '';
  if (tone === 'relaxed') return t.split('\n').map(l => l.replace(/^(\p{Lu})(?=\p{Ll}|\s)/u, m => m.toLowerCase()).replace(/(?<![.…])[.]$/, '')).join('\n').replace(/\b(?:I)(?=\b|')/g, 'i');
  t = t.replace(/(?<![\p{L}\p{N}'@/_.-])i(?=[\s,.?!]|['’](?:m|ll|ve|d|re|s)\b|$)/gu, 'I');
  return t.split('\n').map((line, li, lines) => {
    if (!line) return line;
    line = line.replace(/^(\d+[.)]\s+)?(\p{Ll})/u, (_, n, c) => (n || '') + c.toUpperCase()).replace(/([.!?]\s+)(\p{Ll})/gu, (_, p, c) => p + c.toUpperCase());
    if (/^\d+[.)]\s/.test(line) || /[.!?…:;,।]$/.test(line) || /[\u{1F300}-\u{1FAFF}]$/u.test(line)) return line;
    if (/\uE001$/.test(line) && !/\s/.test(line)) return line;
    // Greetings and sign-offs on their own line take a comma, not a full stop.
    if (/^(?:hi|hello|hey|dear)\b/i.test(line) && line.split(' ').length <= 3 && li < lines.length - 1) return line + ',';
    if (/^(?:best|regards|thanks|thank you|cheers|best regards|kind regards|warm regards|sincerely)$/i.test(line)) return line + ',';
    const last = line.split(/(?<=[.!?])\s+/).pop();
    return line + (QUESTION.test(last) ? '?' : /[\u0900-\u097F]$/.test(line) ? '।' : '.');
  }).join('\n');
}

export const DEFAULT_RULES = { punctuation: true, fillers: true, backtrack: true, lists: true, snippets: true };

/**
 * @param {string} raw
 * @param {{rules?:object, dictionary?:{term:string,heard?:string}[], snippets?:{cue:string,text:string}[], tone?:string, code?:boolean, files?:string[], script?:'native'|'roman'}} opts
 * @returns {{text:string, steps:string[]}}
 */
export function cleanUp(raw, opts = {}) {
  const rules = { ...DEFAULT_RULES, ...opts.rules }, steps = [], vault = new Vault();
  let t = String(raw || '').replace(/[\uE000\uE001]/g, '').replace(/\u00A0/g, ' ').trim();
  if (!t) return { text: '', steps };
  const step = (name, fn) => { const n = fn(t); if (n !== t) { steps.push(name); t = n; } };

  if (opts.script === 'roman') step('Written in Roman letters', toRoman);
  if (rules.fillers) step('Fillers removed', stripFillers);
  if (rules.snippets) step('Snippet added', s => (opts.snippets || []).filter(x => x.cue?.trim()).sort((a, b) => b.cue.length - a.cue.length)
    .reduce((acc, sn) => acc.replace(word(esc(sn.cue.trim()).replace(/\s+/g, '\\s+')), () => vault.hide(sn.text)), s));
  if (rules.punctuation) step('Spoken punctuation', spokenPunctuation);
  if (rules.backtrack) step('Correction applied', fixBacktracks);
  step('Dictionary', s => (opts.dictionary || []).filter(d => d.term?.trim()).reduce((acc, d) => {
    if (d.heard?.trim()) acc = acc.replace(word(esc(d.heard.trim()).replace(/\s+/g, '[\\s-]+')), () => d.term);
    return acc.replace(word(esc(d.term.trim())), () => d.term);
  }, s));
  if (opts.code) step('Code words', s => codeWords(s, opts.files || [], vault));
  if (rules.lists) step('Numbered list', formatLists);
  if (opts.tone === 'formal') step('Formal wording', toneFormal);
  t = sentences(english(t), opts.tone);
  if (opts.tone === 'upbeat') t = t.replace(/\.$/, '!');
  // A snippet that already ends in punctuation does not need another mark.
  t = vault.restore(t.replace(/\uE000(\d+)\uE001([.,])/g, (m, i, p) => /[\p{L}\p{N})]$/u.test(vault.items[+i]) && !/\n|https?:/.test(vault.items[+i]) ? m : m.slice(0, -1)));
  return { text: t.replace(/\n{3,}/g, '\n\n').trim(), steps };
}

// ---------- Word diff, used by "What changed" and by learning from edits ----------
export function diffWords(a, b) {
  const A = a.split(/(\s+)/).filter(x => x), B = b.split(/(\s+)/).filter(x => x);
  if (A.length * B.length > 4e6) return [{ t: 'del', s: a }, { t: 'add', s: b }];
  const key = s => s.toLowerCase().replace(/[^\p{L}\p{M}\p{N}@/_]/gu, '') || s.trim();
  const ka = A.map(key), kb = B.map(key), w = B.length + 1, m = new Uint16Array((A.length + 1) * w);
  for (let i = A.length - 1; i >= 0; i--) for (let j = B.length - 1; j >= 0; j--)
    m[i * w + j] = ka[i] === kb[j] ? m[(i + 1) * w + j + 1] + 1 : Math.max(m[(i + 1) * w + j], m[i * w + j + 1]);
  const out = [], push = (t, s) => { const l = out[out.length - 1]; if (l && l.t === t) l.s += s; else out.push({ t, s }); };
  let i = 0, j = 0;
  while (i < A.length || j < B.length) {
    if (i < A.length && j < B.length && ka[i] === kb[j]) { push('same', B[j]); i++; j++; }
    else if (j >= B.length || (i < A.length && m[(i + 1) * w + j] >= m[i * w + j + 1])) push('del', A[i++]);
    else push('add', B[j++]);
  }
  return out;
}

const dist = (a, b) => {
  let p = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) { const c = [i]; for (let j = 1; j <= b.length; j++) c[j] = Math.min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); p = c; }
  return p[b.length];
};
/** Finds a spelling fix in an edit ("super base" to "Supabase"). Ignores ordinary rewording. */
export function findCorrection(before, after) {
  const strip = s => s.trim().replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{M}\p{N}]+$/gu, '');
  const words = s => s.split(/\s+/).map(strip).filter(Boolean);
  const a = words(before), b = words(after);
  let s = 0; while (s < a.length && s < b.length && a[s] === b[s]) s++;
  let e = 0; while (e < a.length - s && e < b.length - s && a[a.length - 1 - e] === b[b.length - 1 - e]) e++;
  const x = a.slice(s, a.length - e), y = b.slice(s, b.length - e);
  if (!x.length || !y.length || x.length > 3 || y.length > 3) return null;
  const heard = x.join(' '), term = y.join(' '), h = heard.toLowerCase().replace(/\s/g, ''), k = term.toLowerCase().replace(/\s/g, '');
  if (k.length < 3 || heard === term || /^[\d.,:%]+$/.test(k)) return null;
  if (h === k && x.length === y.length && !/\p{Lu}/u.test(term)) return null;
  return dist(h, k) <= Math.max(1, Math.ceil(Math.max(h.length, k.length) * 0.45)) ? { heard, term } : null;
}
