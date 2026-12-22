// Cadence for Windows: press the shortcut, talk, press it again, and the writing is pasted where you were typing.
import 'dart:async';
import 'dart:io';

import 'package:cadence/brain.dart';
import 'package:cadence/cleanup.dart';
import 'package:cadence/look.dart';
import 'package:cadence/store.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:launch_at_startup/legacy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

import 'place.dart';
import 'win.dart';

const _settingsSize = Size(560, 780);
const _pillSize = Size(420, 76);

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!await Win.firstCopy()) exit(0);
  await windowManager.ensureInitialized();
  await hotKeyManager.unregisterAll();
  final dir = '${Platform.environment['APPDATA'] ?? Directory.systemTemp.path}\\Cadence';
  Directory('$dir\\clips').createSync(recursive: true);
  final store = Store(dir).load();
  launchAtStartup.setup(appName: 'Cadence', appPath: Platform.resolvedExecutable, args: ['--hidden']);
  final hidden = args.contains('--hidden');
  final (_, screenH) = Win.screen();
  final fits = Size(_settingsSize.width, (screenH - 120).clamp(520, _settingsSize.height).toDouble());
  await windowManager.waitUntilReadyToShow(WindowOptions(size: fits, minimumSize: const Size(440, 520), center: true, title: 'Cadence', titleBarStyle: TitleBarStyle.normal), () async {
    if (!hidden) {
      await windowManager.show();
      await windowManager.focus();
    }
  });
  await windowManager.setPreventClose(true);
  runApp(DesktopApp(store));
}

class DesktopApp extends StatelessWidget {
  const DesktopApp(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Cadence', debugShowCheckedModeBanner: false, theme: themeFor(Brightness.light), darkTheme: themeFor(Brightness.dark),
        home: Desk(store),
      );
}

enum Phase { idle, listening, writing }

class Desk extends StatefulWidget {
  const Desk(this.store, {super.key});
  final Store store;
  @override
  State<Desk> createState() => _DeskState();
}

class _DeskState extends State<Desk> with WindowListener, TrayListener {
  final rec = AudioRecorder();
  final key = TextEditingController(), word = TextEditingController();
  Phase phase = Phase.idle;
  bool pill = false, settingsOpen = true;
  Object? target;
  String place = 'message', window = '', note = '', path = '';
  DateTime started = DateTime.now();
  double level = 0;
  Offset? lastPos;
  StreamSubscription<Amplitude>? amp;
  Timer? limit, tick;
  late HotKey shortcut = _saved() ?? HotKey(key: PhysicalKeyboardKey.space, modifiers: [HotKeyModifier.control, HotKeyModifier.shift], scope: HotKeyScope.system);
  final escape = HotKey(key: PhysicalKeyboardKey.escape, scope: HotKeyScope.system);

  Store get s => widget.store;

