import 'package:material_ui/material_ui.dart';

import 'brain.dart';
import 'look.dart';
import 'phone.dart';
import 'store.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.store, this.status, this.changed, {super.key});
  final Store store;
  final Map<String, bool> status;
  final VoidCallback changed;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final key = TextEditingController(), styleName = TextEditingController(), styleHow = TextEditingController();
  late final me = TextEditingController(text: widget.store.me);
  List<String> models = [];
  bool checking = false;
  Store get s => widget.store;

  void set(String k, Object v) { setState(() => s.set(k, v)); widget.changed(); }

  @override
  void dispose() {
    for (final c in [key, styleName, styleHow, me]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> saveKey() async {
    final k = key.text.trim().isEmpty ? s.key : key.text.trim();
    if (k.isEmpty) return;
    setState(() => checking = true);
    var note = 'Gemini is ready.';
    try {
      models = await geminiModels(k);
      s.set('key', k);
      if (models.isNotEmpty && !models.contains(s.model)) s.set('model', models.firstWhere((m) => m.contains('flash-lite'), orElse: () => models.first));
      key.clear();
    } on AiError catch (e) {
      note = e.message;
    }
    if (!mounted) return;
    setState(() => checking = false);
    say(context, note);
  }

  String offlineLang = '';

  @override
  void initState() {
    super.initState();
    if (widget.store.offline) checkOffline();
  }
  Future<void> checkOffline() async {
    final r = await Phone.it.offlineLanguage(widget.store.lang);
    if (mounted) setState(() => offlineLang = r);
  }

  Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 34, bottom: 10), child: Text(t, style: type(20, w: 650, height: 1.2)));

  Widget toggle(String k, String name, bool on, [String? about]) => MergeSemantics(
        child: InkWell(
          onTap: () => set(k, !on),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name), if (about != null) Text(about, style: type(15, color: Look.of(context).dim, height: 1.35))])),
              const SizedBox(width: 14),
              Switch(value: on, onChanged: (v) => set(k, v)),
            ]),
          ),
        ),
      );

  Widget pick(String label, String k, String value, Map<String, String> options) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: ValueKey('$k$value'), initialValue: value, isExpanded: true, decoration: InputDecoration(labelText: label), dropdownColor: Look.of(context).raise, borderRadius: BorderRadius.circular(14), style: type(17, color: Look.of(context).text),
          items: [for (final o in options.entries) DropdownMenuItem(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) { if (v != null) set(k, v); },
        ),
      );

  Widget way(String id, String name, String about, IconData icon, String where, {bool off = false}) {
    final l = Look.of(context), on = s.engine == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        selected: on, button: true, enabled: !off,
        child: Material(
          color: l.raise, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: on ? l.text : l.line, width: on ? 2.4 : 1.5)), clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: off ? null : () => set('engine', id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: on ? l.text : l.dim), const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: type(17, w: 620, height: 1.35)), Text(about, style: type(15, color: l.dim, height: 1.38)), const SizedBox(height: 6),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 17, color: l.text)), const SizedBox(width: 7), Expanded(child: Text(where, style: type(15, height: 1.35)))]),
                ])),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), device = widget.status['device'] ?? false;
    return Scaffold(
      appBar: AppBar(title: Text('Settings', style: title(24)), backgroundColor: l.bg, surfaceTintColor: Colors.transparent),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 60), children: [
        head('Offline mode'),
        MergeSemantics(child: SwitchListTile(
          contentPadding: EdgeInsets.zero, value: s.offline,
          title: const Text('Keep everything on this phone'),
          subtitle: Text(widget.status['offline'] == false ? 'This phone doesn’t offer on-device speech. It needs Android 13 or later.' : 'Speech is heard on the phone and Gemini isn’t used. Grammar fixes, styles, speaker names, summaries and minutes are off.', style: type(15, color: l.dim)),
          onChanged: widget.status['offline'] == false && !s.offline ? null : (on) { s.set('offline', on); setState(() {}); widget.changed(); if (on) checkOffline(); },
        )),
        if (s.offline)
          Container(
            margin: const EdgeInsets.only(top: 6), padding: const EdgeInsets.fromLTRB(16, 12, 16, 14), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(switch (offlineLang) {
                'ready' => '${languages[s.lang]} is on this phone, ready to use offline.',
                'download' => '${languages[s.lang]} needs a one-time download before it works offline.',
                'pending' => '${languages[s.lang]} is downloading. It works offline once it’s done.',
                'none' => '${languages[s.lang]} isn’t offered offline on this phone. Try English (India) or Hindi.',
                _ => 'Checking which languages work offline…',
              }),
              if (offlineLang == 'download') ...[const SizedBox(height: 10), Pill('Download ${languages[s.lang]}', () async { await Phone.it.offlineDownload(s.lang); await Future<void>.delayed(const Duration(seconds: 2)); checkOffline(); }, icon: Icons.download_rounded, solid: true)],
            ]),
          ),
        head('How Cadence hears you'),
        way('live', 'Phone speech', 'Words appear as you speak. Free, nothing to set up.', Icons.cloud_outlined, 'Your phone’s speech service hears the audio, usually Google'),
        way('device', 'On this phone', device ? 'Android’s own offline speech. Works with no connection. Languages vary by phone.' : 'This phone doesn’t offer offline speech. It needs Android 12 or later and a phone that supports it.', Icons.lock_outline_rounded, 'Audio never leaves this phone', off: !device),
        way('gemini', 'Gemini', 'Most accurate, especially when you mix languages. Words appear when you stop. Uses your own key.', Icons.key_rounded, 'Audio goes to Google under your key'),
        const SizedBox(height: 6),
        TextField(controller: key, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: 'Gemini key', hintText: s.key.isEmpty ? 'Paste your key' : 'Saved. Paste a new one to replace it')),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill(checking ? 'Checking' : 'Save and check', checking ? null : saveKey, solid: true),
          Pill('Get a key', () => Phone.it.openUrl('https://aistudio.google.com/apikey')),
          if (s.key.isNotEmpty) Pill('Remove', () { s.set('key', ''); if (s.engine == 'gemini') s.set('engine', 'live'); setState(() {}); widget.changed(); }, color: l.bad),
        ]),
        const SizedBox(height: 12),
        if (s.key.isNotEmpty) pick('Model', 'model', s.model, {for (final m in {s.model, ...models}) m: m}),
        Text('A key is separate from a Gemini Pro plan. Google has a free allowance, and may use what you send on it to improve its products. The key stays in this app and is sent only to Google.', style: type(15, color: l.dim)),
        head('Language'),
        pick('I mostly speak', 'lang', s.lang, languages),
        toggle('roman', 'Hindi and Kannada in Roman letters', s.roman, '“kal milte hain” instead of “कल मिलते हैं”'),
        head('How it should read'),
        if (s.key.isEmpty) ...[
          Text('Add a Gemini key above to fix grammar and change tone. Until then Cadence keeps your wording and applies these.', style: type(15, color: l.dim)), const SizedBox(height: 14),
          for (final p in places.entries) pick(p.value, 'tone.${p.key}', s.tone(p.key), tones),
        ] else ...[
          Text('Where Cadence starts for each kind of writing. The voice keyboard also remembers what you pick in each app. Your words go to Gemini, except with As I said it.', style: type(15, color: l.dim)), const SizedBox(height: 14),
          for (final p in places.entries) pick(p.value, 'style.${p.key}', s.style('', p.key), s.allStyles),
          const SizedBox(height: 6), Text('Your own styles', style: type(17, w: 620)), const SizedBox(height: 8),
          for (final m in s.myStyles)
            Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))),
              child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(m.name), Text(m.how, maxLines: 2, overflow: TextOverflow.ellipsis, style: type(15, color: l.dim))])), IconButton(tooltip: 'Remove ${m.name}', onPressed: () { s.removeStyle(m.id); setState(() {}); }, icon: Icon(Icons.close_rounded, color: l.dim))]),
            ),
          TextField(controller: styleName, decoration: const InputDecoration(labelText: 'Name', hintText: 'Client update')), const SizedBox(height: 8),
          TextField(controller: styleHow, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'How it should read', hintText: 'Short and polite. Start with the main point. No exclamation marks.')), const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: Pill('Add style', () { if (styleName.text.trim().isEmpty || styleHow.text.trim().isEmpty) return; s.addStyle(styleName.text.trim(), styleHow.text.trim()); styleName.clear(); styleHow.clear(); setState(() {}); say(context, 'Added. It’s on the keyboard now.'); })),
          const SizedBox(height: 18), Text('How I like to sound', style: type(17, w: 620)), const SizedBox(height: 8),
          TextField(controller: me, minLines: 2, maxLines: 5, onChanged: (v) => s.set('me', v.trim()), decoration: const InputDecoration(hintText: 'I keep messages short. I sign off with Cheers. I write Bengaluru, not Bangalore.')),
          const SizedBox(height: 8),
          Text(s.examples.isEmpty ? 'When you fix Gemini’s wording in Cadence, it learns from that too.' : 'Cadence has learned from ${s.examples.length} of your fixes.', style: type(15, color: l.dim)),
          if (s.examples.isNotEmpty) Align(alignment: Alignment.centerLeft, child: Pill('Forget them', () { s.set('examples', []); setState(() {}); })),
        ],
        head('Voice keyboard'),
        Align(alignment: Alignment.centerLeft, child: Pill((widget.status['keyboard'] ?? false) ? 'Keyboard settings' : 'Turn it on', Phone.it.openKeyboards, solid: !(widget.status['keyboard'] ?? false))),
        toggle('back', 'Go back to my keyboard after', s.back, 'Returns to your usual keyboard once the text is in'),
        Text('Hold the microphone to talk and let go to finish. Hold Put it in to send as well. In WhatsApp, that needs Enter is send, under Settings, Chats.', style: type(15, color: l.dim)),
        head('Names'),
        Text(s.people.isEmpty ? 'Cadence can read the names in your contacts, so it hears and spells them right. Only names are read. They stay on this phone, apart from going to your speech service as hints, and to Gemini when a name you say sounds like one.' : '${s.people.length} names from your contacts.', style: type(15, color: l.dim)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill(s.people.isEmpty ? 'Add names from my contacts' : 'Update from contacts', () async {
            final n = await Phone.it.contacts();
            if (!context.mounted) return;
            if (n == null) { say(context, 'Cadence needs permission to read contacts.'); return; }
            s.set('people', n);
            setState(() {});
            say(context, '${n.length} names added.');
          }, icon: Icons.contacts_outlined),
          if (s.people.isNotEmpty) Pill('Remove them', () { s.set('people', []); setState(() {}); }),
        ]),
        head('Morning brief'),
        MergeSemantics(child: SwitchListTile(
          contentPadding: EdgeInsets.zero, value: s.brief.isNotEmpty,
          title: const Text('A note each morning'),
          subtitle: Text(s.brief.isEmpty ? 'Today’s to-dos and open action items from your meetings' : 'Every day at ${_twelve(s.brief)}', style: type(15, color: l.dim)),
          onChanged: (on) async {
            if (on) {
              final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 8, minute: 0), helpText: 'When should it come?');
              if (t == null) return;
              await Phone.it.askNotify();
              s.set('brief', '${t.hour}:${t.minute}');
            } else {
              s.set('brief', '');
            }
            await Phone.it.brief();
            setState(() {});
          },
        )),
        head('Backup'),
        Text('Everything except your Gemini key and recordings, in one file you can keep in Drive or anywhere.', style: type(15, color: l.dim)), const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill('Back up to a file', () async {
            final d = DateTime.now(), ok = await Phone.it.saveFile('cadence-backup-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json', s.backup());
            if (context.mounted && ok) say(context, 'Backed up. Your Gemini key isn’t in the file.');
          }, icon: Icons.download_rounded),
          Pill('Restore', () async {
            final t = await Phone.it.openFile();
            if (t == null || !context.mounted) return;
            final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(backgroundColor: l.raise, title: Text('Restore this backup?', style: title(22)), content: const Text('It replaces what’s in Cadence now. Your Gemini key stays.'), actions: [Pill('Cancel', () => Navigator.pop(c, false)), Pill('Restore', () => Navigator.pop(c, true), solid: true)]));
            if (yes != true || !context.mounted) return;
            try {
              s.restore(t);
              widget.changed();
              setState(() {});
              say(context, 'Restored.');
            } on FormatException {
              say(context, 'That file isn’t a Cadence backup.');
            }
          }, icon: Icons.upload_rounded),
        ]),
        head('Bubble'),
        Text('Optional. A bubble above any keyboard, so you don’t have to switch. Android needs Accessibility turned on for this, so Cadence can find the text box you’re in and write into it. It doesn’t show a preview.', style: type(15, color: l.dim)), const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [Pill((widget.status['bubble'] ?? false) ? 'It’s on. Turn it off' : 'I agree, turn it on', Phone.it.openBubble), if (!(widget.status['bubble'] ?? false)) Pill('Greyed out? App info', Phone.it.openApp)]),
        head('Tidying up'),
        for (final r in const [('fillers', 'Remove ums and repeats', null), ('backtrack', 'Follow corrections', '“At 2, actually 3” becomes “at 3”'), ('punctuation', 'Understand spoken punctuation', '“New paragraph”, “question mark”'), ('lists', 'Make numbered lists', '“Number one… number two…”'), ('snippets', 'Expand snippets', null)]) toggle('rule.${r.$1}', r.$2, s.rules[r.$1]!, r.$3),
        head('Look'),
        Choice(const {'system': 'Match phone', 'light': 'Light', 'dark': 'Dark'}, s.theme, (v) => set('theme', v)),
        head('Privacy'),
        toggle('save', 'Keep what I say', s.save, 'Off means finished text is not stored'),
        Text('Cadence stays off in password boxes. It doesn’t store or send what’s on your screen. In apps that ask keyboards for privacy, such as an incognito tab, nothing is saved.', style: type(15, color: l.dim)),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: Pill('Delete everything', () async {
            final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(backgroundColor: l.raise, title: Text('Delete everything?', style: title(22)), content: const Text('Every dictation, word, snippet and your Gemini key will be removed from this phone. This can’t be undone.'), actions: [Pill('Keep it', () => Navigator.pop(c, false)), Pill('Delete', () => Navigator.pop(c, true), color: l.bad)]));
            if (yes != true || !context.mounted) return;
            s.wipe();
            widget.changed();
            Navigator.pop(context);
          }, color: l.bad),
        ),
      ]),
    );
  }
}

String _twelve(String hm) {
  final p = hm.split(':').map(int.tryParse).toList();
  if (p.length != 2 || p[0] == null || p[1] == null) return hm;
  final h = p[0]! % 12 == 0 ? 12 : p[0]! % 12;
  return '$h:${'${p[1]}'.padLeft(2, '0')} ${p[0]! < 12 ? 'am' : 'pm'}';
}
