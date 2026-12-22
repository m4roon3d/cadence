// Meetings: record with the screen off, then Gemini writes out who said what and a recap.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'brain.dart';
import 'cleanup.dart';
import 'look.dart';
import 'minutes.dart';
import 'phone.dart';
import 'store.dart';
import 'todo_pane.dart';
import 'todos.dart';

/// Finds meetings that were stopped while the app was closed, and writes them up.
Future<void> settleMeetings(Store s, {VoidCallback? changed}) async {
  final (now, _) = await Phone.it.meetState();
  for (final m in s.load().meetings) {
    if (m.status == 'recording' && m.audio != now) {
      final done = File('${m.audio}.done');
      if (!File(m.audio).existsSync() || File(m.audio).lengthSync() < 2000) {
        s.removeMeeting(m);
        continue;
      }
      m.secs = done.existsSync() ? double.tryParse(done.readAsStringSync()) ?? 0 : 0;
      s.putMeeting(m..status = 'recorded');
    }
  }
  for (final m in s.load().meetings.where((m) => m.status == 'recorded' || m.status == 'working')) {
    unawaited(writeUp(s, m.id).then((_) => changed?.call()));
  }
  changed?.call();
}

/// Turns audio that was shared or picked into a voice note or meeting, and starts writing it up.
Future<Meeting?> bringIn(Store s, Map a, {VoidCallback? changed}) async {
  if (a['failed'] == true || a['audio'] == null) return null;
  final secs = (a['secs'] as num?)?.toDouble() ?? 0;
  final m = Meeting(
    id: DateTime.now().microsecondsSinceEpoch.toRadixString(36), at: DateTime.now(), audio: '${a['audio']}', mime: '${a['mime'] ?? 'audio/ogg'}', secs: secs, status: 'recorded',
    kind: secs > 0 && secs <= 600 ? 'voice' : 'meeting',
  );
  s.putMeeting(m);
  unawaited(writeUp(s, m.id).then((_) => changed?.call()));
  return m;
}

String clock(double secs) {
  final t = secs.round(), h = t ~/ 3600, m = (t % 3600) ~/ 60, x = t % 60;
  return h > 0 ? '$h:${'$m'.padLeft(2, '0')}:${'$x'.padLeft(2, '0')}' : '$m:${'$x'.padLeft(2, '0')}';
}

class MeetingsPane extends StatefulWidget {
  const MeetingsPane(this.store, {super.key, this.start = false, required this.settings, this.calendar = true});
  final Store store;
  final bool calendar;
  final bool start;
  final VoidCallback settings;
  @override
  State<MeetingsPane> createState() => MeetingsPaneState();
}