  HotKey? _saved() {
    final j = s.load().raw('hotkey');
    try {
      return j is Map ? HotKey.fromJson(Map<String, dynamic>.from(j)) : null;
    } on Object {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    _tray();
    hotKeyManager.register(shortcut, keyDownHandler: (_) => toggle());
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    key.dispose();
    word.dispose();
    super.dispose();
  }

  Future<void> _tray() async {
    await trayManager.setIcon('assets/tray.ico');
    await trayManager.setToolTip('Cadence: ${shortcutText(shortcut)} to dictate');
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'talk', label: 'Dictate (${shortcutText(shortcut)})'),
      MenuItem(key: 'open', label: 'Settings and history'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Quit Cadence'),
    ]));
  }

  // ---- Talking ----

  Future<void> toggle() async {
    switch (phase) {
      case Phase.idle:
        await start();
      case Phase.listening:
        await stop();
      case Phase.writing:
        break;
    }
  }

  Future<void> start() async {
    if (s.load().key.isEmpty) {
      note = 'Add your Gemini key first. Cadence for Windows uses it to hear you.';
      await openSettings();
      return;
    }
    if (!await rec.hasPermission()) {
      note = 'Windows didn’t let Cadence use the microphone. Allow it under Settings, Privacy, Microphone.';
      await openSettings();
      return;
    }
    target = Win.foreground();
    window = Win.title(target);
    place = placeForTitle(window);
    path = '${s.dir}\\clips\\${DateTime.now().millisecondsSinceEpoch}.wav';
    await rec.start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1), path: path);
    started = DateTime.now();
    amp = rec.onAmplitudeChanged(const Duration(milliseconds: 90)).listen((a) => setState(() => level = ((a.current + 50) / 50).clamp(0.0, 1.0)));
    limit = Timer(const Duration(minutes: 10), stop);
    tick = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); });
    await hotKeyManager.register(escape, keyDownHandler: (_) => cancel());
    Win.beep();
    setState(() { phase = Phase.listening; note = ''; });
    await showPill();
  }

  Future<void> stop() async {
    if (phase != Phase.listening) return;
    _quiet();
    final file = await rec.stop();
    final secs = DateTime.now().difference(started).inMilliseconds / 1000;
    setState(() => phase = Phase.writing);
    Win.beep(start: false);
    final f = await finish(s, wav: file ?? path, secs: secs, app: 'windows', place: place);
    await hidePill();
    setState(() => phase = Phase.idle);
    if (f.text.isEmpty) {
      await flash(f.note.isEmpty ? 'Cadence didn’t hear any words.' : f.note);
      return;
    }
    // Back to where you were typing, then paste, and put your own clipboard back.
    Win.focus(target);
    await Future<void>.delayed(const Duration(milliseconds: 160));
    final old = await Clipboard.getData(Clipboard.kTextPlain);
    await Clipboard.setData(ClipboardData(text: f.text));
    Win.paste();
    if (f.note.isNotEmpty) unawaited(flash(f.note));
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (old?.text != null) Clipboard.setData(ClipboardData(text: old!.text!));
    });
  }

  Future<void> cancel() async {
    if (phase != Phase.listening) return;
    _quiet();
    await rec.cancel();
    await hidePill();
    setState(() => phase = Phase.idle);
    Win.focus(target);
  }

  void _quiet() {
    amp?.cancel();
    limit?.cancel();
    tick?.cancel();
    hotKeyManager.unregister(escape);
  }

  // ---- The window: settings, or a small bar while you talk ----

  Future<void> showPill() async {
    settingsOpen = await windowManager.isVisible();
    if (settingsOpen) lastPos = await windowManager.getPosition();
    setState(() => pill = true);
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
    await windowManager.setSkipTaskbar(true);
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setMinimumSize(_pillSize);
    await windowManager.setSize(_pillSize);
    final (w, h) = Win.screen();
    await windowManager.setPosition(Offset((w - _pillSize.width) / 2, h - _pillSize.height - 90));
    await windowManager.show(inactive: true);
    Win.focus(target);
  }

  Future<void> hidePill() async {
    await windowManager.hide();
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setSkipTaskbar(false);
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setMinimumSize(const Size(440, 520));
    final (_, sh) = Win.screen();
    await windowManager.setSize(Size(_settingsSize.width, (sh - 120).clamp(520, _settingsSize.height).toDouble()));
    if (lastPos != null) await windowManager.setPosition(lastPos!);
    setState(() => pill = false);
    if (settingsOpen) {
      await windowManager.show(inactive: true);
    }
  }

  /// A short message in the bar, for when nothing was pasted.
  Future<void> flash(String text) async {
    setState(() => note = text);
    await showPill();
    await Future<void>.delayed(const Duration(seconds: 3));
    if (phase == Phase.idle) await hidePill();
  }

  Future<void> openSettings() async {
    if (pill) await hidePill();
    await windowManager.show();
    await windowManager.focus();
    setState(() {});
  }

  @override
  void onWindowClose() => windowManager.hide();

  @override
  void onTrayIconMouseDown() => openSettings();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem item) {
    switch (item.key) {
      case 'talk':
        toggle();
      case 'open':
        openSettings();
      case 'quit':
        hotKeyManager.unregisterAll().whenComplete(() => exit(0));
    }
  }

  @override
  Widget build(BuildContext context) => pill ? bar(context) : settings(context);

  Widget bar(BuildContext context) {
    final l = Look.of(context), secs = DateTime.now().difference(started).inSeconds;
    final words = switch (phase) {
      Phase.listening => 'Listening ${secs ~/ 60}:${'${secs % 60}'.padLeft(2, '0')}. ${shortcutText(shortcut)} to finish, Esc to cancel',
      Phase.writing => 'Writing it up',
      Phase.idle => note,
    };
    return Scaffold(
      backgroundColor: l.text,
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(children: [
          Container(
            width: 40, height: 40, decoration: BoxDecoration(color: phase == Phase.listening ? marigold : l.onText.withValues(alpha: .15), shape: BoxShape.circle),
            child: Icon(phase == Phase.writing ? Icons.more_horiz_rounded : Icons.mic_rounded, color: phase == Phase.listening ? ink : l.onText, size: 22),
          ),
          const SizedBox(width: 14),
          if (phase == Phase.listening) ...[
            for (var i = 0; i < 5; i++)
              AnimatedContainer(duration: const Duration(milliseconds: 90), margin: const EdgeInsets.only(right: 3), width: 4, height: 6 + 22 * level * (1 - (i - 2).abs() / 3), decoration: BoxDecoration(color: marigold, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 12),
          ],
          Expanded(child: Text(words, maxLines: 2, overflow: TextOverflow.ellipsis, style: type(15, color: l.onText))),
        ]),
      ),
    );
  }

  Widget settings(BuildContext context) {
    final l = Look.of(context), x = s.load();
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 30, bottom: 10), child: Text(t, style: type(19, w: 650)));
    return Scaffold(
      body: ListView(padding: const EdgeInsets.fromLTRB(28, 24, 28, 40), children: [
        Row(children: [const Myna(size: 44), const SizedBox(width: 12), Text('Cadence', style: title(30))]),
        const SizedBox(height: 10),
        Text('Click where you want to type, press ${shortcutText(shortcut)}, talk, then press it again. The writing lands where you were.', style: type(17, color: l.dim)),
        if (note.isNotEmpty) Container(margin: const EdgeInsets.only(top: 16), padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(16)), child: Text(note)),
        head('Shortcut'),
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(12)), child: Text(shortcutText(shortcut), style: type(17, w: 600))),
          const SizedBox(width: 10),
          Pill('Change', changeShortcut),
        ]),
        head('Gemini key'),
        TextField(controller: key, obscureText: true, decoration: InputDecoration(hintText: x.key.isEmpty ? 'Paste your key' : 'Saved. Paste a new one to replace it')),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill('Save', () { if (key.text.trim().isEmpty) return; s.set('key', key.text.trim()); key.clear(); setState(() => note = ''); }, solid: true),
          Pill('Get a key', () => Process.run('cmd', ['/c', 'start', 'https://aistudio.google.com/apikey'])),
        ]),
        const SizedBox(height: 8),
        Text('Your voice goes to Google under your key. Nothing else leaves this PC.', style: type(14, color: l.dim)),
        head('Language'),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final e in languages.entries) Pill(e.value, () => setState(() => s.set('lang', e.key)), solid: x.lang == e.key)]),
        head('How it should read'),
        for (final p in places.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              SizedBox(width: 90, child: Text(p.value, style: type(16, w: 550))),
              Expanded(child: DropdownButton<String>(
                isExpanded: true, value: x.style('', p.key), underline: const SizedBox(),
                items: [for (final st in x.allStyles.entries) DropdownMenuItem(value: st.key, child: Text(st.value))],
                onChanged: (v) { if (v != null) setState(() => s.set('style.${p.key}', v)); },
              )),
            ]),
          ),
        Text('Cadence guesses which from the window you’re in: email in Outlook or Gmail, code in your editor, notes in Notion or Docs, messages everywhere else.', style: type(14, color: l.dim)),
        head('Words to get right'),
        Row(children: [
          Expanded(child: TextField(controller: word, decoration: const InputDecoration(hintText: 'A name or term'), onSubmitted: (_) => addWord())),
          const SizedBox(width: 8),
          Pill('Add', addWord),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final (i, w) in x.words.indexed) Pill(w.term, () => setState(() => s.removeWord(i)), icon: Icons.close_rounded)]),
        head('Start with Windows'),
        StatefulBuilder(builder: (_, set) => FutureBuilder<bool>(
              future: launchAtStartup.isEnabled(),
              builder: (_, r) => SwitchListTile(
                contentPadding: EdgeInsets.zero, value: r.data ?? false, title: const Text('Open Cadence when I sign in'),
                onChanged: (on) async { on ? await launchAtStartup.enable() : await launchAtStartup.disable(); set(() {}); },
              ),
            )),
        head('Recent'),
        if (x.history.isEmpty) Text('What you say shows up here too.', style: type(16, color: l.dim)),
        for (final e in x.history.take(25))
          Container(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))),
            child: Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(e.failed.isEmpty ? e.text : e.failed, maxLines: 3, overflow: TextOverflow.ellipsis))),
              IconButton(tooltip: 'Copy', icon: Icon(Icons.copy_rounded, color: l.dim, size: 20), onPressed: () => Clipboard.setData(ClipboardData(text: e.text))),
            ]),
          ),
      ]),
    );
  }

  void addWord() {
    final t = word.text.trim();
    if (t.isEmpty) return;
    s.addWord(Word(t));
    word.clear();
    setState(() {});
  }

  Future<void> changeShortcut() async {
    HotKey? picked;
    final l = Look.of(context);
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
          backgroundColor: l.raise, title: Text('Press the new shortcut', style: title(22)),
          content: SizedBox(height: 60, child: Center(child: HotKeyRecorder(onHotKeyRecorded: (k) => picked = k))),
          actions: [Pill('Cancel', () => Navigator.pop(d, false)), Pill('Use it', () => Navigator.pop(d, true), solid: true)],
        ));
    final k = picked;
    if (ok != true || k == null || k.modifiers == null || k.modifiers!.isEmpty) return;
    await hotKeyManager.unregister(shortcut);
    shortcut = HotKey(key: k.key, modifiers: k.modifiers, scope: HotKeyScope.system);
    await hotKeyManager.register(shortcut, keyDownHandler: (_) => toggle());
    s.set('hotkey', shortcut.toJson());
    await _tray();
    setState(() {});
  }
}

