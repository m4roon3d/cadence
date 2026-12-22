// A voice journal and the numbers behind your dictation. Shared logic, so the iPhone version can use it.
import 'brain.dart';
import 'store.dart';

/// One prompt a day, the same all day.
const prompts = [
  'What went well today?',
  'What took most of your energy today?',
  'Who made your day better, and how?',
  'What are you looking forward to this week?',
  'What did you learn today?',
  'What is on your mind right now?',
  'What would make tomorrow a good day?',
  'What did you put off today, and why?',
  'What made you laugh recently?',
  'What are you grateful for today?',
  'What decision are you weighing at the moment?',
  'How did you look after yourself today?',
  'What surprised you today?',
  'What would you tell yourself from a year ago?',
];

String promptFor(DateTime d) => prompts[DateTime(d.year, d.month, d.day).difference(DateTime(2026)).inDays % prompts.length];

List<Entry> journalEntries(Store s, {int days = 7, DateTime? now}) {
  final since = (now ?? DateTime.now()).subtract(Duration(days: days));
  return [for (final e in s.history) if (e.tags.contains('journal') && e.at.isAfter(since) && e.failed.isEmpty) e];
}

bool journaledToday(Store s, [DateTime? now]) {
  final n = now ?? DateTime.now();
  return s.history.any((e) => e.tags.contains('journal') && e.at.year == n.year && e.at.month == n.month && e.at.day == n.day);
}

/// A short, kind look back at the week's journal.
Future<String> weekInReview(Store s) {
  final week = journalEntries(s);
  if (week.isEmpty) return Future.value('There are no journal entries from the last seven days yet.');
  return generate(s, 'These are someone\'s own voice journal entries from the past week. Write them a short, warm look back, speaking to them as "you": the main themes, a high point, what was hard, and one thing that came up more than once. Four to six sentences. Only use what they said. Do not diagnose, label feelings they did not name, or give advice. Plain text. Use the language they wrote in.', [
    {'text': week.reversed.map((e) => '${dayLabel(e.at)}: ${e.text}').join('\n\n')},
  ]);
}

String dayLabel(DateTime d) => const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d.weekday - 1];

/// Words spoken in the last seven days, minutes saved against typing at 40 words a minute, and days in a row with dictation.
({int words, int saved, int streak}) stats(List<Entry> all, [DateTime? at]) {
  final now = at ?? DateTime.now(), today = DateTime(now.year, now.month, now.day);
  final week = all.where((e) => e.failed.isEmpty && now.difference(e.at).inDays < 7);
  final words = week.fold(0, (n, e) => n + e.words);
  final spoke = week.fold(0.0, (n, e) => n + e.secs);
  final saved = (words / 40 - spoke / 60).round();
  final days = {for (final e in all) if (e.failed.isEmpty) DateTime(e.at.year, e.at.month, e.at.day)};
  var day = days.contains(today) ? today : today.subtract(const Duration(days: 1));
  var streak = 0;
  while (days.contains(day)) {
    streak++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return (words: words, saved: saved < 0 ? 0 : saved, streak: streak);
}
