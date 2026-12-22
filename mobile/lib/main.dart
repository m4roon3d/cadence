import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'brain.dart';
import 'cleanup.dart';
import 'journal.dart';
import 'look.dart';
import 'meetings.dart';
import 'phone.dart';
import 'record.dart';
import 'settings.dart';
import 'todo_pane.dart';
import 'todos.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(CadenceApp(Store(await Phone.it.dir()).load()));
}

/// Runs behind the bubble and the voice keyboard, with no screen of its own.
@pragma('vm:entry-point')
void brainMain() {
  WidgetsFlutterBinding.ensureInitialized();
  const c = MethodChannel('cadence/brain');
  c.setMethodCallHandler((call) => answer(call.method, call.arguments as Map));
  c.invokeMethod('ready');
}

class CadenceApp extends StatefulWidget {
  const CadenceApp(this.store, {super.key});
  final Store store;
  @override
  State<CadenceApp> createState() => _CadenceAppState();
}

class _CadenceAppState extends State<CadenceApp> {
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Cadence', debugShowCheckedModeBanner: false, theme: themeFor(Brightness.light), darkTheme: themeFor(Brightness.dark),
        themeMode: switch (widget.store.theme) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
        home: Home(widget.store, () => setState(() {})),
      );
}

class Home extends StatefulWidget {
  const Home(this.store, this.changed, {super.key});
  final Store store;
  final VoidCallback changed;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  Map<String, bool> status = {};
  bool snips = false, busy = false, meetNow = false;
  String find = '', tag = '';
  final term = TextEditingController(), heard = TextEditingController(), cue = TextEditingController(), body = TextEditingController(), trial = TextEditingController();
  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Phone.it.onIntent = arrived;
    hearLocally = (s, path) => Phone.it.hearFile(path, s.lang);
    Phone.it.launch().then((m) { if (m != null) arrived(m); });
    refresh();
  }

  /// Text shared from a chat becomes something to reply to. The tile and shortcut start talking.
  void arrived(Map m) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final t = '${m['text'] ?? ''}'.trim();
        if (t.isNotEmpty) {
          s.setReply(t.length > 6000 ? t.substring(0, 6000) : t);
          setState(() => tab = 0);
          say(context, 'Got it. Talk now, or use the Cadence keyboard in the chat, and your reply will answer it.');
        }
        if (m['talk'] == true) talk();
        if (m['importing'] == true) say(context, 'Bringing in the recording…');
        if (m['imported'] is Map) imported(m['imported'] as Map);
        final to = {'meetings': 1, 'todos': 2}[m['tab']];
        if (to != null) setState(() { tab = to; meetNow = m['start'] == true; });
      });
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); for (final c in [term, heard, cue, body, trial]) { c.dispose(); } super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) refresh(); }

  Future<void> refresh() async {
    s.load();
    status = await Phone.it.status();
    if (mounted) setState(() {});
    await settleMeetings(s, changed: () { if (mounted) setState(() => s.load()); });
  }

  /// A voice note or recording shared from another app.
  Future<void> imported(Map a) async {
    if (s.key.isEmpty && !s.offline) { say(context, 'Add your Gemini key in Settings so Cadence can write up recordings.'); return; }
    final m = await bringIn(s, a, changed: () { if (mounted) setState(() => s.load()); });
    if (!mounted) return;
    if (m == null) { say(context, 'That recording couldn’t be read.'); return; }
    setState(() => tab = 1);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MeetingScreen(s, m.id)));
    if (mounted) setState(() {});
  }

  bool talking = false;
  Future<void> talk({bool journal = false}) async {
    if (talking) return;
    talking = true;
    try {
      await _talk(journal: journal);
    } finally {
      talking = false;
    }
  }

  Future<void> _talk({bool journal = false}) async {
    if (!(status['mic'] ?? false) && !await Phone.it.askMic()) {
      if (mounted) say(context, 'Cadence needs the microphone. Turn it on under Permissions.');
      await Phone.it.openApp();
      return;
    }
    if (!mounted) return;
    if (s.engine == 'gemini' && s.key.isEmpty) { say(context, 'Add your Gemini key first.'); settings(); return; }
    final f = await Navigator.of(context).push<Finished>(PageRouteBuilder(transitionDuration: const Duration(milliseconds: 220), pageBuilder: (_, _, _) => RecordScreen(s), transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child)));
    await refresh();
    if (f == null || !mounted) return;
    if (journal) {
      final e = f.entry;
      if (e != null) s.put(e..tags = {...e.tags, 'journal'}.toList());
      if (mounted) { say(context, e == null ? 'Turn on “Keep history” in Settings to keep a journal.' : 'Saved to your journal.'); setState(() {}); }
      return;
    }
    // "Remind me to call Priya at 6" becomes a reminder instead of text to paste.
    final todo = f.text.isEmpty ? null : spot(f.text);
    if (todo != null && mounted) {
      await addTodo(s, todo);
      if (!mounted) return;
      final when = todo.due == null ? '' : ', ${whenText(todo.due!, todo.timed).toLowerCase()}';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('${todo.kind == 'event' ? 'Added to your to-dos' : todo.due == null ? 'Added to your to-dos' : 'Reminder set'}: ${todo.title}$when'),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          action: todo.kind == 'event'
              ? SnackBarAction(label: 'Calendar', onPressed: () => Phone.it.calendar(todo.title, todo.due, todo.timed, todo.from))
              : SnackBarAction(label: 'Undo', onPressed: () async { await dropTodo(s, todo); if (mounted) setState(() {}); }),
        ));
      setState(() {});
      return;
    }
    if (f.text.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: f.text));
      if (s.reply.isNotEmpty) s.set('reply', '');
    }
    if (!mounted) return;
    say(context, f.note.isNotEmpty ? f.note : 'Copied. Paste it anywhere.');
    if (f.text.isNotEmpty) open(f.entry!);
  }

  /// Words this week, time saved and the streak, side by side.
  Widget statsRow(Look l) {
    final x = stats(s.history);
    Widget one(String big, String small) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(big, style: title(26)), Text(small, style: type(14, color: l.dim))]));
    return Semantics(
      container: true,
      label: '${x.words} words this week, ${x.saved} minutes saved, ${x.streak} day streak',
      child: ExcludeSemantics(child: Row(children: [
        one('${x.words}', 'words this week'),
        one(x.saved < 60 ? '${x.saved} min' : '${(x.saved / 60).toStringAsFixed(1)} h', 'saved over typing'),
        one('${x.streak}', x.streak == 1 ? 'day in a row' : 'days in a row'),
      ])),
    );
  }

  Widget journalCard(Look l) {
    final done = journaledToday(s), week = journalEntries(s).length;
    return Container(
      margin: const EdgeInsets.only(top: 18), padding: const EdgeInsets.fromLTRB(18, 16, 18, 16), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Journal', style: type(15, w: 600, color: l.dim)),
        const SizedBox(height: 4),
        Text(done ? 'You’ve written today’s entry.' : promptFor(DateTime.now()), style: type(19, w: 600)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill(done ? 'Add more' : 'Talk about it', () => talk(journal: true), icon: Icons.mic_none_rounded, solid: !done),
          if (week > 0) Pill('Read my journal', () => setState(() => tag = 'journal')),
          if (week >= 2 && s.key.isNotEmpty) Pill('Look back at my week', () async {
            final text = weekInReview(s);
            await showModalBottomSheet<void>(context: context, isScrollControlled: true, backgroundColor: l.raise, showDragHandle: true, builder: (_) => Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 30),
                  child: FutureBuilder<String>(future: text, builder: (_, r) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Your week', style: title(24)), const SizedBox(height: 12),
                        if (r.hasData) Text(r.data!, style: type(17)) else if (r.hasError) Text(r.error is AiError ? (r.error as AiError).message : 'Something went wrong. Try again.') else const LinearProgressIndicator(),
                      ])),
                ));
          }),
        ]),
      ]),
    );
  }

  void settings() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(s, status, () { widget.changed(); setState(() {}); }))).then((_) => refresh());

  Future<void> open(Entry e) async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: Look.of(context).bg, showDragHandle: true, builder: (_) => EntrySheet(s, e));
    await refresh();
  }

  Future<void> retry(Entry e) async {
    if (s.key.isEmpty) { say(context, 'Add your Gemini key first.'); settings(); return; }
    setState(() => busy = true);
    final f = await finish(s, wav: e.wav, secs: e.secs, app: e.app, place: e.place, id: e.id);
    busy = false;
    await refresh();
    if (mounted) say(context, f.text.isEmpty ? f.note : 'Written down.');
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (l.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: l.raise),
      child: Scaffold(
        body: SafeArea(bottom: false, child: ListView(
          key: PageStorageKey(tab), padding: const EdgeInsets.fromLTRB(20, 8, 12, 140),
          children: [
            Row(children: [
              Myna(size: 34, body: l.text, hole: l.bg, pupil: ink), const SizedBox(width: 9),
              Expanded(child: Text('Cadence', style: type(22, w: 700, wide: 116, height: 1.2))),
              IconButton(tooltip: 'Settings', onPressed: settings, icon: const Icon(Icons.settings_outlined)),
            ]),
            Padding(padding: const EdgeInsets.only(right: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: switch (tab) {
              1 => [MeetingsPane(s, key: ValueKey(meetNow), start: meetNow, settings: settings, calendar: status['calendar'] ?? true)],
              2 => [TodosPane(s, status)],
              3 => wordsTab(l),
              _ => dictate(l),
            })),
          ],
        )),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: Semantics(
          button: true, label: 'Start dictating',
          child: SizedBox.square(dimension: 78, child: FloatingActionButton(onPressed: talk, backgroundColor: marigold, foregroundColor: ink, elevation: 3, shape: const CircleBorder(), child: const Icon(Icons.mic_none_rounded, size: 36))),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(color: l.raise, border: Border(top: BorderSide(color: l.line))),
          child: SafeArea(child: SizedBox(height: 64, child: Row(children: [navItem(0, 'Dictate', Icons.graphic_eq_rounded, l), navItem(1, 'Meetings', Icons.groups_outlined, l), const SizedBox(width: 88), navItem(2, 'To-dos', Icons.task_alt_rounded, l), navItem(3, 'Words', Icons.menu_book_rounded, l)]))),
        ),
      ),
    );
  }

  Widget navItem(int i, String name, IconData icon, Look l) => Expanded(
        child: Semantics(
          selected: tab == i, button: true,
          child: InkResponse(onTap: () => setState(() { tab = i; meetNow = false; }), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, color: tab == i ? l.text : l.dim), Text(name, maxLines: 1, style: type(13, w: tab == i ? 650 : 520, color: tab == i ? l.text : l.dim, height: 1.3))])),
        ),
      );

  // ---- Dictate ----
  List<Widget> dictate(Look l) {
    final all = s.history, tags = {for (final e in all) ...e.tags}.toList()..sort();
    final list = all.where((e) => (tag.isEmpty || e.tags.contains(tag)) && (find.isEmpty || '${e.text} ${e.raw} ${e.tags.map((t) => '#$t').join(' ')}'.toLowerCase().contains(find.toLowerCase()))).toList();
    final ready = (status['mic'] ?? true) && ((status['keyboard'] ?? true) || (status['bubble'] ?? true));
    String? day;
    return [
      const SizedBox(height: 8),
      Choice(places, s.place, (v) => setState(() => s.set('place', v))),
      if (s.reply.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 14), padding: const EdgeInsets.fromLTRB(16, 12, 4, 12), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Replying to', style: type(14, w: 600, color: l.dim)), Text(s.reply, maxLines: 3, overflow: TextOverflow.ellipsis)])),
            IconButton(tooltip: 'Stop replying', onPressed: () => setState(() => s.set('reply', '')), icon: const Icon(Icons.close_rounded)),
          ]),
        ),
      if (!ready) setup(l),
      if (all.isEmpty) ...[
        const SizedBox(height: 34),
        Text('Tap the microphone and talk.', style: title(33)), const SizedBox(height: 12),
        Text('Cadence drops the ums, follows your corrections and hands back clean writing.', style: type(18, color: l.dim)),
      ],
      if (ready) ...[
        const SizedBox(height: 22),
        TextField(controller: trial, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'Try it here')),
        const SizedBox(height: 6),
        Text((status['keyboard'] ?? false) ? 'While you’re typing in any app, tap the small keyboard button at the bottom corner of the screen and pick Cadence. On Gboard you can also hold the space bar.' : 'The bubble sits above your keyboard in every app. Tap it to talk and tap again to finish.', style: type(15, color: l.dim)),
        if (s.key.isEmpty) ...[const SizedBox(height: 14), Container(padding: const EdgeInsets.fromLTRB(18, 14, 18, 16), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(18)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Grammar and tone are off. Cadence needs your Gemini key to fix your English or make it friendly or professional.'), const SizedBox(height: 10), Pill('Add my key', settings, icon: Icons.key_rounded)]))],
      ],
      if (all.isNotEmpty) ...[
        const SizedBox(height: 22),
        statsRow(l),
        journalCard(l),
        if (all.length > 6) Padding(padding: const EdgeInsets.only(top: 14), child: TextField(onChanged: (v) => setState(() => find = v), decoration: const InputDecoration(hintText: 'Search what you’ve said', prefixIcon: Icon(Icons.search_rounded)))),
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              for (final t in ['', ...tags]) Padding(padding: const EdgeInsets.only(right: 8), child: Pill(t.isEmpty ? 'All' : '#$t', () => setState(() => tag = t), solid: tag == t)),
            ])),
          ),
      ],
      for (final e in list.take(200)) ...[
        if (day != (day = dayName(e.at))) Padding(padding: const EdgeInsets.only(top: 24, bottom: 4), child: Text(day, style: type(15, w: 550, color: l.dim))),
        e.failed.isEmpty ? row(e, l) : lost(e, l),
      ],
      if (list.isEmpty && (find.isNotEmpty || tag.isNotEmpty)) Padding(padding: const EdgeInsets.only(top: 20), child: Text(find.isEmpty ? 'Nothing tagged #$tag.' : 'Nothing matches “$find”.', style: type(17, color: l.dim))),
    ];
  }

  Widget row(Entry e, Look l) => Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: InkWell(onTap: () => open(e), child: Padding(padding: const EdgeInsets.symmetric(vertical: 13), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.text, maxLines: 3, overflow: TextOverflow.ellipsis), const SizedBox(height: 4), Text('${TimeOfDay.fromDateTime(e.at).format(context)}, ${places[e.place]?.toLowerCase() ?? ''}${e.tags.map((t) => '  #$t').join()}', style: type(14, color: l.dim))])))),
          IconButton(tooltip: 'Copy', icon: Icon(Icons.copy_rounded, size: 21, color: l.dim), onPressed: () { Clipboard.setData(ClipboardData(text: e.text)); say(context, 'Copied.'); }),
        ]),
      );

  Widget lost(Entry e, Look l) => Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))), padding: const EdgeInsets.symmetric(vertical: 13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('This one wasn’t written down.'), Text(e.failed, style: type(15, color: l.dim)), const SizedBox(height: 10),
          Wrap(spacing: 8, children: [Pill(busy ? 'Working' : 'Try again', busy ? null : () => retry(e), icon: Icons.refresh_rounded), Pill('Delete', () { setState(() => s.remove(e)); })]),
        ]),
      );

  // ---- Setting up ----
  Widget setup(Look l) {
    final mic = status['mic'] ?? false;
    return Container(
      margin: const EdgeInsets.only(top: 18), padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(mic ? 'Talk in any app' : 'Let Cadence hear you', style: title(23)), const SizedBox(height: 8),
        if (!mic) ...[
          const Text('The microphone is on only while you’re recording. The screen or the bubble always shows it.'), const SizedBox(height: 14),
          Pill('Allow microphone', () async { if (!await Phone.it.askMic()) await Phone.it.openApp(); await refresh(); }, icon: Icons.mic_none_rounded, solid: true),
        ] else ...[
          const Text('Cadence is also a voice keyboard. Switch to it in WhatsApp, Gmail or anywhere else, say it, check the preview, and it goes in. Then your usual keyboard comes back.'), const SizedBox(height: 14),
          Pill('Turn on the voice keyboard', Phone.it.openKeyboards, solid: true, icon: Icons.keyboard_voice_rounded), const SizedBox(height: 12),
          Text('Android warns that any new keyboard can see what you type. Cadence has no letter keys, so your normal typing stays with your usual keyboard. It reads a text box only when you tap Rewrite.', style: type(15, color: l.dim)),
        ],
      ]),
    );
  }

  // ---- Words ----
  List<Widget> wordsTab(Look l) {
    final w = s.words, n = s.snippets;
    Widget line(String a, String b, VoidCallback gone) => Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))), padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a), if (b.isNotEmpty) Text(b, maxLines: 2, overflow: TextOverflow.ellipsis, style: type(15, color: l.dim))])), IconButton(tooltip: 'Remove $a', onPressed: () => setState(gone), icon: Icon(Icons.close_rounded, color: l.dim))]),
        );
    return [
      const SizedBox(height: 14), Text('Words', style: title(33)), const SizedBox(height: 14),
      Choice(const {'words': 'Spellings', 'snips': 'Snippets'}, snips ? 'snips' : 'words', (v) => setState(() => snips = v == 'snips')), const SizedBox(height: 16),
      if (!snips) ...[
        TextField(controller: term, decoration: const InputDecoration(labelText: 'Write it like this', hintText: 'Supabase')), const SizedBox(height: 10),
        TextField(controller: heard, decoration: const InputDecoration(labelText: 'When Cadence hears (optional)', hintText: 'super base')), const SizedBox(height: 10),
        Pill('Add word', () { if (term.text.trim().isEmpty) return; setState(() => s.addWord(Word(term.text.trim(), heard.text.trim()))); term.clear(); heard.clear(); }, solid: true), const SizedBox(height: 16),
        if (w.isEmpty) Text('Add names, products and jargon Cadence should spell your way.', style: type(17, color: l.dim)),
        for (var i = 0; i < w.length; i++) line(w[i].term, w[i].heard.isEmpty ? '' : 'heard as “${w[i].heard}”', () => s.removeWord(i)),
      ] else ...[
        TextField(controller: cue, decoration: const InputDecoration(labelText: 'When you say', hintText: 'my calendar link')), const SizedBox(height: 10),
        TextField(controller: body, minLines: 2, maxLines: 6, decoration: const InputDecoration(labelText: 'Write this', hintText: 'https://cal.com/you/30min')), const SizedBox(height: 10),
        Pill('Add snippet', () { if (cue.text.trim().isEmpty || body.text.trim().isEmpty) return; setState(() => s.addSnippet(Snippet(cue.text.trim(), body.text))); cue.clear(); body.clear(); }, solid: true), const SizedBox(height: 16),
        if (n.isEmpty) Text('Links, addresses, sign-offs: anything you type often. Say the cue and the full text appears.', style: type(17, color: l.dim)),
        for (var i = 0; i < n.length; i++) line('“${n[i].cue}”', n[i].text, () => s.removeSnippet(i)),
      ],
    ];
  }
}

