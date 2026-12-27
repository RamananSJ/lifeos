import 'format.dart';
import 'recurrence.dart';

enum CaptureType { task, pay, receive, expense, note, date, inbox }

class Capture {
  Capture(this.raw);
  final String raw;
  CaptureType type = CaptureType.inbox;
  String title = '';
  DateTime? day;
  int? minute;
  int? amount;
  String? person;
  Rule? rule;
  String dateType = 'custom';
}

const _months = 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec';
const _monthWord =
    '(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';
const _dayWord = '(mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?';
const _money = r'\b(pay|paid|spent|owes?|bill|rent|emi|lent|borrowed|fees?|subscription|recharge|bought)\b';
const _verbs =
    r'^(buy|call|complete|finish|do|send|submit|book|clean|email|mail|message|text|fix|get|go|meet|pick|plan|read|renew|'
    r'reply|return|review|schedule|start|update|visit|watch|write|check|cancel|order|follow|prepare|ask|remind me to|remind me|wash|take|make)\b';

/// Reads one line of typed text into a proposed record, entirely in the app.
/// Text with no clear meaning stays an Inbox item.
Capture parseCapture(String raw, DateTime now, [List<String> people = const []]) {
  final c = Capture(raw.trim());
  final today = dateOnly(now);
  var s = ' ${raw.trim()} ';

  RegExpMatch? take(String pattern) {
    final m = RegExp(pattern, caseSensitive: false).firstMatch(s);
    if (m != null) s = s.replaceRange(m.start, m.end, ' ');
    return m;
  }

  bool has(String pattern) => RegExp(pattern, caseSensitive: false).hasMatch(raw);
  int weekday(String w) => ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'].indexOf(w.toLowerCase().substring(0, 3)) + 1;
  DateTime? valid(int y, int m, int d) => m >= 1 && m <= 12 && d >= 1 && d <= lastDayOf(y, m) ? DateTime(y, m, d) : null;
  DateTime? upcoming(int m, int d, String? year) {
    if (year != null) return valid(year.length == 2 ? 2000 + int.parse(year) : int.parse(year), m, d);
    for (var y = today.year; y < today.year + 5; y++) {
      final date = valid(y, m, d);
      if (date != null && !date.isBefore(today)) return date;
    }
    return null;
  }

  // Notes keep their text untouched.
  if (RegExp(r'^\s*(note|idea|app idea)\b\s*[:\-]', caseSensitive: false).hasMatch(raw)) {
    return c
      ..type = CaptureType.note
      ..title = raw.trim();
  }

  // Repeats.
  Freq? freq;
  var interval = 1;
  var weekdays = <int>[];
  if (take('\\bevery\\s+$_dayWord\\b') case final m?) {
    freq = Freq.weekly;
    weekdays = [weekday(m[1]!)];
  } else if (take(r'\bevery\s+(?:(\d{1,2})\s+)?(day|week|month|year)s?\b') case final m?) {
    freq = {'day': Freq.daily, 'week': Freq.weekly, 'month': Freq.monthly, 'year': Freq.yearly}[m[2]!.toLowerCase()];
    interval = int.parse(m[1] ?? '1').clamp(1, 99);
  } else if (take(r'\b(daily|weekly|monthly|yearly|annually)\b') case final m?) {
    freq = {'daily': Freq.daily, 'weekly': Freq.weekly, 'monthly': Freq.monthly}[m[1]!.toLowerCase()] ?? Freq.yearly;
  }

  // Dates.
  const on = r'\b(?:(?:on|by|before|due)\s+)?(?:the\s+)?';
  if (take('$on(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?$_monthWord\\b(?:,?\\s+(\\d{4}))?') case final m?) {
    c.day = upcoming(_months.split('|').indexOf(m[2]!.toLowerCase().substring(0, 3)) + 1, int.parse(m[1]!), m[3]);
  } else if (take('$on$_monthWord\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?:,?\\s+(\\d{4}))?') case final m?) {
    c.day = upcoming(_months.split('|').indexOf(m[1]!.toLowerCase().substring(0, 3)) + 1, int.parse(m[2]!), m[3]);
  } else if (take('$on(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?\\b') case final m?) {
    c.day = upcoming(int.parse(m[2]!), int.parse(m[1]!), m[3]);
  } else if (take(r'\bday after tomorrow\b') != null) {
    c.day = addDays(today, 2);
  } else if (take('$on(?:tomorrow|tmrw|tmr)\\b') != null) {
    c.day = addDays(today, 1);
  } else if (take('$on(today|tonight)\\b') case final m?) {
    c.day = today;
    if (m[1]!.toLowerCase() == 'tonight') c.minute = 20 * 60;
  } else if (take(r'\bin\s+(\d{1,3})\s+(day|week|month)s?\b') case final m?) {
    final n = int.parse(m[1]!);
    c.day = switch (m[2]!.toLowerCase()) {
      'day' => addDays(today, n),
      'week' => addDays(today, n * 7),
      _ => DateTime(today.year, today.month + n, today.day.clamp(1, lastDayOf(today.year, today.month + n))),
    };
  } else if (take('\\b(?:on\\s+|by\\s+|this\\s+|next\\s+)$_dayWord\\b') case final m?) {
    final ahead = (weekday(m[1]!) - today.weekday) % 7;
    c.day = addDays(today, ahead == 0 ? 7 : ahead);
  } else if (take(r'\b(?:on|by)\s+(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?\b(?!\s*(?::|am|pm))') case final m?) {
    final d = int.parse(m[1]!);
    if (d >= 1 && d <= 31) {
      DateTime inMonth(int offset) {
        final f = DateTime(today.year, today.month + offset);
        return DateTime(f.year, f.month, d.clamp(1, lastDayOf(f.year, f.month)));
      }
      c.day = inMonth(0).isBefore(today) ? inMonth(1) : inMonth(0);
    }
  }

  // Times.
  if (take(r'\b(?:at\s+)?(1[0-2]|0?[1-9])(?:[:.]([0-5]\d))?\s*(am|pm)\b') case final m?) {
    c.minute = (int.parse(m[1]!) % 12 + (m[3]!.toLowerCase() == 'pm' ? 12 : 0)) * 60 + int.parse(m[2] ?? '0');
  } else if (take(r'\b(?:at\s+)?([01]?\d|2[0-3]):([0-5]\d)\b') case final m?) {
    c.minute = int.parse(m[1]!) * 60 + int.parse(m[2]!);
  }
  if (c.minute != null && c.day == null && freq == null) {
    c.day = c.minute! > now.hour * 60 + now.minute ? today : addDays(today, 1);
  }

  // Amounts: a currency sign, or a bare number beside a money word.
  const number = r'(\d[\d,]*(?:\.\d{1,2})?)\s*(k\b)?';
  final money = take('(?:₹|\\brs\\.?|\\binr)\\s*$number') ??
      take('\\b$number\\s*(?:rupees|rs|inr)\\b') ??
      (has(_money) ? take('\\b$number(?![\\w/:])') : null);
  if (money != null) {
    final value = parseMoney(money[1]!);
    c.amount = value == null || value == 0 ? null : value * (money[2] == null ? 1 : 1000);
  }

  // What kind of record is it?
  if (c.amount != null && take(r'^\s*(.{1,40}?)\s+owes?\s+me\b') != null) {
    c.type = CaptureType.receive;
    c.person = RegExp(r'^\s*(.{1,40}?)\s+owes?\s+me\b', caseSensitive: false).firstMatch(raw)![1];
  } else if (c.amount != null) {
    final m = RegExp(r"\b(?:i\s+)?(owe|lent|borrowed(?:\s+from)?)\s+([A-Z]\w*)", caseSensitive: false).firstMatch(s);
    if (m != null) {
      final lent = m[1]!.toLowerCase() == 'lent';
      c.type = lent ? CaptureType.receive : CaptureType.pay;
      if (m[2]!.toLowerCase() != 'from') c.person = m[2];
      s = s.replaceRange(m.start, m.end, ' ');
    } else {
      c.type = has(r'\b(spent|paid|bought)\b') ? CaptureType.expense : CaptureType.pay;
      take(r'^\s*(pay|paid|spent|bought)\b');
    }
  } else if (has(r'\b(birthday|bday|anniversary)\b') && c.day != null) {
    c.type = CaptureType.date;
    c.dateType = has('anniversary') ? 'anniversary' : 'birthday';
    freq = null;
  } else if (c.day != null || c.minute != null || freq != null || has(_verbs)) {
    c.type = CaptureType.task;
    take(r'^\s*remind me(?:\s+to)?\b');
  }

  if (freq != null) {
    var start = c.day ?? today;
    if (weekdays.isNotEmpty) start = addDays(start, (weekdays.first - start.weekday) % 7);
    c.day = start;
    c.rule = Rule(freq: freq, start: start, interval: interval, weekdays: weekdays);
  }
  c.person ??= people.where((p) => has('\\b${RegExp.escape(p)}\\b')).firstOrNull;

  var title = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  title = title
      .replaceAll(RegExp(r'^(?:for|on|to|at|by|of)\s+', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+(?:for|on|at|by|to|from|in|due|of)$', caseSensitive: false), '')
      .replaceAll(RegExp(r'^[\s,.:\-]+|[\s,:\-]+$'), '');
  if (title.isEmpty) title = c.person != null && c.amount != null ? 'Money with ${c.person}' : c.raw;
  c.title = c.type == CaptureType.inbox ? c.raw : title[0].toUpperCase() + title.substring(1);
  return c;
}
