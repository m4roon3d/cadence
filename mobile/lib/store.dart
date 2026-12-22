// Everything is kept in one file in the app's private folder. The bubble and the app both use it,
// so it is read afresh before each change instead of being held in memory.
import 'dart:convert';
import 'dart:io';

import 'cleanup.dart';

class Entry {
  Entry({required this.id, required this.at, this.place = 'message', this.app = '', this.raw = '', this.text = '', this.secs = 0, this.wav = '', this.failed = '', List<String>? tags}) : tags = tags ?? hashtags(text);
  factory Entry.from(Map<String, dynamic> m) => Entry(id: '${m['id']}', at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0), place: '${m['place'] ?? 'message'}', app: '${m['app'] ?? ''}', raw: '${m['raw'] ?? ''}', text: '${m['text'] ?? ''}', secs: (m['secs'] as num?)?.toDouble() ?? 0, wav: '${m['wav'] ?? ''}', failed: '${m['failed'] ?? ''}', tags: m['tags'] is List ? (m['tags'] as List).map((x) => '$x').toList() : null);
  final String id, place, app, raw;
  final DateTime at;
  final double secs;
  String text, wav, failed;
  List<String> tags;
  int get words => text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;
  Map<String, dynamic> toJson() => {'id': id, 'at': at.millisecondsSinceEpoch, 'place': place, 'app': app, 'raw': raw, 'text': text, 'secs': secs, 'wav': wav, 'failed': failed, 'tags': tags};
}

/// Tags written into the text, like #work, without the hash.
List<String> hashtags(String text) => {for (final m in RegExp(r'(?:^|\s)#([\p{L}\p{N}_-]{2,30})', unicode: true).allMatches(text)) m[1]!.toLowerCase()}.toList();

class Todo {
  Todo({required this.id, required this.title, this.due, this.timed = false, this.done = false, this.from = '', this.kind = 'task', this.who = ''});
  factory Todo.from(Map<String, dynamic> m) => Todo(id: '${m['id']}', title: '${m['title'] ?? ''}', due: m['due'] is num ? DateTime.fromMillisecondsSinceEpoch((m['due'] as num).toInt()) : null, timed: m['timed'] == true, done: m['done'] == true, from: '${m['from'] ?? ''}', kind: '${m['kind'] ?? 'task'}', who: '${m['who'] ?? ''}');
  final String id, from, kind, who;
  String title;
  DateTime? due;
  bool timed, done;
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'due': due?.millisecondsSinceEpoch, 'timed': timed, 'done': done, 'from': from, 'kind': kind, 'who': who};
}

class Line {
  const Line(this.who, this.at, this.text);
  final String who, at, text;
}

typedef Person = ({String name, String email});
typedef Task = ({String text, String who});

class Meeting {
  Meeting({required this.id, required this.at, this.title = '', this.secs = 0, this.audio = '', this.status = 'recording', this.note = '', this.lines = const [], this.points = const [], this.decisions = const [], this.actions = const [], this.kind = 'meeting', this.mime = 'audio/aac', this.people = const [], this.minutes});
  factory Meeting.from(Map<String, dynamic> m) {
    List<String> strs(Object? x) => x is List ? x.map((e) => '$e').toList() : [];
    List<Map> maps(Object? x) => x is List ? x.whereType<Map>().toList() : [];
    return Meeting(
      id: '${m['id']}', at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0), title: '${m['title'] ?? ''}', secs: (m['secs'] as num?)?.toDouble() ?? 0, audio: '${m['audio'] ?? ''}', status: '${m['status'] ?? 'recorded'}', note: '${m['note'] ?? ''}',
      lines: [for (final l in maps(m['lines'])) Line('${l['who'] ?? ''}', '${l['at'] ?? ''}', '${l['text'] ?? ''}')],
      points: strs(m['points']), decisions: strs(m['decisions']), actions: [for (final a in maps(m['actions'])) (text: '${a['text'] ?? ''}', who: '${a['who'] ?? ''}')],
      kind: '${m['kind'] ?? 'meeting'}', mime: '${m['mime'] ?? 'audio/aac'}',
      people: [for (final p in maps(m['people'])) (name: '${p['name'] ?? ''}', email: '${p['email'] ?? ''}')],
      minutes: m['minutes'] is Map ? Minutes.from(Map<String, dynamic>.from(m['minutes'] as Map)) : null,
    );
  }
  final String id;
  final DateTime at;
  String title, audio, status, note, kind, mime;
  double secs;
  List<Line> lines;
  List<String> points, decisions;
  List<Task> actions;
  /// Who was invited, from the calendar.
  List<Person> people;
  Minutes? minutes;
  bool get voice => kind == 'voice';
  String get name => title.isNotEmpty ? title : voice ? 'Voice note' : 'Meeting';
  List<String> get speakers => {for (final l in lines) if (l.who.isNotEmpty) l.who}.toList();
  Map<String, dynamic> toJson() => {
        'id': id, 'at': at.millisecondsSinceEpoch, 'title': title, 'secs': secs, 'audio': audio, 'status': status, 'note': note, 'kind': kind, 'mime': mime,
        'lines': [for (final l in lines) {'who': l.who, 'at': l.at, 'text': l.text}], 'points': points, 'decisions': decisions, 'actions': [for (final a in actions) {'text': a.text, 'who': a.who}],
        'people': [for (final p in people) {'name': p.name, 'email': p.email}], 'minutes': minutes?.toJson(),
      };

  /// Calls a speaker by their name everywhere in this meeting.
  void rename(String from, String to) {
    String swap(String t) => t == from ? to : t;
    lines = [for (final l in lines) Line(swap(l.who), l.at, l.text)];
    actions = [for (final a in actions) (text: a.text, who: swap(a.who))];
    final x = minutes;
    if (x != null) {
      x.attendees = [for (final a in x.attendees) swap(a)];
      x.actions = [for (final a in x.actions) (task: a.task, owner: swap(a.owner), due: a.due)];
    }
  }

  /// Plain text for copying or sharing.
  String get writeUp => [
        name,
        if (points.isNotEmpty) 'Summary\n${points.map((p) => '• $p').join('\n')}',
        if (decisions.isNotEmpty) 'Decisions\n${decisions.map((p) => '• $p').join('\n')}',
        if (actions.isNotEmpty) 'Action items\n${actions.map((a) => '• ${a.text}${a.who.isEmpty ? '' : ' (${a.who})'}').join('\n')}',
        if (lines.isNotEmpty) 'Transcript\n${lines.map((l) => '${l.who.isEmpty ? '' : '${l.who}: '}${l.text}').join('\n')}',
      ].join('\n\n');
}