class MeetingsPaneState extends State<MeetingsPane> {
  String? path;
  DateTime? since;
  Timer? tick;
  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    Phone.it.onMeetingStopped = (_) => stopped();
    check().then((_) { if (widget.start && path == null) record(); });
  }

  @override
  void dispose() {
    tick?.cancel();
    Phone.it.onMeetingStopped = null;
    super.dispose();
  }

  Future<void> check() async {
    final (p, at) = await Phone.it.meetState();
    if (!mounted) return;
    setState(() { path = p; since = at; });
    tick?.cancel();
    if (p != null) tick = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); });
  }

  Future<void> record() async {
    if (s.key.isEmpty && !s.offline) { say(context, 'Meetings need your Gemini key to be written up. Add it first.'); widget.settings(); return; }
    if (!await Phone.it.askMic()) { if (mounted) say(context, 'Cadence needs the microphone to record.'); return; }
    await Phone.it.askNotify();
    final dir = await Phone.it.dir(), id = DateTime.now().microsecondsSinceEpoch.toRadixString(36), audio = '$dir/meetings/$id.aac';
    s.putMeeting(Meeting(id: id, at: DateTime.now(), audio: audio));
    if (!await Phone.it.meetStart(audio)) { s.removeMeeting(Meeting(id: id, at: DateTime.now(), audio: audio)); if (mounted) say(context, 'The meeting couldn’t be recorded.'); return; }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await check();
    // Name it and its people from the calendar event happening now, if Cadence may read the calendar.
    final e = await Phone.it.eventAt(DateTime.now());
    final m = s.load().meeting(id);
    if (e != null && m != null) {
      s.putMeeting(m
        ..title = '${e['title'] ?? ''}'.trim()
        ..people = [for (final p in (e['people'] as List? ?? []).whereType<Map>()) (name: '${p['name'] ?? ''}', email: '${p['email'] ?? ''}')]);
    }
  }

  Future<void> import() async {
    if (s.key.isEmpty && !s.offline) { say(context, 'Add your Gemini key first, so Cadence can write it up.'); widget.settings(); return; }
    final a = await Phone.it.importAudio();
    if (a == null || !mounted) return;
    final m = await bringIn(s, a, changed: () { if (mounted) setState(() {}); });
    if (!mounted) return;
    if (m == null) { say(context, 'That file couldn’t be read as audio.'); return; }
    setState(() {});
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MeetingScreen(s, m.id)));
    if (mounted) setState(() {});
  }

  Future<void> stop() async {
    await Phone.it.meetStop();
  }

  Future<void> stopped() async {
    await check();
    await settleMeetings(s, changed: () { if (mounted) setState(() {}); });
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), list = s.meetings.where((m) => m.status != 'recording').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 14), Text('Meetings', style: title(33)), const SizedBox(height: 14),
      if (path != null)
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18), decoration: BoxDecoration(color: marigold, borderRadius: BorderRadius.circular(24)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Recording', style: type(16, w: 600, color: ink)),
              Text(clock(since == null ? 0 : DateTime.now().difference(since!).inSeconds.toDouble()), style: title(34, color: ink)),
              Text('It keeps going with the screen off.', style: type(14, color: ink)),
            ])),
            Semantics(button: true, label: 'Stop recording', child: InkResponse(onTap: stop, child: Container(width: 64, height: 64, decoration: const BoxDecoration(color: ink, shape: BoxShape.circle), alignment: Alignment.center, child: Container(width: 22, height: 22, decoration: BoxDecoration(color: marigold, borderRadius: BorderRadius.circular(5)))))),
          ]),
        )
      else ...[
        Text('Put the phone on the table and record. When it ends, Gemini writes out who said what, with a recap, minutes and action items.', style: type(17, color: l.dim)),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill('Record a meeting', record, icon: Icons.fiber_manual_record_rounded, solid: true),
          Pill('Import audio', import, icon: Icons.audio_file_outlined),
        ]),
        const SizedBox(height: 8),
        Text('Or share a WhatsApp voice note to Cadence to read it instead of listening.', style: type(14, color: l.dim)),
        if (!widget.calendar) Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: Pill('Name meetings from my calendar', () async { await Phone.it.askCalendar(); if (mounted) setState(() {}); }, icon: Icons.event_outlined))),
        const SizedBox(height: 8),
        Text(s.offline ? 'Offline mode: the phone writes out recordings itself. Nothing leaves it, but there are no speaker names, summaries or minutes. Ask people before you record them.' : 'The recording goes to Gemini with your key, and is removed from Gemini once it’s written up. Ask people before you record them.', style: type(14, color: l.dim)),
      ],
      if (list.any((m) => m.status == 'done')) ...[
        const SizedBox(height: 16),
        TextField(
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Ask your meetings and notes', prefixIcon: Icon(Icons.search_rounded)),
          onSubmitted: (q) { if (q.trim().isNotEmpty) Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AskScreen(s, q.trim()))); },
        ),
      ],
      const SizedBox(height: 10),
      for (final m in list)
        InkWell(
          onTap: () async { await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MeetingScreen(s, m.id))); if (mounted) setState(() {}); },
          child: Container(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))), padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.status == 'done' ? m.name : m.status == 'failed' ? 'Not written up yet' : 'Writing it up', style: type(18, w: 600)),
              if (m.voice && m.status == 'done' && m.points.isNotEmpty) Text(m.points.join(' '), maxLines: 2, overflow: TextOverflow.ellipsis, style: type(15)),
              const SizedBox(height: 2),
              Text([if (m.voice) 'Voice note', dayAndTime(m.at), if (m.secs > 0) clock(m.secs), if (m.actions.isNotEmpty) '${m.actions.length} action items'].join(', '), style: type(14, color: l.dim)),
              if (m.status == 'failed') Text(m.note, style: type(14, color: l.bad)),
            ]),
          ),
        ),
    ]);
  }
}