String dayName(DateTime d) {
  final n = DateTime.now(), days = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inHours;
  if (days < 12) return 'Today';
  if (days < 36) return 'Yesterday';
  const m = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return '${d.day} ${m[d.month - 1]}${d.year == n.year ? '' : ' ${d.year}'}';
}

class EntrySheet extends StatefulWidget {
  const EntrySheet(this.store, this.entry, {super.key});
  final Store store;
  final Entry entry;
  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late final edit = TextEditingController(text: widget.entry.text);
  bool working = false, gone = false;
  late String lastAi = widget.entry.text;
  late List<String> tags = [...widget.entry.tags];
  final newTag = TextEditingController();

  @override
  void dispose() {
    // Their own fix to Gemini's wording, kept so later rewrites sound more like them.
    final mine = edit.text.trim(), ai = lastAi.trim();
    if (!gone && widget.store.key.isNotEmpty && widget.entry.raw.isNotEmpty && mine.isNotEmpty && mine != ai && ai != widget.entry.raw.trim() && mine.length < 800 && ai.length < 800) widget.store.learn(ai, mine);
    // Names and terms they corrected go in the dictionary, so they come out right next time.
    if (!gone && mine.isNotEmpty && mine != ai && mine.length < 2000) {
      for (final w in wordsLearned(ai, mine)) {
        if (!widget.store.words.any((x) => x.term == w.term)) widget.store.addWord(w);
      }
    }
    final moreTags = {...tags, ...hashtags(edit.text)}.toList();
    final tagsChanged = moreTags.length != widget.entry.tags.length || moreTags.any((t) => !widget.entry.tags.contains(t));
    if (!gone && widget.store.save && edit.text.trim().isNotEmpty && (edit.text != widget.entry.text || tagsChanged)) widget.store.put(widget.entry..text = edit.text..tags = moreTags);
    edit.dispose();
    newTag.dispose();
    super.dispose();
  }

