// Spots things to do in what the person said, and works out real dates.
const DAYS = ['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday'];
const NUMS = { a: 1, an: 1, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12, fifteen: 15, twenty: 20, thirty: 30, 'half an': .5 };

export function findWhen(text, now = new Date()) {
  const t = text.toLowerCase(); let d = null, timed = false; const bits = [];
  const hit = (rx, fn) => { const m = rx.exec(t); if (m && fn(m) !== false) bits.push([m.index, m.index + m[0].length]); return m; };
  hit(/\bin (half an|an?|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|\d+) (minutes?|mins?|hours?|hrs?|days?|weeks?)\b/, m => { const k = NUMS[m[1]] ?? +m[1], u = m[2][0]; d = new Date(now); if (u === 'm') { d = new Date(+now + k * 6e4); timed = true; } else if (u === 'h') { d = new Date(+now + k * 36e5); timed = true; } else d.setDate(d.getDate() + k * (u === 'w' ? 7 : 1)); });
  if (!d) hit(/\b(?:(?:by|on|before|due) )?(day after tomorrow|today|tonight|tomorrow|eod|end of (?:the )?day|end of (?:the )?week|(?:(?:next|this|coming) )?(?:sunday|monday|tuesday|wednesday|thursday|friday|saturday)|next week)\b/, m => {
    d = new Date(now); const w = m[1];
    if (w === 'day after tomorrow') d.setDate(d.getDate() + 2); else if (w === 'tomorrow') d.setDate(d.getDate() + 1); else if (w === 'next week') d.setDate(d.getDate() + 7);
    else if (/week$/.test(w)) d.setDate(d.getDate() + ((5 - d.getDay() + 7) % 7));
    else { const k = DAYS.findIndex(x => w.endsWith(x)); if (k >= 0) d.setDate(d.getDate() + ((k - d.getDay() + 7) % 7 || 7)); else if (w === 'tonight') { d.setHours(20, 0, 0, 0); timed = true; } }
  });
  hit(/\b(?:(?:at|by|around) )?(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?|o'clock)(?![a-z])|\bat (\d{1,2})(?::(\d{2}))?\b(?!\s*(?:%|percent|people|items|rupees|kg|km))|\b(?:at )?(noon|midnight)\b/, m => {
    let h = m[6] ? (m[6] === 'noon' ? 12 : 0) : +(m[1] || m[4]); const min = +(m[2] || m[5] || 0); if (h > 23 || min > 59) return false;
    const ap = (m[3] || '')[0]; if (ap === 'p' && h < 12) h += 12; else if (ap === 'a' && h === 12) h = 0; else if (!m[6] && ap !== 'a' && h > 0 && h < 8) h += 12;
    const had = !!d; d ||= new Date(now); d.setHours(h, min, 0, 0); timed = true; if (!had && +d <= +now) d.setDate(d.getDate() + 1);
  });
  if (!d) return null; if (!timed) d.setHours(9, 0, 0, 0);
  const rest = bits.sort((a, b) => b[0] - a[0]).reduce((s, [a, b]) => s.slice(0, a) + s.slice(b), text).replace(/\s+/g, ' ').replace(/\s+([.,!?])/g, '$1').replace(/\s+(?:at|by|on|for|around)\s*(?=[.,!?]|$)/gi, '').trim();
  return { due: +d, timed, rest };
}
const NAME = "([\\p{Lu}][\\p{L}'’-]+(?:\\s+[\\p{Lu}][\\p{L}'’-]+)?)";
const tidy = s => { s = s.trim().replace(/[,\s]+please[.!\s]*$/i, '').replace(/^[,.\s]+|[,.\s!]+$/g, ''); return s && s[0].toUpperCase() + s.slice(1); };

