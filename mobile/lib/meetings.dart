// Meetings: record with the screen off, then Gemini writes out who said what and a recap.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'brain.dart';
import 'look.dart';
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

String clock(double secs) {
  final t = secs.round(), h = t ~/ 3600, m = (t % 3600) ~/ 60, x = t % 60;
  return h > 0 ? '$h:${'$m'.padLeft(2, '0')}:${'$x'.padLeft(2, '0')}' : '$m:${'$x'.padLeft(2, '0')}';
}

class MeetingsPane extends StatefulWidget {
  const MeetingsPane(this.store, {super.key, this.start = false, required this.settings});
  final Store store;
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
    if (s.key.isEmpty) { say(context, 'Meetings need your Gemini key to be written up. Add it first.'); widget.settings(); return; }
    if (!await Phone.it.askMic()) { if (mounted) say(context, 'Cadence needs the microphone to record.'); return; }
    await Phone.it.askNotify();
    final dir = await Phone.it.dir(), id = DateTime.now().microsecondsSinceEpoch.toRadixString(36), audio = '$dir/meetings/$id.aac';
    s.putMeeting(Meeting(id: id, at: DateTime.now(), audio: audio));
    if (!await Phone.it.meetStart(audio)) { s.removeMeeting(Meeting(id: id, at: DateTime.now(), audio: audio)); if (mounted) say(context, 'The meeting couldn’t be recorded.'); return; }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await check();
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
        Text('Put the phone on the table and record. When it ends, Gemini writes out who said what, with a recap and action items.', style: type(17, color: l.dim)),
        const SizedBox(height: 14),
        Align(alignment: Alignment.centerLeft, child: Pill('Record a meeting', record, icon: Icons.fiber_manual_record_rounded, solid: true)),
        const SizedBox(height: 8),
        Text('The recording goes to Gemini with your key, and is removed from Gemini once it’s written up. Ask people before you record them.', style: type(14, color: l.dim)),
      ],
      const SizedBox(height: 10),
      for (final m in list)
        InkWell(
          onTap: () async { await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MeetingScreen(s, m.id))); if (mounted) setState(() {}); },
          child: Container(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))), padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.status == 'done' ? m.name : m.status == 'failed' ? 'Not written up yet' : 'Writing it up', style: type(18, w: 600)),
              const SizedBox(height: 2),
              Text([dayAndTime(m.at), if (m.secs > 0) clock(m.secs), if (m.actions.isNotEmpty) '${m.actions.length} action items'].join(', '), style: type(14, color: l.dim)),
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
          ]),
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
          Text.rich(TextSpan(children: [TextSpan(text: x.who.isEmpty ? 'Someone' : x.who, style: type(15, w: 650)), if (x.at.isNotEmpty) TextSpan(text: '  ${x.at}', style: type(14, color: l.dim))])),
          Text(x.text),
        ]),
      );
}
