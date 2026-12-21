// Turns raw speech-to-text into clean writing, entirely on the phone. Same rules as js/cleanup.js.
// The rule throughout: when unsure, leave the words alone.
import 'dart:math';

import 'roman.dart';

class Word {
  const Word(this.term, [this.heard = '']);
  final String term, heard;
}

class Snippet {
  const Snippet(this.cue, this.text);
  final String cue, text;
}

const defaultRules = {'punctuation': true, 'fillers': true, 'backtrack': true, 'lists': true, 'snippets': true};

RegExp _rx(String s, {bool i = true, bool m = false}) => RegExp(s, caseSensitive: !i, multiLine: m, unicode: true);
String _esc(String s) => s.replaceAllMapped(RegExp(r'[.*+?^${}()|[\]\\/]'), (m) => '\\${m[0]}');
// \b only understands ASCII, so words in Hindi or Kannada need explicit edges.
const _l = r'(?<![\p{L}\p{M}\p{N}_])', _r = r'(?![\p{L}\p{M}\p{N}_])';
RegExp _word(String s) => _rx('$_l(?:$s)$_r');
String _spaced(String s, String gap) => _esc(s.trim()).replaceAll(RegExp(r'\s+'), gap);
String _cap(String x) => x.isEmpty ? x : x[0].toUpperCase() + x.substring(1);

class _Vault {
  final items = <String>[];
  String hide(String t) {
    items.add(t);
    return '\uE000${items.length - 1}\uE001';
  }
  String restore(String t) => t.replaceAllMapped(RegExp('\uE000(\\d+)\uE001'), (m) => items[int.parse(m[1]!)]);
}

// ---- Spoken punctuation ----
final _notAStop = _rx(r'\b(?:a|an|the|this|that|each|every|per|any|same|time|trial|grace|notice|probation|billing|class|free|long|short|waiting|cooling|reporting|transition|rest|first|last|next|second|third|one|two|three|holiday|lunch|retention|lock-in|oxford|serial|inverted)$');
String _punctuation(String text) {
  final marks = _rx(r'\b(?:comma|period|full stop|question mark|exclamation (?:mark|point)|new line|new paragraph|colon|semicolon)\b').allMatches(text).length;
  var t = text
      .replaceAll(_rx(r'[ \t]*[,.]?[ \t]*\bnew paragraph\b[ \t]*[,.]?[ \t]*'), '\n\n')
      .replaceAll(_rx(r'[ \t]*[,.]?[ \t]*\b(?:new line|newline)\b(?!\s+(?:of|in|item|character|manager))[ \t]*[,.]?[ \t]*'), '\n')
      .replaceAll(_rx(r'\s*\bquestion mark\b[.,?]?'), '?')
      .replaceAll(_rx(r'\s*\bexclamation (?:mark|point)\b[.,!]?'), '!');
  void mark(String name, String sign, RegExp notNext) {
    final src = t;
    t = src.replaceAllMapped(_rx('(\\S+)([ \\t]+)$name\\b(?=([ \\t]+\\S+)?)'), (m) {
      final prev = m[1]!, after = (m[3] ?? '').trim(), rest = src.substring(m.end);
      final atEnd = rest.trim().isEmpty || RegExp(r'^\s*\n').hasMatch(rest);
      if (_notAStop.hasMatch(prev) || (after.isNotEmpty && notNext.hasMatch(after))) return m[0]!;
      // Mid-sentence, trust it only when the speaker is clearly dictating punctuation.
      if (!atEnd && marks < 2) return m[0]!;
      return prev.replaceFirst(RegExp(r'[,.]$'), '') + sign;
    });
  }
  mark('full stop', '.', _rx(r'^(?:to|on|at|in|for)$'));
  mark('period', '.', _rx(r'^(?:of|is|was|ends?|ended|for|when|where|starts?|started|begins?|has|had|will|in|to|and|or|piece|drama|costume|pains?|tracker|between|from|after|before)$'));
  mark('comma', ',', _rx(r'^(?:separated|delimited|splice|key|seperated)$'));
  return t;
}