String shortcutText(HotKey k) {
  final mods = (k.modifiers ?? []).map((m) => switch (m) {
        HotKeyModifier.control => 'Ctrl',
        HotKeyModifier.shift => 'Shift',
        HotKeyModifier.alt => 'Alt',
        HotKeyModifier.meta => 'Win',
        _ => m.name,
      });
  return [...mods, keyName(k.key)].join('+');
}

/// Key names that survive release builds, where Flutter drops its debug names.
String keyName(Object key) {
  if (key is! PhysicalKeyboardKey) return '$key';
  final u = key.usbHidUsage;
  if (u >= 0x00070004 && u <= 0x0007001d) return String.fromCharCode(65 + u - 0x00070004);
  if (u >= 0x0007001e && u <= 0x00070026) return '${u - 0x0007001e + 1}';
  if (u == 0x00070027) return '0';
  if (u >= 0x0007003a && u <= 0x00070045) return 'F${u - 0x0007003a + 1}';
  return const {0x0007002c: 'Space', 0x00070028: 'Enter', 0x0007002b: 'Tab', 0x00070029: 'Esc', 0x00070035: '`', 0x0007002d: '-', 0x0007002e: '=', 0x00070031: '\\', 0x00070033: ';', 0x00070036: ',', 0x00070037: '.', 0x00070038: '/'}[u] ?? 'Key';
}
