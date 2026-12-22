// Everything is kept in one file in the app's private folder. The bubble and the app both use it,
// so it is read afresh before each change instead of being held in memory.
import 'dart:convert';
import 'dart:io';

import 'cleanup.dart';

class Entry {
  Entry({required this.id, required this.at, this.place = 'message', this.app = '', this.raw = '', this.text = '', this.secs = 0, this.wav = '', this.failed = ''});
  factory Entry.from(Map<String, dynamic> m) => Entry(id: '${m['id']}', at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0), place: '${m['place'] ?? 'message'}', app: '${m['app'] ?? ''}', raw: '${m['raw'] ?? ''}', text: '${m['text'] ?? ''}', secs: (m['secs'] as num?)?.toDouble() ?? 0, wav: '${m['wav'] ?? ''}', failed: '${m['failed'] ?? ''}');
  final String id, place, app, raw;
  final DateTime at;
  final double secs;
  String text, wav, failed;
  int get words => text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;
  Map<String, dynamic> toJson() => {'id': id, 'at': at.millisecondsSinceEpoch, 'place': place, 'app': app, 'raw': raw, 'text': text, 'secs': secs, 'wav': wav, 'failed': failed};
}

const places = {'message': 'Message', 'email': 'Email', 'note': 'Note', 'code': 'Code'};
const _tones = {'message': 'casual', 'email': 'formal', 'note': 'casual', 'code': 'casual'};
const tones = {'relaxed': 'Relaxed, all lowercase', 'casual': 'Natural', 'formal': 'Formal', 'upbeat': 'Upbeat'};
/// How Gemini should write it. The first is the default for chats.
const styles = {'fix': 'Fix my English', 'friendly': 'Friendly', 'professional': 'Professional', 'english': 'In English', 'kannada': 'In Kannada', 'hindi': 'In Hindi', 'said': 'As I said it'};

class MyStyle {
  const MyStyle(this.id, this.name, this.how);
  final String id, name, how;
}
const _styles = {'message': 'fix', 'email': 'professional', 'note': 'fix', 'code': 'fix'};
const languages = {'en-IN': 'English (India)', 'en-US': 'English (US)', 'en-GB': 'English (UK)', 'hi-IN': 'Hindi, हिन्दी', 'kn-IN': 'Kannada, ಕನ್ನಡ', 'ta-IN': 'Tamil', 'te-IN': 'Telugu', 'ml-IN': 'Malayalam', 'mr-IN': 'Marathi', 'bn-IN': 'Bengali', 'gu-IN': 'Gujarati', 'es-ES': 'Spanish', 'fr-FR': 'French', 'de-DE': 'German', 'pt-BR': 'Portuguese', 'ja-JP': 'Japanese'};

/// Guesses what someone is writing from the app they are in.
String placeFor(String app) {
  final a = app.toLowerCase();
  if (RegExp(r'gmail|\.gm$|outlook|mail').hasMatch(a)) return 'email';
  if (RegExp(r'docs|keep|notion|obsidian|onenote|evernote|\.notes').hasMatch(a)) return 'note';
  if (RegExp(r'github|termux|acode|spck|anthropic|openai|cursor').hasMatch(a)) return 'code';
  return 'message';
}

class Store {
  Store(this.dir);
  final String dir;
  Map<String, dynamic> _m = {};
  File get _file => File('$dir/cadence.json');

  Store load() {
    try {
      final x = jsonDecode(_file.readAsStringSync());
      _m = x is Map<String, dynamic> ? x : {};
    } on Exception {
      _m = {};
    }
    return this;
  }

  /// Reads the newest file, makes one change and writes it back whole.
  void change(void Function(Map<String, dynamic> m) fn) {
    load();
    fn(_m);
    final t = File('$dir/cadence.json.new')..writeAsStringSync(jsonEncode(_m), flush: true);
    t.renameSync(_file.path);
  }

  void set(String k, Object? v) => change((m) => m[k] = v);
  String _s(String k, String d) => _m[k] is String ? _m[k] as String : d;
  bool _b(String k, bool d) => _m[k] is bool ? _m[k] as bool : d;
  List<Map<String, dynamic>> _list(String k) => (_m[k] is List ? _m[k] as List : const []).whereType<Map<String, dynamic>>().toList();

  String get engine => _s('engine', 'live');
  String get lang => languages.containsKey(_s('lang', '')) ? _s('lang', '') : 'en-IN';
  String get key => _s('key', '');
  String get model => _s('model', 'gemini-3.5-flash-lite');
  String get place => places.containsKey(_s('place', '')) ? _s('place', '') : 'message';
  String get theme => _s('theme', 'system');
  bool get save => _b('save', true);
  bool get back => _b('back', true);
  bool get roman => _b('roman', false);
  bool get welcomed => _b('welcomed', false);
  Map<String, bool> get rules => {for (final k in defaultRules.keys) k: _b('rule.$k', true)};
  String tone(String place) => tones.containsKey(_s('tone.$place', '')) ? _s('tone.$place', '') : _tones[place] ?? 'casual';