// ---- Fillers ----
const _doubled = 'the|a|an|to|of|in|on|and|i|we|is|it|for|with|my|your|our|but|so|if|at|be|are|was|they|he|she|this|will|can';
String _fillers(String text) => text
    .replaceAll(_rx('[ \\t]*,?[ \\t]*$_l(?:u+m+|u+h+|u+h+m+|e+r+m*|h+m+m+|a+h+)$_r[ \\t]*[,.…]*(?=[ \\t]|\$|\\n)'), '')
    .replaceAll(_rx(r',[ \t]*(?:like|you know|i mean|basically|sort of|kind of)[ \t]*,'), '')
    .replaceAll(_rx(r'^[ \t]*(?:like|you know|i mean|basically|so basically|okay so|ok so)[ \t]*,[ \t]*', m: true), '')
    .replaceAll(_rx(r',[ \t]*(?:you know|i mean)[ \t]*(?=[.?!]|$)', m: true), '')
    .replaceAllMapped(_rx('\\b($_doubled)(?:[ \\t]+\\1\\b)+'), (m) => m[1]!)
    .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
    .replaceAll(RegExp(r'^[ \t]+', multiLine: true), '');

// ---- Self-correction ----
const _num = '(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred)';
const _unit = '(?:\\s*(?:%|percent|k|lakhs?|crores?|thousand|hundred|million|minutes?|mins?|hours?|days?|weeks?|months?|rupees|dollars|bucks|people|items|kg|km))?';
const _types = [
  "(?:\\d{1,2}(?:[:.]\\d{2})?\\s*(?:a\\.?m\\.?|p\\.?m\\.?|o'clock)|noon|midnight|$_num(?:\\s+thirty|\\s+fifteen)?\\s*(?:am|pm|o'clock))",
  '(?:next\\s+|this\\s+)?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|today|tomorrow|tonight|yesterday)(?:\\s+(?:morning|afternoon|evening|night))?',
  '(?:january|february|march|april|may|june|july|august|september|october|november|december)(?:\\s+\\d{1,2}(?:st|nd|rd|th)?)?',
  '(?:[\$₹€£]\\s*)?(?:\\d[\\d,]*(?:\\.\\d+)?|$_num)$_unit',
];
const _dayTail = '(?:\\s+(?:on\\s+)?(?:today|tomorrow|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday))?';
const _sep = '\\s*(?:[,.…\\-]+\\s*)*';
const _soft = '(?:(?:no\\s*,?\\s*wait|wait\\s*,?\\s*no|wait|actually\\s+no|no\\s+actually|no|actually|oh\\s+sorry|sorry|i\\s+mean|or\\s+rather|rather|make\\s+(?:that|it))$_sep)+';
const _strong = '(?:no\\s*,?\\s*wait|wait\\s*,?\\s*no|(?:oh\\s+)?sorry\\s*,?\\s*i\\s+mean(?:t)?|or\\s+rather|actually\\s+no|no\\s+sorry)';
const _edge = '(?<![\\p{L}\\p{N}.:])';

String _backtracks(String text) {
  var t = text;
  for (var i = 0; i < 8; i++) {
    final m = _rx(r'[ \t,.]*\b(?:scratch|strike|delete) that\b[ \t,.]*').firstMatch(t);
    if (m == null) break;
    final head = t.substring(0, m.start);
    final cut = ['. ', '? ', '! ', '\n'].map((s) { final k = head.lastIndexOf(s); return k < 0 ? 0 : k + s.length; }).reduce(max);
    t = head.substring(0, cut) + t.substring(m.end);
  }
  // Like for like: a time replaced by a time, a day by a day, a number by a number.
  for (final type in _types) {
    final rx = _rx('$_edge($type)($_dayTail)$_sep$_soft(?:(?:at|on|by|for|to|in)\\s+)?($type)(?![\\p{L}\\p{N}])');
    for (var i = 0; i < 4; i++) {
      final n = t.replaceAllMapped(rx, (m) => m[3]! + (m[2] ?? ''));
      if (n == t) break;
      t = n;
    }
  }
  t = t.replaceAllMapped(_rx('$_edge\\d{1,2}$_sep$_soft(\\d{1,2}(?::\\d{2})?\\s*(?:am|pm))\\b'), (m) => m[1]!);
  // "to Priya, no wait, to Rahul": the speaker restarts from a word they already said.
  final strong = _rx('$_sep(?<![\\p{L}])$_strong(?![\\p{L}])$_sep');
  final space = RegExp(r'\s+');
  for (var i = 0; i < 6; i++) {
    final m = strong.firstMatch(t);
    if (m == null) break;
    final before = t.substring(0, m.start), after = t.substring(m.end);
    if (_rx(r"(?:\b(?:there is|there's|with|has|have|had)|^)$").hasMatch(before.trim()) || _rx(r'^(?:time|list|times|one|body|problem|for|it\b|that\b|what\b)').hasMatch(after)) break;
    final start = max(before.lastIndexOf('\n'), before.indexOf(RegExp(r'[.?!]\s+[^.?!]*$'))) + 1;
    final sent = before.substring(start);
    final words = <String>[];
    sent.splitMapJoin(space, onMatch: (x) { words.add(x[0]!); return ''; }, onNonMatch: (x) { words.add(x); return ''; });
    final first = (_rx(r"^[\p{L}\p{N}']+").stringMatch(after) ?? '').toLowerCase();
    var at = -1;
    for (var k = words.length - 1, seen = 0; k >= 0 && seen < 7; k--) {
      if (words[k].trim().isEmpty) continue;
      seen++;
      if (first.isNotEmpty && words[k].toLowerCase().replaceAll(_rx(r"[^\p{L}\p{N}']"), '') == first) { at = k; break; }
    }
    final remaining = after.split(RegExp(r'[.?!\n]')).first.trim().split(space).where((x) => x.isNotEmpty).length;
    if (at >= 0) {
      t = before.substring(0, start) + words.take(at).join() + after;
    } else if (remaining >= 1 && remaining <= 2 && sent.trim().split(space).length > 2) {
      t = before.replaceFirst(RegExp(r'\S+\s*$'), '') + after;
    } else {
      break;
    }
  }
  return t;
}

