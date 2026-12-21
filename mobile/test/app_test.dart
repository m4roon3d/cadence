import 'dart:io';

import 'package:cadence/brain.dart';
import 'package:cadence/cleanup.dart';
import 'package:cadence/main.dart';
import 'package:cadence/settings.dart';
import 'package:cadence/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('cadence'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('the bubble and the app never overwrite each other', () async {
    final app = Store(dir.path).load(), bubble = Store(dir.path).load();
    await finish(bubble, raw: 'um hello there', app: 'com.whatsapp');
    app.addWord(const Word('Supabase', 'super base'));
    final now = Store(dir.path).load();
    expect(now.history.single.text, 'Hello there.');
    expect(now.words.single.term, 'Supabase');
  });
  test('tone follows the app', () async {
    final s = Store(dir.path).load();
    expect((await finish(s, raw: "hey i can't come", app: 'com.google.android.gm')).text, 'Hello I cannot come.');
    expect((await finish(s, raw: "hey i can't come", app: 'com.whatsapp')).text, "Hey I can't come.");
  });
  test('nothing is stored when saving is off', () async {
    final s = Store(dir.path).load()..set('save', false);
    expect((await finish(s, raw: 'secret plan')).text, 'Secret plan.');
    expect(s.load().history, isEmpty);
  });
  test('a damaged file does not stop the app', () {
    File('${dir.path}/cadence.json').writeAsStringSync('{"history":[1,null,{"id":3}],"words":"x"');
    expect(Store(dir.path).load().history, isEmpty);
    File('${dir.path}/cadence.json').writeAsStringSync('{"history":[1,null,{"id":3}],"words":"x","lang":7}');
    final s = Store(dir.path).load();
    expect([s.history.length, s.words.length, s.lang], [1, 0, 'en-IN']);
  });

  group('with a Gemini key', () {
    late Store s;
    final asked = <(String, Object)>[];
    final real = generate;
    setUp(() {
      asked.clear();
      s = Store(dir.path).load()..set('key', 'k');
      generate = (s, system, parts, {schema}) async { asked.add((system, parts.first)); return 'Could you please send the report today?'; };
    });
    tearDown(() => generate = real);

    test('broken English is rewritten, not only tidied', () async {
      final f = await finish(s, raw: 'you send report today no', app: 'com.whatsapp');
      expect(f.text, 'Could you please send the report today?');
      expect(asked.single.$1, contains('may not be a native English speaker'));
      expect('${asked.single.$2}', contains('you send report today no'));
      expect(s.load().history.single.raw, 'you send report today no');
    });
    test('email starts professional, and each app remembers its own', () async {
      expect((await answer('about', {'dir': dir.path, 'app': 'com.google.android.gm'}))['style'], 'professional');
      await answer('choose', {'dir': dir.path, 'app': 'com.whatsapp', 'style': 'friendly'});
      expect((await answer('about', {'dir': dir.path, 'app': 'com.whatsapp'}))['style'], 'friendly');
      expect((await answer('about', {'dir': dir.path, 'app': 'com.slack'}))['style'], 'fix');
    });
    test('as I said it never leaves the phone', () async {
      expect((await finish(s, raw: 'um you send report', app: 'com.whatsapp', style: 'said')).text, 'You send report.');
      expect(asked, isEmpty);
    });
    test('a preview is saved only once it goes in', () async {
      final m = await answer('finish', {'dir': dir.path, 'app': 'com.whatsapp', 'raw': 'you send report', 'keep': false});
      expect(m['heard'], 'you send report');
      expect(s.load().history, isEmpty);
      await answer('keep', {'dir': dir.path, 'app': 'com.whatsapp', 'heard': m['heard'], 'text': m['text'], 'secs': 2});
      expect(s.load().history.single.text, 'Could you please send the report today?');
    });
    test('when Gemini fails the words still arrive, with the reason', () async {
      generate = (s, system, parts, {schema}) async => throw const AiError('No connection.');
      final f = await finish(s, raw: 'um you send report', app: 'com.whatsapp');
      expect([f.text, f.note.startsWith('No connection.')], ['You send report.', true]);
      expect((await answer('restyle', {'dir': dir.path, 'app': 'x', 'heard': 'hi', 'style': 'friendly'}))['note'], 'No connection.');
    });
  });
  test('without a key it says why the English was not fixed', () async {
    final f = await finish(Store(dir.path).load(), raw: 'you send report', app: 'com.whatsapp');
    expect(f.note, contains('Gemini key'));
  });

  for (final dark in [false, true]) {
    testWidgets('screens fit a small phone, ${dark ? 'dark' : 'light'}', (t) async {
      t.view..physicalSize = const Size(360 * 3, 640 * 3)..devicePixelRatio = 3;
      addTearDown(t.view.reset);
      var on = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('cadence/native'), (c) async => c.method == 'status' ? {'mic': true, 'bubble': false, 'keyboard': on, 'device': true, 'live': true} : null);
      final s = Store(dir.path).load()..set('theme', dark ? 'dark' : 'light')..set('key', 'k');
      await t.pumpWidget(CadenceApp(s));
      await t.pumpAndSettle();
      expect(find.text('Talk in any app'), findsOneWidget);
      on = true;
      s.put(Entry(id: 'a', at: DateTime.now(), text: 'Hello there.', raw: 'um hello there'));
      s.put(Entry(id: 'b', at: DateTime.now(), failed: 'You’re offline.', wav: 'x'));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Talk in any app'), findsNothing);
      await t.ensureVisible(find.text('Hello there.'));
      await t.pumpAndSettle();
      await t.tap(find.text('Hello there.'));
      await t.pumpAndSettle();
      expect(find.text('What you said'), findsOneWidget);
      await t.tap(find.text('Copy').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Words'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Ramanaa');
      await t.ensureVisible(find.text('Add word'));
      await t.tap(find.text('Add word'));
      await t.pumpAndSettle();
      expect(s.load().words.single.term, 'Ramanaa');
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await t.scrollUntilVisible(find.text('Delete everything'), 400, scrollable: find.byType(Scrollable).last);
      expect(t.takeException(), isNull);
    });
  }
}
