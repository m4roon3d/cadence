// Writes Hindi (Devanagari) and Kannada in the Roman spelling people use in chat.
// Same rules as js/roman.js on the web.
class _Script {
  const _Script(this.c, this.v, this.m, this.virama, this.nasal, this.nukta, this.zero, this.dropA);
  final Map<String, String> c, v, m;
  final String virama, nasal, nukta;
  final int zero;
  final bool dropA;
}

const _dev = _Script(
  {'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'n', 'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'n', 'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n', 'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n', 'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm', 'य': 'y', 'र': 'r', 'ल': 'l', 'व': 'v', 'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h', 'ळ': 'l'},
  {'अ': 'a', 'आ': 'aa', 'इ': 'i', 'ई': 'ee', 'उ': 'u', 'ऊ': 'oo', 'ऋ': 'ri', 'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au', 'ऑ': 'o'},
  {'\u093e': 'aa', '\u093f': 'i', '\u0940': 'ee', '\u0941': 'u', '\u0942': 'oo', '\u0943': 'ri', '\u0947': 'e', '\u0948': 'ai', '\u094b': 'o', '\u094c': 'au', '\u0949': 'o', '\u0945': 'e'},
  '\u094d', '\u0902\u0901', '\u093c', 0x966, true,
);
const _kan = _Script(
  {'ಕ': 'k', 'ಖ': 'kh', 'ಗ': 'g', 'ಘ': 'gh', 'ಙ': 'n', 'ಚ': 'ch', 'ಛ': 'chh', 'ಜ': 'j', 'ಝ': 'jh', 'ಞ': 'n', 'ಟ': 't', 'ಠ': 'th', 'ಡ': 'd', 'ಢ': 'dh', 'ಣ': 'n', 'ತ': 't', 'ಥ': 'th', 'ದ': 'd', 'ಧ': 'dh', 'ನ': 'n', 'ಪ': 'p', 'ಫ': 'ph', 'ಬ': 'b', 'ಭ': 'bh', 'ಮ': 'm', 'ಯ': 'y', 'ರ': 'r', 'ಲ': 'l', 'ವ': 'v', 'ಶ': 'sh', 'ಷ': 'sh', 'ಸ': 's', 'ಹ': 'h', 'ಳ': 'l'},
  {'ಅ': 'a', 'ಆ': 'aa', 'ಇ': 'i', 'ಈ': 'ee', 'ಉ': 'u', 'ಊ': 'oo', 'ಋ': 'ru', 'ಎ': 'e', 'ಏ': 'e', 'ಐ': 'ai', 'ಒ': 'o', 'ಓ': 'o', 'ಔ': 'au'},
  {'\u0cbe': 'aa', '\u0cbf': 'i', '\u0cc0': 'ee', '\u0cc1': 'u', '\u0cc2': 'oo', '\u0cc3': 'ru', '\u0cc6': 'e', '\u0cc7': 'e', '\u0cc8': 'ai', '\u0cca': 'o', '\u0ccb': 'o', '\u0ccc': 'au'},
  '\u0ccd', '\u0c82', '\u0cbc', 0xCE6, false,
);
const _usual = {'में': 'mein', 'मैं': 'main', 'है': 'hai', 'हैं': 'hain', 'हूँ': 'hoon', 'हूं': 'hoon', 'लिए': 'liye', 'लिये': 'liye', 'नहीं': 'nahi', 'यह': 'yeh', 'ये': 'ye', 'वह': 'woh', 'वो': 'woh', 'और': 'aur', 'क्या': 'kya', 'क्यों': 'kyun', 'कहाँ': 'kahan', 'कहां': 'kahan', 'यहाँ': 'yahan', 'यहां': 'yahan', 'वहाँ': 'wahan', 'वहां': 'wahan', 'हाँ': 'haan', 'हां': 'haan', 'बहुत': 'bahut', 'ठीक': 'theek', 'मुझे': 'mujhe', 'तुम्हें': 'tumhe', 'फिर': 'phir', 'वाला': 'wala', 'वाले': 'wale', 'वाली': 'wali'};

class _Sound {
  _Sound(this.c, this.v, {this.auto = false});
  String c, v, n = '';
  bool auto;
}

String _word(String w, _Script s) {
  final known = _usual[w];
  if (known != null) return known;
  final ch = w.runes.map(String.fromCharCode).where((x) => x != s.nukta).toList();
  final u = <_Sound>[];
  for (var i = 0; i < ch.length; i++) {
    final x = ch[i], next = i + 1 < ch.length ? ch[i + 1] : '';
    if (s.c.containsKey(x)) {
      final k = _Sound(s.c[x]!, 'a', auto: true);
      if (s.m.containsKey(next)) {
        k..v = s.m[next]!..auto = false;
        i++;
      } else if (next == s.virama) {
        k..v = ''..auto = false;
        i++;
      }
      u.add(k);
    } else if (s.v.containsKey(x)) {
      u.add(_Sound('', s.v[x]!));
    } else if (s.nasal.contains(x)) {
      if (u.isNotEmpty) u.last.n = 'n';
    } else {
      final d = x.runes.first - s.zero;
      u.add(_Sound(d >= 0 && d < 10 ? '$d' : x, ''));
    }
  }
  if (s.dropA && u.isNotEmpty) {
    // Hindi drops the unwritten "a" at the end of a word and between open syllables.
    if (u.last.auto && u.length > 1 && u.last.n.isEmpty && u[u.length - 2].v.isNotEmpty) u.last.v = '';
    for (var i = u.length - 2; i > 0; i--) {
      if (u[i].auto && u[i].n.isEmpty && u[i - 1].v.isNotEmpty && u[i + 1].c.isNotEmpty && u[i + 1].v.isNotEmpty) u[i].v = '';
    }
  }
  final syl = u.where((x) => x.v.isNotEmpty).length;
  final out = StringBuffer();
  for (var i = 0; i < u.length; i++) {
    var v = u[i].v;
    final end = i == u.length - 1 && u[i].n.isEmpty;
    if (v == 'aa' && (end || (syl > 1 && s.dropA) || (!s.dropA && i > 0))) v = 'a';
    if (v == 'ee' && (end || syl > 1)) v = 'i';
    if (v == 'oo' && (end || syl > 1)) v = 'u';
    out.write(u[i].c + v + u[i].n);
  }
  return out.toString();
}

String toRoman(String text) => text
    .replaceAllMapped(RegExp('[\u0900-\u0963\u0966-\u097F]+'), (m) => _word(m[0]!, _dev))
    .replaceAllMapped(RegExp('[\u0C80-\u0CFF]+'), (m) => _word(m[0]!, _kan))
    .replaceAll('\u0964', '.');
