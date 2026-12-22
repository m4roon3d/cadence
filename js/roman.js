// Writes Hindi (Devanagari) and Kannada in the Roman spelling people use in chat.
// Good for everyday messages. It is not a scholarly transliteration.
const DEV = {
  c: { क:'k',ख:'kh',ग:'g',घ:'gh',ङ:'n',च:'ch',छ:'chh',ज:'j',झ:'jh',ञ:'n',ट:'t',ठ:'th',ड:'d',ढ:'dh',ण:'n',त:'t',थ:'th',द:'d',ध:'dh',न:'n',प:'p',फ:'ph',ब:'b',भ:'bh',म:'m',य:'y',र:'r',ल:'l',व:'v',श:'sh',ष:'sh',स:'s',ह:'h',ळ:'l' },
  v: { अ:'a',आ:'aa',इ:'i',ई:'ee',उ:'u',ऊ:'oo',ऋ:'ri',ए:'e',ऐ:'ai',ओ:'o',औ:'au',ऑ:'o' },
  m: { 'ा':'aa','ि':'i','ी':'ee','ु':'u','ू':'oo','ृ':'ri','े':'e','ै':'ai','ो':'o','ौ':'au','ॉ':'o','ॅ':'e' }, virama: '्', nasal: 'ंँ', nukta: '़', digit0: 0x966,
};
const KAN = {
  c: { ಕ:'k',ಖ:'kh',ಗ:'g',ಘ:'gh',ಙ:'n',ಚ:'ch',ಛ:'chh',ಜ:'j',ಝ:'jh',ಞ:'n',ಟ:'t',ಠ:'th',ಡ:'d',ಢ:'dh',ಣ:'n',ತ:'t',ಥ:'th',ದ:'d',ಧ:'dh',ನ:'n',ಪ:'p',ಫ:'ph',ಬ:'b',ಭ:'bh',ಮ:'m',ಯ:'y',ರ:'r',ಲ:'l',ವ:'v',ಶ:'sh',ಷ:'sh',ಸ:'s',ಹ:'h',ಳ:'l' },
  v: { ಅ:'a',ಆ:'aa',ಇ:'i',ಈ:'ee',ಉ:'u',ಊ:'oo',ಋ:'ru',ಎ:'e',ಏ:'e',ಐ:'ai',ಒ:'o',ಓ:'o',ಔ:'au' },
  m: { 'ಾ':'aa','ಿ':'i','ೀ':'ee','ು':'u','ೂ':'oo','ೃ':'ru','ೆ':'e','ೇ':'e','ೈ':'ai','ೊ':'o','ೋ':'o','ೌ':'au' }, virama: '್', nasal: 'ಂ', nukta: '಼', digit0: 0xCE6,
};
const USUAL = { 'में':'mein','मैं':'main','है':'hai','हैं':'hain','हूँ':'hoon','हूं':'hoon','लिए':'liye','लिये':'liye','नहीं':'nahi','यह':'yeh','ये':'ye','वह':'woh','वो':'woh','और':'aur','क्या':'kya','क्यों':'kyun','कहाँ':'kahan','कहां':'kahan','यहाँ':'yahan','यहां':'yahan','वहाँ':'wahan','वहां':'wahan','हाँ':'haan','हां':'haan','बहुत':'bahut','ठीक':'theek','मुझे':'mujhe','तुम्हें':'tumhe','फिर':'phir','थोड़ा':'thoda','वाला':'wala','वाले':'wale','वाली':'wali' };

function wordToRoman(w, S) {
  if (USUAL[w]) return USUAL[w];
  const u = []; // sounds: {c, v}
  const ch = [...w.normalize('NFC').replace(/ड़/g, 'ड').replace(/ढ़/g, 'ढ').replace(/ज़/g, 'ज').replace(/फ़/g, 'फ')];
  for (let i = 0; i < ch.length; i++) {
    const x = ch[i];
    if (S.c[x]) {
      const c = { c: S.c[x], v: 'a', auto: true };
      if (ch[i + 1] === S.nukta) i++;
      if (S.m[ch[i + 1]]) { c.v = S.m[ch[++i]]; c.auto = false; } else if (ch[i + 1] === S.virama) { c.v = ''; c.auto = false; i++; }
      u.push(c);
    } else if (S.v[x]) u.push({ c: '', v: S.v[x] });
    else if (S.nasal.includes(x)) { if (u.length) u[u.length - 1].n = 'n'; }
    else if (x.codePointAt(0) >= S.digit0 && x.codePointAt(0) < S.digit0 + 10) u.push({ c: String(x.codePointAt(0) - S.digit0), v: '' });
    else if (x !== S.nukta) u.push({ c: x, v: '' });
  }
  if (S === DEV) { // Hindi drops the unwritten "a" at the end of a word and between open syllables.
    const last = u[u.length - 1];
    if (last?.auto && u.length > 1 && !last.n && u[u.length - 2].v) last.v = '';
    for (let i = u.length - 2; i > 0; i--) if (u[i].auto && !u[i].n && u[i - 1].v && u[i + 1].c && u[i + 1].v) { u[i].v = ''; }
  }
  const syl = u.filter(x => x.v).length;
  return u.map((x, i) => {
    let v = x.v; const end = i === u.length - 1 && !x.n;
    if (v === 'aa' && (end || (syl > 1 && S === DEV) || (S === KAN && i > 0))) v = 'a';
    if (v === 'ee' && (end || syl > 1)) v = 'i';
    if (v === 'oo' && (end || syl > 1)) v = 'u';
    return x.c + v + (x.n || '');
  }).join('');
}
export function toRoman(text) {
  return text.replace(/[\u0900-\u0963\u0966-\u097F]+/g, w => wordToRoman(w, DEV)).replace(/[\u0C80-\u0CFF]+/g, w => wordToRoman(w, KAN)).replace(/।/g, '.');
}