  Future<void> restyle(String style) => ask(() => compose(widget.store, edit.text, place: widget.entry.place, style: style));
  Future<void> change(String how) => ask(() => rewrite(widget.store, edit.text, how));

  Future<void> ask(Future<String> Function() fn) async {
    setState(() => working = true);
    try {
      final t = await fn();
      if (mounted) {
        edit.text = t;
        lastAi = t;
      }
    } on AiError catch (e) {
      if (mounted) say(context, e.message);
    }
    if (mounted) setState(() => working = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), e = widget.entry;
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: edit, maxLines: null, style: type(21, height: 1.45), decoration: const InputDecoration(filled: false, contentPadding: EdgeInsets.zero, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none)),
          const SizedBox(height: 18),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill('Copy', () { Clipboard.setData(ClipboardData(text: edit.text)); Navigator.pop(context); say(context, 'Copied. Paste it anywhere.'); }, icon: Icons.copy_rounded, solid: true),
            Pill('Share', () => Phone.it.share(edit.text), icon: Icons.share_outlined),
            Pill('Delete', () { gone = true; widget.store.remove(e); Navigator.pop(context); }, color: l.bad),
          ]),
          const SizedBox(height: 20), Text('Tags', style: type(15, w: 550, color: l.dim)), const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final t in tags) Pill('#$t', () => setState(() => tags.remove(t)), icon: Icons.close_rounded),
            SizedBox(width: 150, child: TextField(controller: newTag, textInputAction: TextInputAction.done, decoration: const InputDecoration(hintText: 'Add a tag', isDense: true), onSubmitted: (v) {
              final t = v.trim().replaceAll('#', '').replaceAll(RegExp(r'\s+'), '-').toLowerCase();
              if (t.isNotEmpty && !tags.contains(t)) setState(() => tags.add(t));
              newTag.clear();
            })),
          ]),
          if (widget.store.key.isNotEmpty) ...[
            const SizedBox(height: 20), Text(working ? 'Asking Gemini' : 'Change it with Gemini', style: type(15, w: 550, color: l.dim)), const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final st in widget.store.allStyles.entries.where((x) => x.key != 'said')) Pill(st.value, working ? null : () => restyle(st.key)), for (final o in const {'Shorter': 'Make it about half as long without losing any fact.', 'Bullets': 'Turn it into a short bulleted list.', 'In Kannada': 'Translate it into natural, everyday Kannada in Kannada script.', 'In Hindi': 'Translate it into natural, everyday Hindi in Devanagari script.'}.entries) Pill(o.key, working ? null : () => change(o.value))]),
          ],
          if (e.raw.isNotEmpty && e.raw != e.text) ...[const SizedBox(height: 22), Text('What you said', style: type(15, w: 550, color: l.dim)), const SizedBox(height: 4), Text(e.raw, style: type(16, color: l.dim))],
        ]),
      ),
    );
  }
}
