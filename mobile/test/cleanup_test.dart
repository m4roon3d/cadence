import 'package:cadence/cleanup.dart';
import 'package:cadence/roman.dart';
import 'package:flutter_test/flutter_test.dart';

const words = [Word('Supabase', 'super base'), Word('Cloudflare', 'cloud flare')];
const snippets = [Snippet('my calendar link', 'https://cal.com/r/30min'), Snippet('price line', r'It costs $1 & $& more'), Snippet('email signature', 'Best regards,\nRamanaa')];

void group_(String name, Map<String, String> rows, {String tone = 'casual', bool code = false}) => test(name, () {
      rows.forEach((said, written) => expect(cleanUp(said, words: words, snippets: snippets, tone: tone, code: code), written, reason: said));
    });

void main() {
  group_('meaning is never changed', {
    'it actually works really well now': 'It actually works really well now.',
    'the trial period ends friday': 'The trial period ends Friday.',
    'use a comma separated list': 'Use a comma separated list.',
    'i am sorry i mean it': 'I am sorry I mean it.',
    'there is no wait time today': 'There is no wait time today.',
    'actually no one came': 'Actually no one came.',
    'i like you know who': 'I like you know who.',
    'the first time i went and the second time i stayed': 'The first time I went and the second time I stayed.',
    'version 2 actually shipped 3 fixes': 'Version 2 actually shipped 3 fixes.',
    'he lets me go and im glad it dont hurt': "He lets me go and I'm glad it don't hurt.",
    'i had had enough and that that was it': 'I had had enough and that that was it.',
  });
  group_('fillers', {'um hey team uh lets begin': "Hey team let's begin.", 'i was, like, done': 'I was done.', 'the the plan is is ready': 'The plan is ready.', 'my umbrella and the summer album': 'My umbrella and the summer album.'});
  group_('corrections', {
    'lets meet at 2 pm actually 3 pm tomorrow': "Let's meet at 3 pm tomorrow.",
    'meet at 2 pm tomorrow actually 3 pm': 'Meet at 3 pm tomorrow.',
    'kal 5 pm actually 6 pm milte hain': 'Kal 6 pm milte hain.',
    'see you tuesday no wait wednesday': 'See you Wednesday.',
    'send the report to priya no wait to rahul': 'Send the report to rahul.',
    'please call priya no wait rahul': 'Please call rahul.',
    'it costs 500 sorry 600 rupees': 'It costs 600 rupees.',
    'come at 7 actually 8 pm': 'Come at 8 pm.',
    'i can do it no wait i cannot do it': 'I cannot do it.',
    'Buy milk. call mom scratch that call dad': 'Buy milk. Call dad.',
  });
  group_('punctuation', {'hi team new paragraph see you there': 'Hi team,\n\nSee you there.', 'are you coming question mark': 'Are you coming?', 'great work period': 'Great work.', 'buy milk comma eggs comma and bread period': 'Buy milk, eggs, and bread.', 'can you send it today': 'Can you send it today?', 'when you arrive call me': 'When you arrive call me.'});
  group_('lists', {
    'priorities 1. ship 12 builds 2. fix 3 bugs 3. rest': 'Priorities:\n1. Ship 12 builds\n2. Fix 3 bugs\n3. Rest',
    'we need number one a designer number two a budget and number three time': 'We need:\n1. A designer\n2. A budget\n3. Time',
    'first open the app second tap the mic and third talk': '1. Open the app\n2. Tap the mic\n3. Talk',
  });
  group_('words and snippets', {'move super base to cloud flare': 'Move Supabase to Cloudflare.', 'book here my calendar link': 'Book here https://cal.com/r/30min', 'price line': r'It costs $1 & $& more', 'thanks for today new paragraph email signature': 'Thanks for today.\n\nBest regards,\nRamanaa'});
  group_('code', {'rename camel case get user profile in the module and snake case max retry count for super base': 'Rename getUserProfile in the module and max_retry_count for Supabase.'}, code: true);
  group_('formal', {"hey team i'm late and can't join": 'Hello team I am late and cannot join.'}, tone: 'formal');
  group_('relaxed', {'Hey I am on my way': 'hey i am on my way'}, tone: 'relaxed');
  test('hindi and kannada', () {
    expect(toRoman('कल मिलते हैं कॉफी के लिए'), 'kal milte hain kophi ke liye');
    expect(toRoman('आज शाम ठीक है'), 'aaj shaam theek hai');
    expect(toRoman('ನಾನು ಬರುತ್ತೇನೆ'), 'naanu baruttene');
    expect(cleanUp('कल मिलते हैं'), 'कल मिलते हैं।');
  });
  test('odd input never crashes', () {
    for (final x in [null, '', '   ', '...', '😀', 'um', '\uE0000\uE001', 'a' * 5000]) { cleanUp(x); }
  });
}