String dayAndTime(DateTime d) => whenText(d, true);

class MeetingScreen extends StatefulWidget {
  const MeetingScreen(this.store, this.id, {super.key});
  final Store store;
  final String id;
  @override
  State<MeetingScreen> createState() => _MeetingScreenState();
}

class _MeetingScreenState extends State<MeetingScreen> {
  late final name = TextEditingController(text: widget.store.meeting(widget.id)?.title ?? '');
  bool transcript = false, playing = false;
  Timer? poll;
  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    poll = Timer.periodic(const Duration(seconds: 2), (_) { if (mounted) setState(() => s.load()); });
  }

  @override
  void dispose() {
    poll?.cancel();
    if (playing) Phone.it.stopPlay();
    Phone.it.onPlayed = null;
    final m = s.load().meeting(widget.id);
    if (m != null && name.text.trim() != m.title && name.text.trim().isNotEmpty) s.putMeeting(m..title = name.text.trim());
    name.dispose();
    super.dispose();
  }

  Future<void> again(Meeting m) async {
    setState(() {});
    await writeUp(s, m.id);
    if (!mounted) return;
    final now = s.load().meeting(m.id);
    if (now != null && name.text.isEmpty) name.text = now.title;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), m = s.meeting(widget.id);
    if (m == null) return const Scaffold();
    if (name.text.isEmpty && m.title.isNotEmpty) name.text = m.title;
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 26, bottom: 8), child: Text(t, style: type(20, w: 650)));
    Widget dot(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Padding(padding: const EdgeInsets.only(top: 10, right: 10), child: Container(width: 5, height: 5, decoration: BoxDecoration(color: l.dim, shape: BoxShape.circle))), Expanded(child: Text(t))]));
    return Scaffold(
      appBar: AppBar(backgroundColor: l.bg, surfaceTintColor: Colors.transparent, actions: [
        if (m.status == 'done' && File(m.audio).existsSync())
          IconButton(tooltip: 'Write it up again', icon: const Icon(Icons.refresh_rounded), onPressed: () {
            s.putMeeting(m..lines = []..points = []..decisions = []..actions = []..status = 'recorded'..note = '');
            again(m);
          }),
        IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: () async {
          final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(backgroundColor: l.raise, title: Text('Delete this meeting?', style: title(22)), content: const Text('The recording, transcript and recap are removed from this phone.'), actions: [Pill('Keep it', () => Navigator.pop(c, false)), Pill('Delete', () => Navigator.pop(c, true), color: l.bad)]));
          if (yes != true) return;
          s.removeMeeting(m);
          if (context.mounted) Navigator.pop(context);
        }),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 40), children: [
        TextField(controller: name, style: title(28), decoration: const InputDecoration(hintText: 'Meeting', filled: false, contentPadding: EdgeInsets.zero, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none)),
        Text([dayAndTime(m.at), if (m.secs > 0) clock(m.secs), if (File(m.audio).existsSync()) '${(File(m.audio).lengthSync() / 1e6).toStringAsFixed(1)} MB'].join(', '), style: type(15, color: l.dim)),
        if (File(m.audio).existsSync()) ...[
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: Pill(playing ? 'Stop playing' : 'Play recording', () async {
            if (playing) {
              await Phone.it.stopPlay();
              setState(() => playing = false);
              return;
            }
            Phone.it.onPlayed = () { if (mounted) setState(() => playing = false); };
            final secs = await Phone.it.play(m.audio);
            if (!context.mounted) return;
            if (secs == null) { say(context, 'This recording can’t be played. It may be empty.'); return; }
            setState(() => playing = true);
          }, icon: playing ? Icons.stop_rounded : Icons.play_arrow_rounded)),
        ],
        if (m.status == 'working' || m.status == 'recorded') ...[
          const SizedBox(height: 30), const LinearProgressIndicator(), const SizedBox(height: 12),
          Text(m.lines.isEmpty ? 'Gemini is listening to the recording. A long meeting can take a few minutes. You can leave this screen.' : 'Writing the recap.', style: type(16, color: l.dim)),
        ],
        if (m.status == 'failed') ...[
          const SizedBox(height: 20), Text(m.note), const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: Pill('Write it up again', () => again(m), icon: Icons.refresh_rounded, solid: true)),
        ],
        if (m.status == 'done') ...[
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill('Copy', () { Clipboard.setData(ClipboardData(text: m.writeUp)); say(context, 'Copied the write-up.'); }, icon: Icons.copy_rounded, solid: true),
            Pill('Share', () => Phone.it.share(m.writeUp), icon: Icons.share_outlined),
            if (!m.voice && m.lines.isNotEmpty) Pill('Minutes', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MinutesScreen(s, m.id))), icon: Icons.description_outlined),
            if (!m.voice && m.points.isNotEmpty) Pill('Follow-up email', () => showModalBottomSheet<void>(context: context, isScrollControlled: true, backgroundColor: l.raise, builder: (_) => EmailSheet(s, m)), icon: Icons.mail_outline_rounded),
            if (m.voice) Pill('Reply to it', () { s.setReply(m.lines.map((x) => x.text).join(' ')); say(context, 'Got it. In the chat, use the Cadence keyboard and your reply will answer this voice note.'); }, icon: Icons.reply_rounded),
          ]),
          if (m.people.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text('Invited: ${m.people.map((p) => p.name.isEmpty ? p.email : p.name).join(', ')}', style: type(15, color: l.dim))),
          if (m.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16), child: Text(m.note, style: type(16, color: l.dim))),
          if (m.points.isNotEmpty) ...[head('Summary'), for (final p in m.points) dot(p)],
          if (m.decisions.isNotEmpty) ...[head('Decisions'), for (final p in m.decisions) dot(p)],
          if (m.actions.isNotEmpty) ...[
            head('Action items'),
            for (final a in m.actions)
              Container(
                decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))),
                child: Row(children: [
                  Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a.text), if (a.who.isNotEmpty) Text(a.who, style: type(14, color: l.dim))]))),
                  IconButton(tooltip: 'Add to my to-dos', icon: Icon(Icons.add_task_rounded, color: l.dim), onPressed: () async {
                    final w = findWhen(a.text);
                    await addTodo(s, Todo(id: DateTime.now().microsecondsSinceEpoch.toRadixString(36), title: a.text, due: w?.due, timed: w?.timed ?? false, from: m.name));
                    if (context.mounted) say(context, 'Added to your to-dos.');
                  }),
                ]),
              ),
          ],
          if (m.lines.isNotEmpty) ...[
            head('Transcript'),
            if (!transcript && m.lines.length > 12) ...[
              for (final x in m.lines.take(8)) turn(x, l),
              Align(alignment: Alignment.centerLeft, child: Pill('Show all ${m.lines.length} turns', () => setState(() => transcript = true))),
            ] else
              for (final x in m.lines) turn(x, l),
          ],
        ],
      ]),
    );
  }

  Widget turn(Line x, Look l) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: x.who.isEmpty ? null : () => rename(x.who),
            child: Text.rich(TextSpan(children: [TextSpan(text: x.who, style: type(15, w: 650)), if (x.at.isNotEmpty) TextSpan(text: '  ${x.at}', style: type(14, color: l.dim))]), semanticsLabel: '${x.who}, tap to rename'),
          ),
          Text(x.text),
        ]),
      );

  /// Gives a speaker their real name, everywhere in this meeting.
  Future<void> rename(String from) async {
    final m = s.meeting(widget.id);
    if (m == null) return;
    final l = Look.of(context), c = TextEditingController(text: RegExp(r'^Speaker \d+$').hasMatch(from) ? '' : from);
    final names = {...m.people.map((p) => p.name).where((n) => n.isNotEmpty), ...m.speakers.where((w) => !RegExp(r'^Speaker \d+$').hasMatch(w))}.where((n) => n != from).toList();
    final to = await showDialog<String>(context: context, builder: (d) => AlertDialog(
          backgroundColor: l.raise, title: Text('Who is $from?', style: title(22)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(hintText: 'Their name'), onSubmitted: (v) => Navigator.pop(d, v)),
            if (names.isNotEmpty) ...[const SizedBox(height: 12), Wrap(spacing: 8, runSpacing: 8, children: [for (final n in names.take(6)) Pill(n, () => Navigator.pop(d, n))])],
          ]),
          actions: [Pill('Cancel', () => Navigator.pop(d)), Pill('Rename', () => Navigator.pop(d, c.text), solid: true)],
        ));
    c.dispose();
    final name = to?.trim() ?? '';
    if (name.isEmpty || name == from) return;
    s.putMeeting(m..rename(from, name));
    if (!s.words.any((w) => w.term == name)) s.addWord(Word(name, ''));
    setState(() {});
  }
}


