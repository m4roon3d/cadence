// The whole screen turns marigold while the microphone is on.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'brain.dart';
import 'look.dart';
import 'phone.dart';
import 'store.dart';

class RecordScreen extends StatefulWidget {
  const RecordScreen(this.store, {super.key});
  final Store store;
  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  final phone = Phone.it, clock = Stopwatch()..start(), scroll = ScrollController();
  late final Timer tick;
  List<double> levels = [];
  String text = '', live = '';
  bool writing = false, left = false;

  @override
  void initState() {
    super.initState();
    phone
      ..onWords = (t, l) { if (mounted) setState(() { text = t; live = l; }); }
      ..onLevel = (v) { levels.add(v); if (levels.length > 200) levels.removeRange(0, 100); if (mounted) setState(() {}); }
      ..onFailed = (m) { if (!left) leave(Finished('', note: m)); }
      ..onDone = done;
    tick = Timer.periodic(const Duration(milliseconds: 500), (_) { if (mounted) setState(() {}); });
    phone.start(widget.store.engine, widget.store.lang, [...widget.store.words.map((w) => w.term), ...widget.store.people].take(100).toList());
    HapticFeedback.mediumImpact();
  }

  Future<void> done(String? t, String? wav, double secs) async {
    if (left) return;
    setState(() => writing = true);
    leave(await finish(widget.store, raw: t, wav: wav, secs: secs, place: widget.store.place, reply: widget.store.reply));
  }

  void leave(Finished? f) {
    if (left || !mounted) return;
    left = true;
    Navigator.of(context).pop(f);
  }

  void stop() { HapticFeedback.lightImpact(); setState(() => writing = true); phone.stop(); }

  @override
  void dispose() {
    tick.cancel();
    if (!writing) phone.cancel();
    phone..onWords = null..onLevel = null..onFailed = null..onDone = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = levels.isEmpty ? 0.0 : levels.last, s = clock.elapsed, empty = text.isEmpty && live.isEmpty;
    double at(int back) => levels.length > back ? levels[levels.length - 1 - back] : 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: marigold),
      child: Scaffold(
        backgroundColor: marigold,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: Text(places[widget.store.place]!, style: type(17, w: 600, color: ink))), IconButton(tooltip: 'Cancel recording', onPressed: () { phone.cancel(); leave(null); }, icon: const Icon(Icons.close_rounded, color: ink))]),
              Expanded(
                child: empty
                    ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Myna(size: 190, accent: Colors.white, hole: marigold, open: writing ? 0 : v, voice: [at(4), v, at(8)]),
                        const SizedBox(height: 26),
                        Text(writing ? 'Writing it up' : 'Listening', style: title(34, color: ink)),
                        const SizedBox(height: 8),
                        Text(writing ? 'Just a moment.' : widget.store.engine == 'gemini' ? 'Gemini writes it up when you stop.' : 'Your words appear as you speak.', textAlign: TextAlign.center, style: type(18, color: ink)),
                      ])
                    : SingleChildScrollView(reverse: true, controller: scroll, padding: const EdgeInsets.symmetric(vertical: 18), child: Text.rich(TextSpan(style: type(31, w: 560, color: ink, height: 1.22), children: [TextSpan(text: '$text '), TextSpan(text: live, style: TextStyle(color: ink.withValues(alpha: 0.6)))]))),
              ),
              Wave(levels),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: Text('${s.inMinutes}:${(s.inSeconds % 60).toString().padLeft(2, '0')}', style: type(20, w: 600, color: ink))),
                Semantics(
                  button: true, label: writing ? 'Writing it up' : 'Stop and write it up',
                  child: GestureDetector(
                    onTap: writing ? null : stop,
                    child: Container(width: 84, height: 84, decoration: const BoxDecoration(color: ink, shape: BoxShape.circle), alignment: Alignment.center, child: writing ? const SizedBox.square(dimension: 28, child: CircularProgressIndicator(color: marigold, strokeWidth: 4)) : Container(width: 28, height: 28, decoration: BoxDecoration(color: marigold, borderRadius: BorderRadius.circular(7)))),
                  ),
                ),
                Expanded(child: Text(languages[widget.store.lang]!.split(RegExp('[ ,]')).first, textAlign: TextAlign.end, style: type(16, color: ink))),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