// ---- Lists ----
const _ord = ['first(?:ly)?', 'second(?:ly)?', 'third(?:ly)?', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth'];
const _card = ['one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten'];
String _lists(String text) => text.split('\n').map((line) {
      if (RegExp(r'^\s*\d+[.)]\s').hasMatch(line) && !RegExp(r'\s2[.)]\s').hasMatch(line)) return line;
      for (final numbers in [true, false]) {
        final hits = <(int, int)>[];
        var from = 0;
        for (var n = 0; n < 10; n++) {
          final src = numbers
              ? '(?:(?:number|point|item|step)\\s+(?:${_card[n]}|${n + 1})\\b[,:.]?|(?<![\\d.])${n + 1}[.)](?=\\s))'
              : '(?<!\\b(?:the|my|our|your|a|at|his|her|their|very|every|\\d)\\s)\\b${_ord[n]}\\b,?(?!\\s+(?:time|of|floor|class|half|quarter|name|person|day|week|thing))';
          final m = _rx('(?:^|[\\s,.;:])($src)\\s*').allMatches(line, from).firstOrNull;
          if (m == null) break;
          hits.add((m.start, m.end));
          from = m.end;
        }
        if (hits.length < (numbers ? 2 : 3)) continue;
        final items = [
          for (var i = 0; i < hits.length; i++)
            line
                .substring(hits[i].$2, i + 1 < hits.length ? max(hits[i].$2, hits[i + 1].$1) : line.length)
                .trim()
                .replaceFirst(_rx(r'^(?:is|to be)\s+'), '')
                .replaceFirst(_rx(r'[\s,;]+(?:and(?:\s+then)?|then)?[\s,;]*$'), '')
                .replaceFirst(RegExp(r'[.]$'), '')
                .trim(),
        ];
        if (items.any((x) => x.isEmpty)) continue;
        final intro = line.substring(0, hits.first.$1).trim().replaceFirst(RegExp(r'[,;:.]+$'), '');
        return (intro.isEmpty ? '' : '$intro:\n') + [for (var i = 0; i < items.length; i++) '${i + 1}. ${_cap(items[i])}'].join('\n');
      }
      return line;
    }).join('\n');

// ---- Code words ----
const _stop = {'in', 'and', 'or', 'inside', 'into', 'for', 'to', 'from', 'with', 'on', 'at', 'is', 'are', 'of', 'the', 'function', 'method', 'variable', 'class', 'file', 'by', 'when', 'that', 'which', 'returns', 'return', 'as', 'then', 'so', 'should', 'but', 'if', 'using', 'end'};
String _case(String kind, List<String> w) => switch (kind) {
      'camel' => w.first + w.skip(1).map(_cap).join(),
      'pascal' => w.map(_cap).join(),
      'snake' => w.join('_'),
      'kebab' => w.join('-'),
      _ => w.join('_').toUpperCase(),
    };
String _code(String text, _Vault vault) => text.replaceAllMapped(_rx(r'\b(camel|pascal|snake|kebab|constant)[ \-]?case[ \t]+((?:(?!(?:camel|pascal|snake|kebab|constant)[ \-]?case\b)[a-z0-9]+[ \t]*){1,8})'), (m) {
      final all = m[2]!.trim().split(RegExp(r'\s+')), use = <String>[];
      for (final x in all) {
        final w = x.toLowerCase();
        if ((_stop.contains(w) && use.isNotEmpty) || use.length == 5) break;
        use.add(w);
      }
      var rest = all.skip(use.length).toList();
      if (rest.isNotEmpty && rest.first == 'end') rest = rest.skip(1).toList();
      return vault.hide(_case(m[1]!.toLowerCase(), use)) + (rest.isEmpty ? '' : ' ${rest.join(' ')}') + (RegExp(r'\s$').hasMatch(m[2]!) ? ' ' : '');
    });

// ---- Tone ----
const _formal = [['hey', 'Hello'], ['hi', 'Hello'], ["can't", 'cannot'], ["won't", 'will not'], ["don't", 'do not'], ["didn't", 'did not'], ["doesn't", 'does not'], ["isn't", 'is not'], ["aren't", 'are not'], ["wasn't", 'was not'], ["i'm", 'I am'], ["i'll", 'I will'], ["i've", 'I have'], ["i'd like", 'I would like'], ["we're", 'we are'], ["we'll", 'we will'], ["we've", 'we have'], ["it's", 'it is'], ["that's", 'that is'], ["you're", 'you are'], ["let's", 'let us'], ['gonna', 'going to'], ['wanna', 'want to'], ['gotta', 'have to'], ['thanks', 'Thank you'], ['yeah', 'yes'], ['asap', 'as soon as possible']];
String _toneFormal(String t) {
  for (final [a, b] in _formal) {
    final s = t;
    t = s.replaceAllMapped(_word(_esc(a).replaceAll("'", "['’]")), (m) {
      final starts = m.start == 0 || RegExp(r'[.?!\n]\s*$').hasMatch(s.substring(0, m.start));
      return starts ? _cap(b) : RegExp(r'^I\b').hasMatch(b) ? b : b[0].toLowerCase() + b.substring(1);
    });
  }
  return t;
}

const _apos = {'im': "I'm", 'ive': "I've", 'dont': "don't", 'didnt': "didn't", 'doesnt': "doesn't", 'isnt': "isn't", 'arent': "aren't", 'wasnt': "wasn't", 'werent': "weren't", 'couldnt': "couldn't", 'wouldnt': "wouldn't", 'shouldnt': "shouldn't", 'havent': "haven't", 'hasnt': "hasn't", 'youre': "you're", 'theyre': "they're", 'thats': "that's", 'whats': "what's"};
String _english(String t) => t
    .replaceAllMapped(RegExp("(?<![\\w@/.'’-])(${_apos.keys.join('|')})(?![\\w@/'’-])", caseSensitive: false), (m) {
      final f = _apos[m[1]!.toLowerCase()]!;
      return RegExp('^[A-Z]').hasMatch(m[0]!) ? _cap(f) : f;
    })
    .replaceAllMapped(RegExp(r'(^|[.!?\n]\s*|\b(?:team|guys|all|everyone|so|then|and|ok|okay|please|yes|yeah|bro|folks),?\s+)(l)ets(?=\s+[a-z])', caseSensitive: false), (m) => "${m[1]}${m[2]}et's")
    .replaceAllMapped(RegExp(r'(?<![\w@/.-])(monday|tuesday|wednesday|thursday|friday|saturday|sunday|january|february|april|june|july|august|september|october|november|december)(?=s?\b)'), (m) => _cap(m[0]!));

final _question = _rx(r"^(?:(?:hey|hi|so|and|but|ok|okay)[ ,]+)?(?:(?:can|could|would|will|do|does|did|are|is|should|have|has) (?:you|we|i|they|he|she|it|the|this|that|there|anyone|someone)\b|(?:what|where|who|why|how|when)(?:'s| is| are| do| does| did| can| should| would| will| was| were| about| much| many| long)\b)");

String _sentences(String t, String tone) {
  t = t
      .replaceAllMapped(RegExp(r'[ \t]+([.,!?;:])'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'([,;])(?=[^\s\d])'), (m) => '${m[1]} ')
      .replaceAllMapped(RegExp(r'([.!?]){2,}(?!\.)'), (m) => RegExp(r'^\.+$').hasMatch(m[0]!) ? (m[0]!.length > 2 ? '…' : '.') : m[0]![0])
      .replaceAllMapped(RegExp(r',\s*([.!?])'), (m) => m[1]!)
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .replaceAll(RegExp(r'[ \t]*\n[ \t]*'), '\n')
      .replaceAll(RegExp(r'^[\s,;]+|[\s,]+$'), '');
  if (t.isEmpty) return '';
  if (tone == 'relaxed') {
    return t
        .split('\n')
        .map((l) => l.replaceFirstMapped(_rx(r'^\p{Lu}(?=\p{Ll}|\s)', i: false), (m) => m[0]!.toLowerCase()).replaceFirst(RegExp(r'(?<![.…])[.]$'), ''))
        .join('\n')
        .replaceAll(RegExp(r"\bI(?=\b|')"), 'i');
  }
  t = t.replaceAll(_rx(r"(?<![\p{L}\p{N}'@\/_.\-])i(?=[\s,.?!]|['’](?:m|ll|ve|d|re|s)\b|$)", i: false), 'I');
  final lines = t.split('\n');
  return [for (var i = 0; i < lines.length; i++) _line(lines[i], i == lines.length - 1)].join('\n');
}

String _line(String line, bool last) {
  if (line.isEmpty) return line;
  line = line
      .replaceFirstMapped(_rx(r'^(\d+[.)]\s+)?(\p{Ll})', i: false), (m) => (m[1] ?? '') + m[2]!.toUpperCase())
      .replaceAllMapped(_rx(r'([.!?]\s+)(\p{Ll})', i: false), (m) => m[1]! + m[2]!.toUpperCase());
  if (RegExp(r'^\d+[.)]\s').hasMatch(line) || RegExp(r'[.!?…:;,\u0964]$').hasMatch(line) || _rx(r'[\u{1F300}-\u{1FAFF}]$').hasMatch(line)) return line;
  if (line.endsWith('\uE001') && !line.contains(RegExp(r'\s'))) return line;
  // Greetings and sign-offs on their own line take a comma, not a full stop.
  if (_rx(r'^(?:hi|hello|hey|dear)\b').hasMatch(line) && line.split(' ').length <= 3 && !last) return '$line,';
  if (_rx(r'^(?:best|regards|thanks|thank you|cheers|best regards|kind regards|warm regards|sincerely)$').hasMatch(line)) return '$line,';
  final end = line.split(RegExp(r'(?<=[.!?])\s+')).last;
  return line + (_question.hasMatch(end) ? '?' : RegExp('[\u0900-\u097F]\$').hasMatch(line) ? '\u0964' : '.');
}

/// Cleans dictated words. [tone] is relaxed, casual, formal or upbeat.
String cleanUp(String? raw, {Map<String, bool> rules = const {}, List<Word> words = const [], List<Snippet> snippets = const [], String tone = 'casual', bool code = false, bool roman = false}) {
  bool on(String k) => rules[k] ?? defaultRules[k]!;
  final vault = _Vault();
  var t = (raw ?? '').replaceAll(RegExp('[\uE000\uE001]'), '').replaceAll('\u00A0', ' ').trim();
  if (t.isEmpty) return '';
  if (roman) t = toRoman(t);
  if (on('fillers')) t = _fillers(t);
  if (on('snippets')) {
    for (final s in snippets.where((s) => s.cue.trim().isNotEmpty).toList()..sort((a, b) => b.cue.length - a.cue.length)) {
      t = t.replaceAllMapped(_word(_spaced(s.cue, r'\s+')), (_) => vault.hide(s.text));
    }
  }
  if (on('punctuation')) t = _punctuation(t);
  if (on('backtrack')) t = _backtracks(t);
  for (final w in words.where((w) => w.term.trim().isNotEmpty)) {
    if (w.heard.trim().isNotEmpty) t = t.replaceAllMapped(_word(_spaced(w.heard, r'[\s\-]+')), (_) => w.term);
    t = t.replaceAllMapped(_word(_esc(w.term.trim())), (_) => w.term);
  }
  if (code) t = _code(t, vault);
  if (on('lists')) t = _lists(t);
  if (tone == 'formal') t = _toneFormal(t);
  t = _sentences(_english(t), tone);
  if (tone == 'upbeat') t = t.replaceFirst(RegExp(r'\.$'), '!');
  // A snippet that already ends in punctuation does not need another mark.
  t = t.replaceAllMapped(RegExp('\uE000(\\d+)\uE001([.,])'), (m) {
    final s = vault.items[int.parse(m[1]!)];
    return _rx(r'[\p{L}\p{N})]$').hasMatch(s) && !RegExp(r'\n|https?:').hasMatch(s) ? m[0]! : m[0]!.substring(0, m[0]!.length - 1);
  });
  return vault.restore(t).replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