class MinutesScreen extends StatefulWidget {
  const MinutesScreen(this.store, this.id, {super.key});
  final Store store;
  final String id;
  @override
  State<MinutesScreen> createState() => _MinutesScreenState();
}

class _MinutesScreenState extends State<MinutesScreen> {
  bool working = false;
  String note = '';
  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    if (s.meeting(widget.id)?.minutes == null) make();
  }

  Future<void> make() async {
    final m = s.meeting(widget.id);
    if (m == null) return;
    setState(() { working = true; note = ''; });
    try {
      await minutesFor(s, m);
    } on AiError catch (e) {
      note = e.message;
    } on Object {
      note = 'Gemini’s answer was unreadable. Try again.';
    }
    if (mounted) setState(() => working = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), m = s.load().meeting(widget.id), x = m?.minutes;
    if (m == null) return const Scaffold();
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 24, bottom: 8), child: Text(t, style: type(20, w: 650)));
    Widget dot(String t) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Padding(padding: const EdgeInsets.only(top: 10, right: 10), child: Container(width: 5, height: 5, decoration: BoxDecoration(color: l.dim, shape: BoxShape.circle))), Expanded(child: Text(t))]));
    return Scaffold(
      appBar: AppBar(backgroundColor: l.bg, surfaceTintColor: Colors.transparent, actions: [if (x != null && !working) IconButton(tooltip: 'Write the minutes again', icon: const Icon(Icons.refresh_rounded), onPressed: make)]),
      body: ListView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 40), children: [
        Text('Minutes: ${m.name}', style: title(28)),
        Text([dateText(m.at), if (m.secs > 0) clock(m.secs)].join(', '), style: type(15, color: l.dim)),
        if (working) ...[const SizedBox(height: 30), const LinearProgressIndicator(), const SizedBox(height: 12), Text('Writing the minutes from the transcript.', style: type(16, color: l.dim))],
        if (!working && note.isNotEmpty) ...[const SizedBox(height: 20), Text(note), const SizedBox(height: 10), Align(alignment: Alignment.centerLeft, child: Pill('Try again', make, solid: true))],
        if (!working && x != null) ...[
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill('Copy', () { Clipboard.setData(ClipboardData(text: minutesText(m, x))); say(context, 'Copied the minutes.'); }, icon: Icons.copy_rounded, solid: true),
            Pill('Share', () => Phone.it.share(minutesText(m, x)), icon: Icons.share_outlined),
            Pill('Save as document', () async {
              final name = '${m.name.replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '').trim()} minutes.rtf';
              if (await Phone.it.saveFile(name, minutesRtf(m, x), 'application/rtf') && context.mounted) say(context, 'Saved. It opens in Word and Google Docs.');
            }, icon: Icons.download_rounded),
          ]),
          if (x.attendees.isNotEmpty) ...[head('Attendees'), Text(x.attendees.join(', '))],
          if (x.purpose.isNotEmpty) ...[head('Purpose'), Text(x.purpose)],
          if (x.topics.isNotEmpty) ...[
            head('Discussion'),
            for (final (i, t) in x.topics.indexed) ...[Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: Text('${i + 1}. ${t.topic}', style: type(17, w: 600))), for (final n in t.notes) dot(n)],
          ],
          if (x.decisions.isNotEmpty) ...[head('Decisions'), for (final d in x.decisions) dot(d)],
          if (x.actions.isNotEmpty) ...[
            head('Action items'),
            for (final a in x.actions)
              Container(
                decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))), padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a.task), if (a.owner.isNotEmpty || a.due.isNotEmpty) Text([if (a.owner.isNotEmpty) a.owner, if (a.due.isNotEmpty) 'due ${a.due}'].join(', '), style: type(14, color: l.dim))]),
              ),
          ],
          if (x.next.isNotEmpty) ...[head('Next meeting'), Text(x.next)],
        ],
      ]),
    );
  }
}

