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

  for (final dark in [false, true]) {
    testWidgets('screens fit a small phone, ${dark ? 'dark' : 'light'}', (t) async {
      t.view..physicalSize = const Size(360 * 3, 640 * 3)..devicePixelRatio = 3;
      addTearDown(t.view.reset);
      var bubble = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('cadence/native'), (c) async => c.method == 'status' ? {'mic': true, 'bubble': bubble, 'device': true, 'live': true} : null);
      final s = Store(dir.path).load()..set('theme', dark ? 'dark' : 'light')..set('key', 'k');
      await t.pumpWidget(CadenceApp(s));
      await t.pumpAndSettle();
      expect(find.text('Talk in any app'), findsOneWidget);
      bubble = true;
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
