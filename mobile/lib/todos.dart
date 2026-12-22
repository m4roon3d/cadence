// Spots things to do in what the person said, and works out real dates. A port of js/todos.js.
const _days = ['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday'];
const _nums = {'a': 1.0, 'an': 1.0, 'one': 1.0, 'two': 2.0, 'three': 3.0, 'four': 4.0, 'five': 5.0, 'six': 6.0, 'seven': 7.0, 'eight': 8.0, 'nine': 9.0, 'ten': 10.0, 'eleven': 11.0, 'twelve': 12.0, 'fifteen': 15.0, 'twenty': 20.0, 'thirty': 30.0, 'half an': .5};

class When {
  const When(this.due, this.timed, this.rest);
  final DateTime due;
  final bool timed;
  final String rest;
}

class Spotted {
  const Spotted(this.kind, this.title, this.who, this.due, this.timed, this.from);
  final String kind, title, who, from;
  final DateTime? due;
  final bool timed;
}

When? findWhen(String text, [DateTime? at]) {
  final now = at ?? DateTime.now(), t = text.toLowerCase(), js = now.weekday % 7;
  DateTime? d;
  var timed = false;
  final bits = <(int, int)>[];
  void hit(RegExp rx, bool Function(RegExpMatch m) fn) {
    final m = rx.firstMatch(t);
    if (m != null && fn(m)) bits.add((m.start, m.end));
  }

  hit(RegExp(r'\bin (half an|an?|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|\d+) (minutes?|mins?|hours?|hrs?|days?|weeks?)\b'), (m) {
    final k = _nums[m[1]] ?? double.parse(m[1]!), u = m[2]![0];
    if (u == 'm') {
      d = now.add(Duration(seconds: (k * 60).round()));
      timed = true;
    } else if (u == 'h') {
      d = now.add(Duration(minutes: (k * 60).round()));
      timed = true;
    } else {
      d = DateTime(now.year, now.month, now.day + (k * (u == 'w' ? 7 : 1)).round(), now.hour, now.minute);
    }
    return true;
  });
  if (d == null) {
    hit(RegExp(r'\b(?:(?:by|on|before|due) )?(day after tomorrow|today|tonight|tomorrow|eod|end of (?:the )?day|end of (?:the )?week|(?:(?:next|this|coming) )?(?:sunday|monday|tuesday|wednesday|thursday|friday|saturday)|next week)\b'), (m) {
      final w = m[1]!;
      var add = 0;
      if (w == 'day after tomorrow') {
        add = 2;
      } else if (w == 'tomorrow') {
        add = 1;
      } else if (w == 'next week') {
        add = 7;
      } else if (w.endsWith('week')) {
        add = (5 - js + 7) % 7;
      } else {
        final k = _days.indexWhere(w.endsWith);
        if (k >= 0) {
          add = (k - js + 7) % 7;
          if (add == 0) add = 7;
        } else if (w == 'tonight') {
          d = DateTime(now.year, now.month, now.day, 20);
          timed = true;
          return true;
        }
      }
      d = DateTime(now.year, now.month, now.day + add, now.hour, now.minute);
      return true;
    });
  }
  hit(RegExp(r"\b(?:(?:at|by|around) )?(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?|o'clock)(?![a-z])|\bat (\d{1,2})(?::(\d{2}))?\b(?!\s*(?:%|percent|people|items|rupees|kg|km))|\b(?:at )?(noon|midnight)\b"), (m) {
    var h = m[6] != null ? (m[6] == 'noon' ? 12 : 0) : int.parse(m[1] ?? m[4]!);
    final min = int.parse(m[2] ?? m[5] ?? '0');
    if (h > 23 || min > 59) return false;
    final ap = (m[3] ?? '').isEmpty ? '' : m[3]![0];
    if (ap == 'p' && h < 12) {
      h += 12;
    } else if (ap == 'a' && h == 12) {
      h = 0;
    } else if (m[6] == null && ap != 'a' && h > 0 && h < 8) {
      h += 12;
    }
    final had = d != null, b = d ?? now;
    d = DateTime(b.year, b.month, b.day, h, min);
    timed = true;
    if (!had && !d!.isAfter(now)) d = DateTime(b.year, b.month, b.day + 1, h, min);
    return true;
  });
  if (d == null) return null;
  if (!timed) d = DateTime(d!.year, d!.month, d!.day, 9);
  bits.sort((a, b) => b.$1.compareTo(a.$1));
  var rest = text;
  for (final (a, b) in bits) {
    if (b <= rest.length) rest = rest.substring(0, a) + rest.substring(b);
  }
  rest = rest.replaceAll(RegExp(r'\s+'), ' ').replaceAllMapped(RegExp(r'\s+([.,!?])'), (m) => m[1]!).replaceAll(RegExp(r'\s+(?:at|by|on|for|around)\s*(?=[.,!?]|$)', caseSensitive: false), '').trim();
  return When(d!, timed, rest);
}