class EmailSheet extends StatefulWidget {
  const EmailSheet(this.store, this.meeting, {super.key});
  final Store store;
  final Meeting meeting;
  @override
  State<EmailSheet> createState() => _EmailSheetState();
}

class _EmailSheetState extends State<EmailSheet> {
  final subject = TextEditingController(), body = TextEditingController();
  bool working = true;
  String note = '';

  @override
  void initState() {
    super.initState();
    followUp(widget.store, widget.meeting).then((e) {
      subject.text = e.subject;
      body.text = e.body;
    }).catchError((Object e) {
      note = e is AiError ? e.message : 'Gemini’s answer was unreadable. Try again.';
    }).whenComplete(() { if (mounted) setState(() => working = false); });
  }

  @override
  void dispose() { subject.dispose(); body.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), to = [for (final p in widget.meeting.people) if (p.email.isNotEmpty) p.email];
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 20, 22, 22 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Follow-up email', style: title(24)),
        const SizedBox(height: 6),
        Text(to.isEmpty ? 'Add who it goes to in your email app.' : 'To ${to.join(', ')}', style: type(15, color: l.dim)),
        const SizedBox(height: 14),
        if (working) const LinearProgressIndicator() else if (note.isNotEmpty) Text(note) else ...[
          TextField(controller: subject, decoration: const InputDecoration(labelText: 'Subject')),
          const SizedBox(height: 10),
          ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .42), child: TextField(controller: body, maxLines: null, decoration: const InputDecoration(labelText: 'Email'))),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill('Open in email app', () async {
              final ok = await Phone.it.email(to, subject.text, body.text);
              if (!context.mounted) return;
              if (ok) { Navigator.pop(context); } else { say(context, 'No email app was found.'); }
            }, icon: Icons.send_rounded, solid: true),
            Pill('Copy', () { Clipboard.setData(ClipboardData(text: '${subject.text}\n\n${body.text}')); say(context, 'Copied.'); }, icon: Icons.copy_rounded),
          ]),
        ],
      ]),
    );
  }
}

