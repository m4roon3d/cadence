import 'dart:io';

import 'package:cadence/brain.dart';
import 'package:cadence/journal.dart';
import 'package:cadence/meetings.dart';
import 'package:cadence/minutes.dart';
import 'package:cadence/cleanup.dart';
import 'package:cadence/main.dart';
import 'package:cadence/settings.dart';
import 'package:cadence/store.dart';
import 'package:cadence/todos.dart';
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
    test('a reply answers the message it is replying to, then lets it go', () async {
      s.setReply('Are you coming to the meeting at 3?');
      final about = await answer('about', {'dir': dir.path, 'app': 'com.whatsapp'});
      expect(about['reply'], 'Are you coming to the meeting at 3?');
      await answer('finish', {'dir': dir.path, 'app': 'com.whatsapp', 'raw': 'yes coming', 'keep': false, 'reply': about['reply']});
      expect(asked.single.$1, contains('<message>\nAre you coming to the meeting at 3?\n</message>'));
      await answer('keep', {'dir': dir.path, 'app': 'com.whatsapp', 'heard': 'yes coming', 'text': 'Yes, I am coming.', 'replied': true});
      expect(s.load().reply, '');
    });
    test('their own styles show up and are followed', () async {
      s.addStyle('Client update', 'Short and polite. Start with the main point.');
      final id = s.load().myStyles.single.id;
      final about = await answer('about', {'dir': dir.path, 'app': 'x'});
      expect((about['names'] as List).contains('Client update'), true);
      expect((about['styles'] as List).last, 'said');
      await finish(s, raw: 'report late sorry', app: 'x', style: id);
      expect(asked.single.$1, contains('Short and polite. Start with the main point.'));
      await answer('choose', {'dir': dir.path, 'app': 'x', 'style': id});
      expect((await answer('about', {'dir': dir.path, 'app': 'x'}))['style'], id);
      s.removeStyle(id);
      expect((await answer('about', {'dir': dir.path, 'app': 'x'}))['style'], 'fix');
    });
    test('it writes in Kannada or Hindi, in Roman letters when asked', () async {
      await finish(s, raw: 'I will come tomorrow', app: 'x', style: 'kannada');
      expect(asked.last.$1, allOf(contains('Kannada'), contains('own script')));
      s.set('roman', true);
      await finish(s, raw: 'I will come tomorrow', app: 'x', style: 'hindi');
      expect(asked.last.$1, allOf(contains('Hindi'), contains('Roman letters')));
    });
    test('it learns from their fixes and what they say about themselves', () async {
      s.set('me', 'I sign off with Cheers.');
      for (var i = 0; i < 8; i++) {
        s.learn('Hello, I will be late $i.', 'Running late $i, cheers');
      }
      expect(s.load().examples.length, 6);
      await finish(s, raw: 'i late', app: 'x');
      expect(asked.single.$1, allOf(contains('I sign off with Cheers.'), contains('Theirs: Running late 7, cheers')));
    });
    test('names that sound like contacts are spelled their way', () async {
      s.set('people', ['Shreyas Kulkarni', 'Aadhya Rao', 'Bob']);
      expect(peopleFor(s, 'tell shreyaas I am late'), ['Shreyas Kulkarni']);
      expect(peopleFor(s, 'nothing here'), isEmpty);
      await finish(s, raw: 'tell aadya the plan', app: 'x');
      expect(asked.single.$1, contains('Aadhya Rao'));
      expect(asked.single.$1, isNot(contains('Shreyas')));
    });
  });
  group('reminders', () {
    final now = DateTime(2026, 12, 22, 9, 30); // a Tuesday
    test('a time today, or tomorrow once it has passed', () {
      final r = findTodo('Remind me to call Priya at 6', now)!;
      expect([r.kind, r.title, r.due, r.timed], ['task', 'Call Priya', DateTime(2026, 12, 22, 18), true]);
      expect(findTodo('remind me to take the bins out at 8 am', now)!.due, DateTime(2026, 12, 23, 8));
    });
    test('days, relative times and no time at all', () {
      expect(findTodo('Remind me to pay rent on Friday', now)!.due, DateTime(2026, 12, 25, 9));
      expect(findTodo('remind me in 2 hours to stretch', now)!.due, DateTime(2026, 12, 22, 11, 30));
      expect(findTodo('Note to self: buy milk', now)!.due, isNull);
      expect(findTodo('Remind me to email Ravi tomorrow at 3:30 pm', now)!.title, 'Email Ravi');
    });
    test('meetings to book, and things that are not to-dos', () {
      final e = findTodo('Schedule a call with Anita next Monday', now)!;
      expect([e.kind, e.who, e.due], ['event', 'Anita', DateTime(2026, 12, 28, 9)]);
      expect(findTodo('I remember when we met at 6', now), isNull);
      expect(findTodo('We meet at 6 for dinner', now), isNull);
    });
    test('to-dos are kept', () {
      final s = Store(dir.path).load()..putTodo(Todo(id: '1', title: 'Call Priya', due: DateTime(2026, 12, 22, 18), timed: true));
      expect(s.load().todos.single.title, 'Call Priya');
      s.putTodo(s.todos.single..done = true);
      expect(s.load().todos.single.done, true);
      s.removeTodo('1');
      expect(s.load().todos, isEmpty);
    });
  });
  group('batch two', () {
    test('a name they correct is learned, a rewritten sentence is not', () {
      expect(wordsLearned('Send the deck to Shreyas by Friday.', 'Send the deck to Shreyaas by Friday.').map((w) => '${w.heard}>${w.term}'), ['Shreyas>Shreyaas']);
      expect(wordsLearned('We use kubernetes now', 'We use Kubernetes now'), isEmpty);
      expect(wordsLearned('Deploy on gke today', 'Deploy on GKE today').map((w) => w.term), ['GKE']);
      expect(wordsLearned('I will call you later', 'Talk soon, I have a meeting at the moment'), isEmpty);
      expect(wordsLearned('Meet at the cafe', 'Meet at the cafe'), isEmpty);
    });
    test('stats count this week, the time saved and the streak', () {
      final now = DateTime(2026, 12, 22, 20);
      Entry e(int daysAgo, String text, double secs) => Entry(id: '$daysAgo$text', at: now.subtract(Duration(days: daysAgo, hours: 1)), text: text, secs: secs);
      final all = [e(0, List.filled(400, 'word').join(' '), 120), e(1, 'hi there', 2), e(2, 'more words', 2), e(4, 'old', 1), e(9, 'way back', 1)];
      final x = stats(all, now);
      expect([x.words, x.saved, x.streak], [405, 8, 3]);
      expect(stats([e(1, 'yesterday only', 2)], now).streak, 1);
      expect(stats([], now).streak, 0);
    });
    test('the journal prompt is the same all day and changes the next', () {
      expect(promptFor(DateTime(2026, 12, 22, 7)), promptFor(DateTime(2026, 12, 22, 23)));
      expect(promptFor(DateTime(2026, 12, 22)), isNot(promptFor(DateTime(2026, 12, 23))));
    });
    test('spoken edits change only what was selected, and need a key', () async {
      final real = generate;
      final s = Store(dir.path).load()..set('key', 'k');
      generate = (s, system, parts, {schema}) async {
        expect(system, startsWith('Change the text as the person asks'));
        expect('${(parts.single as Map)['text']}', allOf(contains('<text>\nsorry i cant come today\n</text>'), contains('What they said: make it polite')));
        return 'I’m sorry, I won’t be able to make it today.';
      };
      addTearDown(() => generate = real);
      expect((await answer('edit', {'dir': dir.path, 'text': 'sorry i cant come today', 'raw': 'make it polite'}))['text'], 'I’m sorry, I won’t be able to make it today.');
      expect((await answer('edit', {'dir': dir.path, 'text': 'x', 'raw': ''}))['note'], contains('didn’t hear'));
      s.set('key', '');
      expect((await answer('edit', {'dir': dir.path, 'text': 'x', 'raw': 'shorter'}))['note'], contains('Gemini key'));
    });
    test('the week in the journal is read back kindly, and only journal entries go', () async {
      final real = generate;
      final s = Store(dir.path).load()..set('key', 'k');
      s.put(Entry(id: '1', at: DateTime.now(), text: 'Good day at work #journal'));
      s.put(Entry(id: '2', at: DateTime.now(), text: 'Message to Ravi about lunch'));
      String sent = '';
      generate = (s, system, parts, {schema}) async { sent = '${(parts.single as Map)['text']}'; return 'A steady week.'; };
      addTearDown(() => generate = real);
      expect(await weekInReview(s), 'A steady week.');
      expect(sent, allOf(contains('Good day at work'), isNot(contains('Ravi'))));
      expect(journaledToday(s), true);
    });
  });
  group('offline mode', () {
    test('Gemini is never called, dictation is tidied on the phone, and the keyboard hears on the phone', () async {
      final real = generate;
      var called = false;
      generate = (s, system, parts, {schema}) async { called = true; return 'x'; };
      addTearDown(() => generate = real);
      final s = Store(dir.path).load()..set('key', 'k')..set('offline', true);
      final f = await finish(s, raw: 'um so uh lets meet at three', app: 'x', style: 'friendly');
      expect(called, false);
      expect(f.text, isNotEmpty);
      final about = await answer('about', {'dir': dir.path, 'app': 'x'});
      expect([about['key'], about['engine']], [false, 'device']);
      generate = real; // the real one is where offline mode stops Gemini
      expect((await answer('summarise', {'dir': dir.path, 'text': 'long'}))['note'], contains('Offline mode'));
      s.set('offline', false);
      expect(s.load().engine, 'live');
    });
    test('a meeting is written out on the phone, with no recap', () async {
      final s = Store(dir.path).load()..set('offline', true);
      File('${dir.path}/o.aac').writeAsBytesSync(List.filled(3000, 1));
      hearLocally = (s, path) async => ([const Line('', '0:00', 'We launch on Friday.'), const Line('', '0:04', 'Notes by tonight.')], '');
      addTearDown(() => hearLocally = null);
      s.putMeeting(Meeting(id: 'o', at: DateTime.now(), audio: '${dir.path}/o.aac', status: 'recorded'));
      await writeUp(s, 'o');
      final m = s.load().meeting('o')!;
      expect([m.status, m.lines.length, m.points.length], ['done', 2, 0]);
      expect(m.note, contains('on this phone'));
      hearLocally = (s, path) async => (<Line>[], 'This language isn’t on the phone yet.');
      s.putMeeting(m..lines = []..status = 'recorded');
      await writeUp(s, 'o');
      expect(s.load().meeting('o')!.note, contains('isn’t on the phone'));
    });
  });
  test('hashtags become tags', () {
    expect(hashtags('Idea for the app #Work #ideas, not#this'), ['work', 'ideas']);
    expect(Entry(id: '1', at: DateTime.now(), text: 'call back #family').tags, ['family']);
  });
  group('meetings', () {
    final real = generate, realUp = upload, realUn = unload;
    late Store s;
    final asked = <String>[], heard = <String>[], mimes = <String>[];
    setUp(() {
      asked.clear();
      heard..clear()..addAll(List.filled(2, '[0:01] Priya: We launch on Friday.\n[0:05] Speaker 2: I will write the notes.\nAnd send them tonight.'));
      s = Store(dir.path).load()..set('key', 'k');
      File('${dir.path}/m.aac').writeAsBytesSync(List.filled(4000, 1));
      upload = (s, path, mime) async => ('https://files/abc', 'files/abc');
      unload = (s, name) async { asked.add('deleted $name'); };
      generate = (s, system, parts, {schema}) async {
        asked.add(system);
        if (system.startsWith('You write out')) {
          expect(((parts.first as Map)['fileData'] as Map)['fileUri'], 'https://files/abc');
          mimes.add('${((parts.first as Map)['fileData'] as Map)['mimeType']}');
          expect('${(parts.last as Map)['text']}', contains('Transcribe all of it'));
          return heard.removeAt(0);
        }
        return '{"title":"Launch plan","points":["Launch is on Friday"],"decisions":["Launch Friday"],"actions":[{"text":"Write the notes","who":"Speaker 2"}]}';
      };
    });
    tearDown(() { generate = real; upload = realUp; unload = realUn; });
    test('a recording becomes a transcript with speakers and a recap, and leaves Gemini', () async {
      s.putMeeting(Meeting(id: 'm', at: DateTime.now(), audio: '${dir.path}/m.aac', status: 'recorded'));
      await writeUp(s, 'm');
      await Future<void>.delayed(Duration.zero);
      final m = s.load().meeting('m')!;
      expect([m.status, m.title, m.lines.first.who, m.points.single, m.actions.single.text], ['done', 'Launch plan', 'Priya', 'Launch is on Friday', 'Write the notes']);
      expect(asked, contains('deleted files/abc'));
      expect(m.writeUp, contains('Priya: We launch on Friday.'));
      expect(m.lines.last.text, 'I will write the notes. And send them tonight.');
    });
    test('turns are read with or without times, and loose lines join the turn before', () {
      final t = parseTurns('```\n[1:02:03] **Priya**: Hello there.\nSpeaker 2: Hi. At 3:30 we meet.\nstill talking\n```');
      expect([for (final l in t) '${l.at}|${l.who}|${l.text}'], ['1:02:03|Priya|Hello there.', '|Speaker 2|Hi. At 3:30 we meet. still talking']);
    });
    test('a transcript far too short for the recording is asked for again', () async {
      heard..clear()..addAll(['[0:00] Speaker 1: Okay.', List.generate(120, (i) => '[0:${(i % 60).toString().padLeft(2, '0')}] Speaker 1: We talked about item number $i today.').join('\n')]);
      s.putMeeting(Meeting(id: 'm', at: DateTime.now(), audio: '${dir.path}/m.aac', status: 'recorded', secs: 180));
      await writeUp(s, 'm');
      final m = s.load().meeting('m')!;
      expect(asked.where((a) => a.startsWith('You write out')).length, 2);
      expect(m.lines.length, 120);
      expect(m.note, isEmpty);
    });
    test('minutes, as text and as a document Word opens', () async {
      s.putMeeting(Meeting(id: 'm', at: DateTime(2026, 12, 22, 16, 5), audio: '${dir.path}/m.aac', status: 'recorded', secs: 125));
      await writeUp(s, 'm');
      generate = (s, system, parts, {schema}) async {
        expect(system, startsWith('Write formal minutes'));
        expect('${(parts.single as Map)['text']}', contains('Priya: We launch on Friday.'));
        return '{"attendees":["Priya","Speaker 2"],"purpose":"Plan the launch.","topics":[{"topic":"Launch date","notes":["Friday it is"]}],"decisions":["Launch Friday"],"actions":[{"task":"Send notes","owner":"Speaker 2","due":"tonight"}],"next":""}';
      };
      final x = await minutesFor(s, s.meeting('m')!);
      final m = s.load().meeting('m')!;
      expect(m.minutes!.topics.single.topic, 'Launch date');
      final t = minutesText(m, x);
      expect(t, allOf(contains('Date: 22 Dec 2026, 4:05 pm'), contains('Length: 2:05'), contains('1. Launch date'), contains('Send notes (owner: Speaker 2) (due: tonight)')));
      final r = minutesRtf(m, x);
      expect(r, allOf(startsWith(r'{\rtf1'), endsWith('}'), contains(r'\cell'), contains('Launch date')));
      expect(rtfText(r'a{b}\ ಕನ್ನಡ'), r'a\{b\}\\ \u3221?\u3240?\u3277?\u3240?\u3233?');
    });
    test('a speaker named once is named everywhere', () async {
      s.putMeeting(Meeting(id: 'm', at: DateTime.now(), audio: '${dir.path}/m.aac', status: 'recorded'));
      await writeUp(s, 'm');
      final m = s.load().meeting('m')!..minutes = Minutes(attendees: ['Speaker 2'], actions: [(task: 'Notes', owner: 'Speaker 2', due: '')]);
      m.rename('Speaker 2', 'Ravi');
      expect([m.lines.last.who, m.actions.single.who, m.minutes!.attendees.single, m.minutes!.actions.single.owner], ['Ravi', 'Ravi', 'Ravi', 'Ravi']);
      expect(m.speakers, ['Priya', 'Ravi']);
    });
    test('a shared voice note is written up as one, and questions are answered from what is kept', () async {
      heard..clear()..addAll(List.filled(2, '[0:00] Speaker 1: Can you pick up milk on the way home?'));
      File('${dir.path}/v.ogg').writeAsBytesSync(List.filled(3000, 1));
      final m = await bringIn(s, {'audio': '${dir.path}/v.ogg', 'mime': 'audio/ogg', 'secs': 6.0});
      expect(m!.voice, true);
      for (var i = 0; i < 50 && s.load().meeting(m.id)!.status != 'done'; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final v = s.load().meeting(m.id)!;
      expect(v.status, 'done');
      expect(asked.any((a) => a.startsWith('Summarise this voice message')), true);
      expect(mimes.last, 'audio/ogg');
      expect(askCorpus(s), allOf(contains('Voice note: Launch plan'), contains('pick up milk')));
      expect(await bringIn(s, {'failed': true}), isNull);
    });
    test('when Gemini fails, the recording is kept to try again', () async {
      generate = (s, system, parts, {schema}) async => throw const AiError('No connection.');
      s.putMeeting(Meeting(id: 'm', at: DateTime.now(), audio: '${dir.path}/m.aac', status: 'recorded'));
      await writeUp(s, 'm');
      final m = s.load().meeting('m')!;
      expect([m.status, m.note], ['failed', 'No connection.']);
      expect(File(m.audio).existsSync(), true);
    });
    test('summaries for reading aloud need a key', () async {
      expect((await answer('summarise', {'dir': dir.path, 'text': 'A long message'}))['text'], isNotEmpty);
      s.set('key', '');
      expect((await answer('summarise', {'dir': dir.path, 'text': 'A long message'}))['note'], contains('Gemini key'));
    });
  });
  test('a backup leaves out the key and puts everything back', () {
    final s = Store(dir.path).load()
      ..set('key', 'secret-key')
      ..addWord(const Word('Kubernetes', ''))
      ..addStyle('Mine', 'Be brief.');
    s.put(Entry(id: '1', at: DateTime.now(), raw: 'hi', text: 'Hi.', wav: '/x.wav'));
    final file = s.backup();
    expect(file.contains('secret-key'), false);
    expect(file.contains('/x.wav'), false);
    s.wipe();
    final t = Store(dir.path).load()..set('key', 'new-key');
    t.restore(file);
    t.load();
    expect([t.words.single.term, t.myStyles.single.name, t.history.single.text, t.key], ['Kubernetes', 'Mine', 'Hi.', 'new-key']);
    expect(() => t.restore('{"hello": 1}'), throwsFormatException);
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
      await t.tap(find.text('Meetings'));
      await t.pumpAndSettle();
      expect(find.text('Record a meeting'), findsOneWidget);
      await t.tap(find.text('To-dos'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Call Priya at 6');
      await t.tap(find.byTooltip('Add'));
      await t.pumpAndSettle();
      expect(s.load().todos.single.title, 'Call Priya');
      expect(find.text('Call Priya'), findsOneWidget);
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
      final page = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first;
      await t.scrollUntilVisible(find.text('Add style'), 400, scrollable: page);
      await t.scrollUntilVisible(find.text('Back up to a file'), 400, scrollable: page);
      await t.scrollUntilVisible(find.text('Delete everything'), 400, scrollable: page);
      expect(t.takeException(), isNull);
    });
  }
}
