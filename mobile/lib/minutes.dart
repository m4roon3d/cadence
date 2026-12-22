// Minutes, follow-up emails and questions across meetings. All from transcripts that are already on the phone.
import 'dart:convert';

import 'brain.dart';
import 'store.dart';

String _transcriptOf(Meeting m) => m.lines.map((l) => '${l.at.isEmpty ? '' : '[${l.at}] '}${l.who.isEmpty ? '' : '${l.who}: '}${l.text}').join('\n');

/// Formal minutes from the transcript. Kept on the meeting.
Future<Minutes> minutesFor(Store s, Meeting m) async {
  final r = jsonDecode(await generate(s, 'Write formal minutes of this meeting from its transcript. Use only what is in the transcript; never invent names, dates or numbers. "attendees" are the people who spoke or were named as present. "purpose" is one sentence. "topics" are the subjects discussed, in order, each with short factual notes on what was said. "decisions" are what was agreed. "actions" are tasks with their "owner" (a name from the transcript, or empty) and "due" (as said, such as "Friday", or empty). "next" is when they meet next, or empty. Write in the main language of the transcript.', [
    {'text': '${m.people.isEmpty ? '' : 'Invited: ${m.people.map((p) => p.name).join(', ')}\n'}<transcript>\n${_transcriptOf(m)}\n</transcript>'},
  ], schema: {
    'type': 'OBJECT',
    'properties': {
      'attendees': {'type': 'ARRAY', 'items': {'type': 'STRING'}},
      'purpose': {'type': 'STRING'},
      'topics': {'type': 'ARRAY', 'items': {'type': 'OBJECT', 'properties': {'topic': {'type': 'STRING'}, 'notes': {'type': 'ARRAY', 'items': {'type': 'STRING'}}}, 'required': ['topic', 'notes']}},
      'decisions': {'type': 'ARRAY', 'items': {'type': 'STRING'}},
      'actions': {'type': 'ARRAY', 'items': {'type': 'OBJECT', 'properties': {'task': {'type': 'STRING'}, 'owner': {'type': 'STRING'}, 'due': {'type': 'STRING'}}, 'required': ['task']}},
      'next': {'type': 'STRING'},
    },
    'required': ['attendees', 'purpose', 'topics', 'decisions', 'actions', 'next'],
  }));
  final x = Minutes.from(Map<String, dynamic>.from(r as Map));
  s.putMeeting((s.load().meeting(m.id) ?? m)..minutes = x);
  return x;
}

String dateText(DateTime d) {
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${d.day} ${mo[d.month - 1]} ${d.year}, $h:${'${d.minute}'.padLeft(2, '0')} ${d.hour < 12 ? 'am' : 'pm'}';
}

/// The minutes as plain text, for a chat or an email.
String minutesText(Meeting m, Minutes x) => [
      'Minutes: ${m.name}',
      ['Date: ${dateText(m.at)}', if (m.secs > 0) 'Length: ${clockText(m.secs)}'].join('\n'),
      if (x.attendees.isNotEmpty) 'Attendees: ${x.attendees.join(', ')}',
      if (x.purpose.isNotEmpty) 'Purpose: ${x.purpose}',
      for (final (i, t) in x.topics.indexed) '${i + 1}. ${t.topic}\n${t.notes.map((n) => '   • $n').join('\n')}',
      if (x.decisions.isNotEmpty) 'Decisions\n${x.decisions.map((d) => '• $d').join('\n')}',
      if (x.actions.isNotEmpty) 'Action items\n${x.actions.map((a) => '• ${a.task}${a.owner.isEmpty ? '' : ' (owner: ${a.owner})'}${a.due.isEmpty ? '' : ' (due: ${a.due})'}').join('\n')}',
      if (x.next.isNotEmpty) 'Next meeting: ${x.next}',
    ].join('\n\n');

String rtfText(String t) {
  final b = StringBuffer();
  for (final c in t.runes) {
    if (c == 0x5C || c == 0x7B || c == 0x7D) {
      b.write('\\${String.fromCharCode(c)}');
    } else if (c == 0x0A) {
      b.write('\\line ');
    } else if (c < 0x80) {
      b.writeCharCode(c);
    } else {
      for (final u in String.fromCharCode(c).codeUnits) {
        b.write('\\u${u > 32767 ? u - 65536 : u}?');
      }
    }
  }
  return b.toString();
}

