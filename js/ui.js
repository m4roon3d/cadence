// Small helpers: safe templates, toasts, sheets, the waveform.
import { icon } from './icons.js';
class Safe { constructor(s) { this.s = s; } toString() { return this.s; } }
const E = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
const out = v => v == null || v === false ? '' : v instanceof Safe ? v.s : Array.isArray(v) ? v.map(out).join('') : String(v).replace(/[&<>"']/g, c => E[c]);
/** Everything placed in a template is escaped unless it is itself a template. */
export const h = (s, ...v) => new Safe(s.reduce((a, x, i) => a + out(v[i - 1]) + x));
export const ic = n => new Safe(icon(n));
export const $ = (q, r = document) => r.querySelector(q);
export const put = (el, t) => { el.innerHTML = out(t); };

export function toast(msg, act) {
  const box = $('#toasts'), t = document.createElement('div'); t.className = 'toast'; put(t, h`<span>${msg}</span>${act && h`<button type="button">${act.label}</button>`}`);
  // A modal sheet covers the page, so messages have to be lifted above it.
  try { box.popover = 'manual'; if (box.matches(':popover-open')) box.hidePopover(); box.showPopover(); } catch { /* shows beneath on older browsers */ }
  box.replaceChildren(t);
  const end = () => { t.remove(); if (!box.children.length) try { box.hidePopover(); } catch { /* fine */ } }; const k = setTimeout(end, act ? 7000 : 3600 + msg.length * 18);
  if (act) $('button', t).onclick = () => { clearTimeout(k); end(); act.fn(); };
}
let onclose = null;
export function openSheet(title, body, { full = false, closed, head = true } = {}) {
  const s = $('#sheet'); if (!s.open) onclose = null; else if (onclose) { onclose(); }
  onclose = closed || null; s.className = full ? 'full' : ''; s.setAttribute('aria-label', title);
  put(s, h`${head && h`<div class="sh"><h2>${title}</h2><button class="ico" data-do="close" aria-label="Close">${ic('x')}</button></div>`}<div class="sb">${body}</div>`);
  if (!s.open) s.showModal(); $('.sb', s).scrollTop = 0;
}
export const closeSheet = () => { const s = $('#sheet'); if (!s.open) return; const f = onclose; onclose = null; s.close(); f?.(); };
$('#sheet').addEventListener('close', e => { if (e.target.open) return; const f = onclose; onclose = null; f?.(); });
$('#sheet').addEventListener('click', e => { if (e.target.id === 'sheet') { const r = e.target.getBoundingClientRect(); if (e.clientY < r.top || e.clientX < r.left || e.clientX > r.right || e.clientY > r.bottom) closeSheet(); } });
export const sheetOpen = () => $('#sheet').open;

export function drawWave(canvas, levels, live) {
  const c = canvas.getContext('2d'), r = Math.min(3, devicePixelRatio || 1), W = canvas.clientWidth, H = canvas.clientHeight; if (!W) return;
  if (canvas.width !== Math.round(W * r)) { canvas.width = W * r; canvas.height = H * r; }
  c.setTransform(r, 0, 0, r, 0, 0); c.clearRect(0, 0, W, H); c.fillStyle = getComputedStyle(canvas).color;
  const w = H > 60 ? 5 : 3, step = w * 1.9, n = Math.floor(W / step);
  for (let i = 0; i < n; i++) { const v = levels[levels.length - n + i] ?? 0, k = Math.max(w, Math.min(1, v * 1.15) * H); c.globalAlpha = live ? .28 + .72 * (i / n) : .9; c.beginPath(); c.roundRect(i * step, (H - k) / 2, w, k, w / 2); c.fill(); }
  c.globalAlpha = 1;
}
export const print = p => p?.length ? h`<span class="print" aria-hidden="true">${p.map(v => new Safe(`<i style="height:${Math.round(12 + Math.min(1, +v || 0) * 88)}%"></i>`))}</span>` : '';
export const clock = s => { s = Math.max(0, Math.floor(s)); const m = Math.floor(s / 60), x = String(s % 60).padStart(2, '0'); return m >= 60 ? `${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')}:${x}` : `${m}:${x}`; };
export const length = s => s < 60 ? `${Math.max(1, Math.round(s))} sec` : `${Math.round(s / 60)} min`;
export const dayKey = d => { d = new Date(d); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };
export const dayName = at => { const k = dayKey(at), now = new Date(), y = new Date(); y.setDate(y.getDate() - 1); return k === dayKey(now) ? 'Today' : k === dayKey(y) ? 'Yesterday' : new Date(at).toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long', ...(new Date(at).getFullYear() !== now.getFullYear() ? { year: 'numeric' } : {}) }); };
export const timeOf = at => new Date(at).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' });
export function download(name, text, type) { const u = URL.createObjectURL(new Blob([text], { type })), a = document.createElement('a'); a.href = u; a.download = name; document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(u), 20000); }
export async function copy(text) {
  try { await navigator.clipboard.writeText(text); return true; } catch { /* try the old way */ }
  const t = document.createElement('textarea'), host = sheetOpen() ? $('#sheet') : document.body; t.value = text; t.readOnly = true; t.style.cssText = 'position:fixed;opacity:0;font-size:16px'; host.append(t); t.select(); let ok = false; try { ok = document.execCommand('copy'); } catch { /* not allowed */ } t.remove(); return ok;
}
export const hush = () => { const b = $('#toasts'); b.replaceChildren(); try { b.hidePopover(); } catch { /* not showing */ } };
