import test from 'node:test'; import assert from 'node:assert/strict';
import { cleanUp, diffWords, findCorrection } from '../js/cleanup.js'; import { toRoman } from '../js/roman.js';
const D = [{ term: 'Supabase', heard: 'super base' }, { term: 'Cloudflare', heard: 'cloud flare' }, { term: 'Wispr Flow', heard: 'whisper flow' }];
const S = [{ cue: 'my calendar link', text: 'https://cal.com/r/30min' }, { cue: 'price line', text: 'It costs $1 & $& more' }, { cue: 'email signature', text: 'Best regards,\nRamanaa' }];
const F = ['src/App.tsx', 'api/auth.py', 'components/FlowBar.tsx'];
const c = (t, o = {}) => cleanUp(t, { dictionary: D, snippets: S, ...o }).text;
const T = (name, rows, o) => test(name, () => rows.forEach(([i, e]) => assert.equal(c(i, o), e, i)));

T('meaning is never changed (every one of these broke in the first version)', [
  ['it actually works really well now', 'It actually works really well now.'],
  ['the trial period ends friday', 'The trial period ends Friday.'],
  ['use a comma separated list', 'Use a comma separated list.'],
  ['i am sorry i mean it', 'I am sorry I mean it.'],
  ['there is no wait time today', 'There is no wait time today.'],
  ['i actually like this one', 'I actually like this one.'],
  ['actually no one came', 'Actually no one came.'],
  ['i like you know who', 'I like you know who.'],
  ['we had two no three meetings', 'We had three meetings.'],
  ['the first time i went and the second time i stayed', 'The first time I went and the second time I stayed.'],
  ['sorry for the delay on friday', 'Sorry for the delay on Friday.'],
  ['version 2 actually shipped 3 fixes', 'Version 2 actually shipped 3 fixes.'],
  ['he lets me go and im glad it dont hurt', "He lets me go and I'm glad it don't hurt."],
  ['i had had enough and that that was it', 'I had had enough and that that was it.'],
]);
T('fillers', [
  ['um hey team uh lets begin', "Hey team let's begin."], ['i was, like, done', 'I was done.'], ['the the plan is is ready', 'The plan is ready.'],
  ['my umbrella and the summer album', 'My umbrella and the summer album.'], ['so i went to the, um, shop', 'So I went to the shop.'],
]);
T('self-correction', [
  ['lets meet at 2 pm actually 3 pm tomorrow', "Let's meet at 3 pm tomorrow."], ['meet at 2 pm tomorrow actually 3 pm', 'Meet at 3 pm tomorrow.'],
  ['kal 5 pm actually 6 pm milte hain', 'Kal 6 pm milte hain.'], ['see you tuesday no wait wednesday', 'See you Wednesday.'],
  ['send the report to priya no wait to rahul', 'Send the report to rahul.'], ['call priya no wait rahul', 'Call priya no wait rahul.'],
  ['please call priya no wait rahul', 'Please call rahul.'], ['it costs 500 sorry 600 rupees', 'It costs 600 rupees.'], ['come at 7 actually 8 pm', 'Come at 8 pm.'],
  ['i can do it no wait i cannot do it', 'I cannot do it.'], ['Buy milk. call mom scratch that call dad', 'Buy milk. Call dad.'],
]);
T('spoken punctuation', [
  ['hi team new paragraph see you there', 'Hi team,\n\nSee you there.'], ['are you coming question mark', 'Are you coming?'], ['great work period', 'Great work.'],
  ['buy milk comma eggs comma and bread period', 'Buy milk, eggs, and bread.'], ['can you send it today', 'Can you send it today?'], ['when you arrive call me', 'When you arrive call me.'],
]);
T('lists', [
  ['priorities 1. ship 12 builds 2. fix 3 bugs 3. rest', 'Priorities:\n1. Ship 12 builds\n2. Fix 3 bugs\n3. Rest'],
  ['we need number one a designer number two a budget and number three time', 'We need:\n1. A designer\n2. A budget\n3. Time'],
  ['first open the app second tap the mic and third talk', '1. Open the app\n2. Tap the mic\n3. Talk'],
]);
T('dictionary and snippets', [
  ['move super base to cloud flare', 'Move Supabase to Cloudflare.'], ['book here my calendar link', 'Book here https://cal.com/r/30min'], ['price line', 'It costs $1 & $& more'],
  ['thanks for today new paragraph email signature', 'Thanks for today.\n\nBest regards,\nRamanaa'],
]);
T('code', [['refactor camel case get user profile in app tsx and update snake case max retry count for super base', 'Refactor getUserProfile in @src/App.tsx and update max_retry_count for Supabase.'],
  ['check auth dot py and flow bar tsx', 'Check @api/auth.py and @components/FlowBar.tsx.'], ['rename camel case get user profile in the module and snake case max retry count', 'Rename getUserProfile in the module and max_retry_count.'], ['add constant case api base url end here', 'Add API_BASE_URL here.']], { code: true, files: F });
T('formal', [["hey team i'm late and can't join", 'Hello team I am late and cannot join.']], { tone: 'formal' });
T('relaxed', [['Hey I am on my way', 'hey i am on my way']], { tone: 'relaxed' });
test('hindi and kannada', () => {
  assert.equal(toRoman('कल मिलते हैं कॉफी के लिए'), 'kal milte hain kophi ke liye'); assert.equal(toRoman('आज शाम ठीक है'), 'aaj shaam theek hai');
  assert.equal(toRoman('ನಾನು ಬರುತ್ತೇನೆ'), 'naanu baruttene'); assert.equal(c('कल मिलते हैं'), 'कल मिलते हैं।');
  assert.equal(cleanUp('यह सुपर है', { dictionary: [{ term: 'पर', heard: 'पर' }] }).text, 'यह सुपर है।');
});
test('learning from edits', () => {
  assert.deepEqual(findCorrection('Move super base now', 'Move Supabase now'), { heard: 'super base', term: 'Supabase' });
  assert.deepEqual(findCorrection('Ask Ramana today.', 'Ask Ramanaa today.'), { heard: 'Ramana', term: 'Ramanaa' });
  assert.equal(findCorrection('I will come today', 'I will come tomorrow'), null); assert.equal(findCorrection('Hello there', 'Hello there my friend and more'), null);
});
test('diff', () => assert.deepEqual(diffWords('um hi all', 'Hi all.').map(x => x.t), ['del', 'same']));
test('odd input', () => { for (const x of ['', '   ', null, undefined, '...', '😀', 'um', '\uE0000\uE001', 'a'.repeat(5000)]) cleanUp(x); });
test('long input is quick', () => { const t = 'um so we meet at 2 pm actually 3 pm and the the plan is fine comma ok '.repeat(300), s = Date.now(); cleanUp(t, { dictionary: D, snippets: S }); assert.ok(Date.now() - s < 1500, `${Date.now() - s}ms`); });