export function findTodo(text, now = new Date()) {
  if (!text || text.length < 8) return null;
  for (const s of text.split(/(?<=[.!?])\s+|\n+/)) {
    let m;
    const make = (kind, body, who = '') => { const w = findWhen(body, now); const title = tidy(w ? w.rest : body); return title && title.length > 1 ? { kind, title, who, due: w?.due || null, timed: !!w?.timed, from: s.trim() } : null; };
    if ((m = /^(?:(?:please|can you|also|and|ok|okay|hey)[, ]+)*(?:create|file|open|log|raise|add)\s+(?:an?\s+|the\s+)?(?:new\s+)?(?:linear\s+|jira\s+|github\s+)?(?:ticket|issue|bug)\b\s*(.*)$/i.exec(s))) {
      const who = new RegExp(`^for\\s+${NAME}`, 'u').exec(m[1]); return make('ticket', (who ? m[1].slice(who[0].length) : m[1]).replace(/^\s*(?:to|that|about|saying|for|:)\s+/i, ''), who?.[1]);
    }
    if ((m = /\b(?:schedule|book|set up|arrange)\s+(?:an?\s+|the\s+)?(?:(\d+)[\s-]*(?:minutes?|mins?|m)\s+)?(meeting|call|sync|catch[ -]?up|appointment|demo|review|interview|lunch|dinner|coffee)\b\s*(.*)$/i.exec(s)) && !/\b(?:did|didn't|was|were|had|already)\b/i.test(s)) {
      const who = new RegExp(`\\bwith\\s+${NAME}`, 'u').exec(m[3]), DAY = /^(?:Mon|Tues|Wednes|Thurs|Fri|Satur|Sun)day$/; let name = who?.[1] || ''; if (DAY.test(name.split(' ').pop())) name = name.split(' ').slice(0, -1).join(' ');
      return make('event', tidy(m[2]) + ' ' + m[3], name);
    }
    if ((m = /\b(?:remind me|remember|don't let me forget|note to self)[,:]?\s+(?:to\s+|that\s+|about\s+)?(.+)$/i.exec(s)) && !/\b(?:do|did|can't|cannot) (?:you|i|we)? ?remember\b|^i remember\b/i.test(s)) return make('task', m[1]);
    if ((m = /\b(?:i|we) (?:need|have) to (?:remember|not forget) to (.+)$/i.exec(s)) || (m = /^(?:to ?do|task)[,: ]+(.+)$/i.exec(s))) return make('task', m[1]);
  }
  return null;
}
/** Meeting highlights without AI: picks real sentences, invents nothing. */
export function pickHighlights(m) {
  const actions = [], decisions = [], scored = [];
  m.lines.forEach((l, i) => l.text.split(/(?<=[.!?])\s+/).forEach(s => {
    const n = s.split(/\s+/).length; if (n < 4) return;
    if (/\b(?:i|we|you|he|she|they)(?:'ll| will| need to| have to| should)\b|\blet's\b|\bby (?:monday|tuesday|wednesday|thursday|friday|tomorrow|eod)\b|\baction item\b/i.test(s) && !s.endsWith('?')) actions.push({ text: s, who: /\bi(?:'ll| will| need)/i.test(s) ? l.who : '' });
    else if (/\b(?:decided|agreed|approved|going with|final|confirmed|we chose)\b/i.test(s)) decisions.push(s);
    else scored.push({ s, i, v: (/\d/.test(s) ? 2 : 0) + (/\b(?:important|key|main|problem|risk|goal|priority|deadline|because|launch|budget|blocked)\b/i.test(s) ? 3 : 0) + Math.min(2, n / 10) });
  }));
  return { by: 'device', points: scored.sort((a, b) => b.v - a.v).slice(0, 5).sort((a, b) => a.i - b.i).map(x => x.s), decisions: decisions.slice(0, 5), actions: actions.slice(0, 8) };
}
// ---------- Handing over to a calendar ----------
const z = d => new Date(d).toISOString().replace(/[-:]|\.\d{3}/g, '');
const day = d => { const x = new Date(d); return `${x.getFullYear()}${String(x.getMonth() + 1).padStart(2, '0')}${String(x.getDate()).padStart(2, '0')}`; };
const span = t => (t.timed ? [z(t.due), z(t.due + 18e5)] : [day(t.due), day(t.due + 864e5)]);
export const googleCalendar = t => `https://calendar.google.com/calendar/render?${new URLSearchParams({ action: 'TEMPLATE', text: t.title, dates: span(t).join('/'), details: t.from || '' })}`;
export function ics(t) {
  const e = s => String(s).replace(/([\\;,])/g, '\\$1').replace(/\r?\n/g, '\\n'), [a, b] = span(t), v = t.timed ? '' : ';VALUE=DATE';
  const fold = l => { const out = []; let c = '', n = 0; for (const ch of l) { const k = new TextEncoder().encode(ch).length; if (n + k > 73) { out.push(c); c = ' '; n = 1; } c += ch; n += k; } return [...out, c].join('\r\n'); };
  return ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Cadence//EN', 'BEGIN:VEVENT', `UID:${t.id}@cadence`, `DTSTAMP:${z(Date.now())}`, `DTSTART${v}:${a}`, `DTEND${v}:${b}`, `SUMMARY:${e(t.title)}`, `DESCRIPTION:${e(t.from || '')}`, 'BEGIN:VALARM', 'ACTION:DISPLAY', 'DESCRIPTION:Reminder', 'TRIGGER:-PT15M', 'END:VALARM', 'END:VEVENT', 'END:VCALENDAR'].map(fold).join('\r\n') + '\r\n';
}