  /// Remembered for each app, then for the kind of writing.
  String style(String app, String place) {
    for (final k in ['style.$app', 'style.$place']) {
      if (allStyles.containsKey(_s(k, ''))) return _s(k, '');
    }
    return _styles[place] ?? 'fix';
  }

  /// Built-in styles, then the person's own, with "As I said it" last.
  Map<String, String> get allStyles => {for (final e in styles.entries) if (e.key != 'said') e.key: e.value, for (final m in myStyles) m.id: m.name, 'said': styles['said']!};
  List<MyStyle> get myStyles => _list('mystyles').map((m) => MyStyle('${m['id']}', '${m['name'] ?? ''}'.trim(), '${m['how'] ?? ''}'.trim())).where((x) => x.name.isNotEmpty && x.how.isNotEmpty).toList();
  void addStyle(String name, String how) => _edit('mystyles', (l) => l.add({'id': 'my${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}', 'name': name, 'how': how}));
  void removeStyle(String id) => _edit('mystyles', (l) => l.removeWhere((x) => x is Map && x['id'] == id));

  /// What the person wrote about how they like to sound.
  String get me => _s('me', '');

  /// Their own fixes to Gemini's wording, newest first.
  List<(String, String)> get examples => _list('examples').map((m) => ('${m['from'] ?? ''}', '${m['to'] ?? ''}')).where((e) => e.$1.isNotEmpty && e.$2.isNotEmpty).toList();
  void learn(String from, String to) => _edit('examples', (l) {
        l.insert(0, {'from': from, 'to': to});
        if (l.length > 6) l.removeRange(6, l.length);
      });

  /// Names from their contacts.
  List<String> get people => (_m['people'] is List ? _m['people'] as List : const []).whereType<String>().toList();

  /// A message they are answering, kept for twenty minutes.
  String get reply {
    final at = _m['replyAt'];
    return at is num && DateTime.now().millisecondsSinceEpoch - at < 20 * 60000 ? _s('reply', '') : '';
  }
  void setReply(String t) => change((m) {
        m['reply'] = t;
        m['replyAt'] = DateTime.now().millisecondsSinceEpoch;
      });

  /// Everything except the Gemini key and recordings.
  String backup() {
    load();
    final m = Map<String, dynamic>.of(_m)..remove('key')..remove('reply')..remove('replyAt');
    m['history'] = [for (final e in history) if (e.failed.isEmpty) (e..wav = '').toJson()];
    return const JsonEncoder.withIndent(' ').convert({'app': 'cadence-android', 'version': 1, ...m});
  }

  /// Replaces what is here with a backup, keeping this phone's Gemini key.
  void restore(String text) {
    final x = jsonDecode(text);
    if (x is! Map<String, dynamic> || x['app'] != 'cadence-android') throw const FormatException('Not a Cadence backup');
    final keep = key;
    change((m) {
      m..clear()..addAll(x)..remove('app')..remove('version');
      if (keep.isNotEmpty) m['key'] = keep;
    });
  }

  List<Entry> get history => _list('history').map(Entry.from).toList();
  List<Word> get words => _list('words').map((m) => Word('${m['term'] ?? ''}', '${m['heard'] ?? ''}')).toList();
  List<Snippet> get snippets => _list('snippets').map((m) => Snippet('${m['cue'] ?? ''}', '${m['text'] ?? ''}')).toList();

  void _edit(String k, void Function(List<dynamic> l) fn) => change((m) {
        final l = m[k] is List ? List<dynamic>.of(m[k] as List) : <dynamic>[];
        fn(l);
        m[k] = l;
      });

  void put(Entry e) => _edit('history', (l) {
        final i = l.indexWhere((x) => x is Map && x['id'] == e.id);
        i < 0 ? l.insert(0, e.toJson()) : l[i] = e.toJson();
        if (l.length > 1000) l.removeRange(1000, l.length);
      });
  void remove(Entry e) {
    drop(e.wav);
    _edit('history', (l) => l.removeWhere((x) => x is Map && x['id'] == e.id));
  }
  void addWord(Word w) => _edit('words', (l) => l.insert(0, {'term': w.term, 'heard': w.heard}));
  void removeWord(int i) => _edit('words', (l) => l.removeAt(i));
  void addSnippet(Snippet s) => _edit('snippets', (l) => l.insert(0, {'cue': s.cue, 'text': s.text}));
  void removeSnippet(int i) => _edit('snippets', (l) => l.removeAt(i));

  void drop(String wav) {
    if (wav.isEmpty) return;
    try {
      File(wav).deleteSync();
    } on FileSystemException {
      // Already gone.
    }
  }

  void wipe() {
    for (final p in ['$dir/clips', '$dir/cadence.json']) {
      try {
        FileSystemEntity.isDirectorySync(p) ? Directory(p).deleteSync(recursive: true) : File(p).deleteSync();
      } on FileSystemException {
        // Nothing there.
      }
    }
    _m = {};
  }
}