typedef Topic = ({String topic, List<String> notes});
typedef Owned = ({String task, String owner, String due});

/// Formal minutes of a meeting.
class Minutes {
  Minutes({this.attendees = const [], this.purpose = '', this.topics = const [], this.decisions = const [], this.actions = const [], this.next = ''});
  factory Minutes.from(Map<String, dynamic> m) {
    List<String> strs(Object? x) => x is List ? x.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList() : [];
    List<Map> maps(Object? x) => x is List ? x.whereType<Map>().toList() : [];
    return Minutes(
      attendees: strs(m['attendees']), purpose: '${m['purpose'] ?? ''}'.trim(),
      topics: [for (final t in maps(m['topics'])) if ('${t['topic'] ?? ''}'.trim().isNotEmpty) (topic: '${t['topic']}'.trim(), notes: strs(t['notes']))],
      decisions: strs(m['decisions']),
      actions: [for (final a in maps(m['actions'])) if ('${a['task'] ?? ''}'.trim().isNotEmpty) (task: '${a['task']}'.trim(), owner: '${a['owner'] ?? ''}'.trim(), due: '${a['due'] ?? ''}'.trim())],
      next: '${m['next'] ?? ''}'.trim(),
    );
  }
  List<String> attendees, decisions;
  String purpose, next;
  List<Topic> topics;
  List<Owned> actions;
  Map<String, dynamic> toJson() => {
        'attendees': attendees, 'purpose': purpose, 'topics': [for (final t in topics) {'topic': t.topic, 'notes': t.notes}], 'decisions': decisions,
        'actions': [for (final a in actions) {'task': a.task, 'owner': a.owner, 'due': a.due}], 'next': next,
      };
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

  /// A saved value as it is, for settings other apps of Cadence keep here.
  Object? raw(String k) => _m[k];
  String _s(String k, String d) => _m[k] is String ? _m[k] as String : d;
  bool _b(String k, bool d) => _m[k] is bool ? _m[k] as bool : d;
  List<Map<String, dynamic>> _list(String k) => (_m[k] is List ? _m[k] as List : const []).whereType<Map<String, dynamic>>().toList();

  /// Offline mode: nothing leaves the phone. Speech is heard on the phone and Gemini is not used.
  bool get offline => _m['offline'] == true;
  String get engine => offline ? 'device' : _s('engine', 'live');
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

  /// When the morning brief comes, like "8:30". Empty when it is off.
  String get brief => _s('brief', '');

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
    m['meetings'] = [for (final x in meetings) if (x.status == 'done') (x..audio = '').toJson()];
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

  List<Todo> get todos => _list('todos').map(Todo.from).toList();
  void putTodo(Todo t) => _edit('todos', (l) {
        final i = l.indexWhere((x) => x is Map && x['id'] == t.id);
        i < 0 ? l.insert(0, t.toJson()) : l[i] = t.toJson();
      });
  void removeTodo(String id) => _edit('todos', (l) => l.removeWhere((x) => x is Map && x['id'] == id));

  List<Meeting> get meetings => _list('meetings').map(Meeting.from).toList();
  Meeting? meeting(String id) => meetings.where((m) => m.id == id).firstOrNull;
  void putMeeting(Meeting m) => _edit('meetings', (l) {
        final i = l.indexWhere((x) => x is Map && x['id'] == m.id);
        i < 0 ? l.insert(0, m.toJson()) : l[i] = m.toJson();
      });
  void removeMeeting(Meeting m) {
    drop(m.audio);
    drop('${m.audio}.done');
    _edit('meetings', (l) => l.removeWhere((x) => x is Map && x['id'] == m.id));
  }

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
    for (final p in ['$dir/clips', '$dir/meetings', '$dir/cadence.json']) {
      try {
        FileSystemEntity.isDirectorySync(p) ? Directory(p).deleteSync(recursive: true) : File(p).deleteSync();
      } on FileSystemException {
        // Nothing there.
      }
    }
    _m = {};
  }
}