class AskScreen extends StatefulWidget {
  const AskScreen(this.store, this.first, {super.key});
  final Store store;
  final String first;
  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final asks = <(String, String?)>[];
  final field = TextEditingController();

  @override
  void initState() { super.initState(); go(widget.first); }

  @override
  void dispose() { field.dispose(); super.dispose(); }

  Future<void> go(String q) async {
    setState(() => asks.add((q, null)));
    String a;
    try {
      a = await askRecords(widget.store, q);
    } on AiError catch (e) {
      a = e.message;
    }
    if (mounted) setState(() => asks[asks.indexWhere((x) => x.$1 == q && x.$2 == null)] = (q, a));
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Scaffold(
      appBar: AppBar(backgroundColor: l.bg, surfaceTintColor: Colors.transparent, title: Text('Ask', style: title(24))),
      body: Column(children: [
        Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 20), children: [
          for (final (q, a) in asks) ...[
            const SizedBox(height: 18),
            Text(q, style: type(18, w: 650)),
            const SizedBox(height: 8),
            if (a == null) const LinearProgressIndicator() else SelectableText(a, style: type(17)),
          ],
        ])),
        Padding(
          padding: EdgeInsets.fromLTRB(22, 8, 22, 16 + MediaQuery.of(context).viewInsets.bottom),
          child: TextField(controller: field, textInputAction: TextInputAction.search, decoration: const InputDecoration(hintText: 'Ask another question', prefixIcon: Icon(Icons.search_rounded)), onSubmitted: (q) { if (q.trim().isNotEmpty) { go(q.trim()); field.clear(); } }),
        ),
      ]),
    );
  }
}