const _name = r"([\p{Lu}][\p{L}'’-]+(?:\s+[\p{Lu}][\p{L}'’-]+)?)";

String _tidy(String s) {
  s = s.trim().replaceAll(RegExp(r'[,\s]+please[.!\s]*$', caseSensitive: false), '').replaceAll(RegExp(r'^[,.\s]+|[,.\s!]+$'), '');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// "Remind me to call Priya at 6" and the like. Null when there is nothing to do in it.
Spotted? findTodo(String text, [DateTime? now]) {
  if (text.length < 8) return null;
  for (final s in text.split(RegExp(r'(?<=[.!?])\s+|\n+'))) {
    Spotted? make(String kind, String body, [String who = '']) {
      final w = findWhen(body, now), title = _tidy(w?.rest ?? body);
      return title.length > 1 ? Spotted(kind, title, who, w?.due, w?.timed ?? false, s.trim()) : null;
    }

    RegExpMatch? m;
    if ((m = RegExp(r'\b(?:schedule|book|set up|arrange)\s+(?:an?\s+|the\s+)?(?:(\d+)[\s-]*(?:minutes?|mins?|m)\s+)?(meeting|call|sync|catch[ -]?up|appointment|demo|review|interview|lunch|dinner|coffee)\b\s*(.*)$', caseSensitive: false).firstMatch(s)) != null && !RegExp(r"\b(?:did|didn't|was|were|had|already)\b", caseSensitive: false).hasMatch(s)) {
      final who = RegExp('\\bwith\\s+$_name', unicode: true).firstMatch(m![3]!);
      var name = who?[1] ?? '';
      if (RegExp(r'^(?:Mon|Tues|Wednes|Thurs|Fri|Satur|Sun)day$').hasMatch(name.split(' ').last)) name = name.split(' ').sublist(0, name.split(' ').length - 1).join(' ');
      return make('event', '${_tidy(m[2]!)} ${m[3]}', name);
    }
    if ((m = RegExp(r"\b(?:remind me|remember|don't let me forget|note to self)[,:]?\s+(?:to\s+|that\s+|about\s+)?(.+)$", caseSensitive: false).firstMatch(s)) != null && !RegExp(r"\b(?:do|did|can't|cannot) (?:you|i|we)? ?remember\b|^i remember\b", caseSensitive: false).hasMatch(s)) return make('task', m![1]!);
    if ((m = RegExp(r'\b(?:i|we) (?:need|have) to (?:remember|not forget) to (.+)$', caseSensitive: false).firstMatch(s)) != null || (m = RegExp(r'^(?:to ?do|task)[,: ]+(.+)$', caseSensitive: false).firstMatch(s)) != null) return make('task', m![1]!);
  }
  return null;
}

String whenText(DateTime d, bool timed, [DateTime? at]) {
  final now = at ?? DateTime.now(), days = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inHours ~/ 24;
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final day = days == 0 ? 'Today' : days == 1 ? 'Tomorrow' : days == -1 ? 'Yesterday' : days > 1 && days < 7 ? w[d.weekday - 1] : '${d.day} ${m[d.month - 1]}';
  if (!timed) return day;
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$day, $h${d.minute == 0 ? '' : ':${d.minute.toString().padLeft(2, '0')}'} ${d.hour < 12 ? 'am' : 'pm'}';
}