/// The minutes as a document that Word and Google Docs open.
String minutesRtf(Meeting m, Minutes x) {
  final b = StringBuffer(r'{\rtf1\ansi\ansicpg1252\deff0{\fonttbl{\f0\fswiss Calibri;}}\f0\fs22\sa120 ');
  void head(String t, [int size = 28]) => b.write('{\\b\\fs$size ${rtfText(t)}}\\par ');
  void line(String t) => b.write('${rtfText(t)}\\par ');
  void bullet(String t) => b.write('{\\li360\\fi-200 \\u8226? ${rtfText(t)}\\par}');
  head('Minutes: ${m.name}', 36);
  line('Date: ${dateText(m.at)}${m.secs > 0 ? '    Length: ${clockText(m.secs)}' : ''}');
  if (x.attendees.isNotEmpty) line('Attendees: ${x.attendees.join(', ')}');
  if (x.purpose.isNotEmpty) line('Purpose: ${x.purpose}');
  if (x.topics.isNotEmpty) head('Discussion');
  for (final (i, t) in x.topics.indexed) {
    b.write('{\\b ${rtfText('${i + 1}. ${t.topic}')}}\\par ');
    t.notes.forEach(bullet);
  }
  if (x.decisions.isNotEmpty) {
    head('Decisions');
    x.decisions.forEach(bullet);
  }
  if (x.actions.isNotEmpty) {
    head('Action items');
    const row = r'\trowd\trgaph100\cellx4600\cellx6800\cellx9000 ';
    b.write('$row\\intbl{\\b Task}\\cell \\intbl{\\b Owner}\\cell \\intbl{\\b Due}\\cell\\row ');
    for (final a in x.actions) {
      b.write('$row\\intbl ${rtfText(a.task)}\\cell \\intbl ${rtfText(a.owner)}\\cell \\intbl ${rtfText(a.due)}\\cell\\row ');
    }
    b.write(r'\pard\sa120 ');
  }
  if (x.next.isNotEmpty) line('Next meeting: ${x.next}');
  b.write('}');
  return b.toString();
}

/// A thank-you email with the recap, written as the person who recorded it.
Future<({String subject, String body})> followUp(Store s, Meeting m) async {
  final x = m.minutes;
  final r = jsonDecode(await generate(s, 'Write a short follow-up email from the person who recorded this meeting to the people in it. Thank them briefly, recap what was decided, and list the action items with who owns each. Use only what is in the notes. Plain text, no markdown. Sign off without a name. Write in the main language of the meeting.', [
    {'text': 'Meeting: ${m.name}\nSummary: ${m.points.join(' ')}\nDecisions: ${m.decisions.join('; ')}\nActions: ${m.actions.map((a) => '${a.text}${a.who.isEmpty ? '' : ' (${a.who})'}').join('; ')}${x == null ? '' : '\n\n${minutesText(m, x)}'}'},
  ], schema: {
    'type': 'OBJECT',
    'properties': {'subject': {'type': 'STRING'}, 'body': {'type': 'STRING'}},
    'required': ['subject', 'body'],
  })) as Map;
  return (subject: '${r['subject'] ?? ''}'.trim(), body: '${r['body'] ?? ''}'.trim());
}

/// What a question is answered from: meetings first, newest first, then notes, within a size limit.
String askCorpus(Store s, {int limit = 600000}) {
  final b = StringBuffer();
  for (final m in s.meetings.where((m) => m.status == 'done')) {
    final part = '### ${m.voice ? 'Voice note' : 'Meeting'}: ${m.name} (${dateText(m.at)})\n${m.points.isEmpty ? '' : 'Summary: ${m.points.join(' ')}\n'}${_transcriptOf(m)}\n\n';
    if (b.length + part.length > limit) break;
    b.write(part);
  }
  for (final e in s.history.where((e) => e.failed.isEmpty)) {
    final part = '### Note (${dateText(e.at)})${e.tags.isEmpty ? '' : ' ${e.tags.map((t) => '#$t').join(' ')}'}\n${e.text}\n\n';
    if (b.length + part.length > limit) break;
    b.write(part);
  }
  return b.toString();
}

/// Answers a question from the person's own meetings and notes.
Future<String> askRecords(Store s, String question) async {
  final corpus = askCorpus(s);
  if (corpus.trim().isEmpty) return 'There are no meetings or notes to look through yet.';
  return generate(s, 'Answer the question using only the meetings, voice notes and notes below, which belong to the person asking. Be brief and direct. After each fact, say where it came from in brackets, like (Launch plan, 22 Dec). If the answer is not there, say you could not find it. Plain text, no markdown. Answer in the language of the question.', [
    {'text': '<records>\n$corpus</records>\n\nQuestion: $question'},
  ]);
}
