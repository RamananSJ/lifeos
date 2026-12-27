import 'db.dart';
import 'format.dart';
import 'models.dart';

/// Reminder settings saved on a record. `days` reminders fire N days before the due date
/// at a set minute; `mins` fire N minutes before a timed item; `exact` fire at a fixed time.
abstract final class ReminderSpec {
  static Json days(int n, [int minute = 540]) => {'t': 'days', 'n': n, 'm': minute};
  static Json mins(int n) => {'t': 'mins', 'n': n};
  static Json exact(DateTime at) => {'t': 'exact', 'at': at.toUtc().toIso8601String()};

  static List<Json> defaults(Kind kind, {bool timed = false, String type = ''}) => switch (kind) {
    Kind.task => timed ? [mins(0)] : [],
    Kind.commitment => [days(3), days(0)],
    Kind.date when type == 'birthday' || type == 'anniversary' => [days(7), days(1)],
    Kind.date => timed ? [days(1), mins(60)] : [days(1)],
    _ => [],
  };

  static String label(Json s) {
    final n = s['n'] as int? ?? 0;
    return switch (s['t']) {
      'days' => '${n == 0 ? 'On the day' : n == 1 ? '1 day before' : '$n days before'}, ${minuteLabel(s['m'] as int)}',
      'mins' => n == 0 ? 'At the time' : n % 60 == 0 ? '${n ~/ 60} hr before' : '$n min before',
      _ => () {
        final at = DateTime.parse(s['at'] as String).toLocal();
        return '${dayLabel(at, DateTime.now())}, ${minuteLabel(at.hour * 60 + at.minute)}';
      }(),
    };
  }
}

/// Works out the notifications a record still needs. Empty once it is finished or deleted.
List<Json> plannedReminders(Kind kind, Json row, Db db, DateTime now) {
  final specs = Rec(row).maps('reminders');
  if (specs.isEmpty || row['deleted_at'] != null) return [];

  String title, detail;
  int? minute;
  final days = <DateTime?>[];
  switch (kind) {
    case Kind.task:
      final t = Task(row);
      if (!t.open) return [];
      (title, detail, minute) = (t.title, 'Task', t.dueMinute);
      days.add(t.due);
    case Kind.commitment:
      final c = Commitment(row);
      if (!db.isOpen(c)) return [];
      final who = db.person(c.personId)?.name;
      title = c.title;
      detail = c.isPay
          ? '${db.money(db.outstanding(c))} to pay'
          : '${db.money(db.outstanding(c))} to receive${who == null ? '' : ' from $who'}';
      days.add(c.due);
    case Kind.date:
      final d = ImportantDate(row);
      (title, detail, minute) = (d.title, dateTypes[d.type]!, d.minute);
      final next = d.next(now);
      days.add(next);
      // Also queue next year, so it survives a long gap between visits.
      if (d.yearly && next != null) days.add(d.inYear(next.year + 1));
    default:
      return [];
  }

  final planned = <DateTime, String>{};
  for (final s in specs) {
    if (s['t'] == 'exact') {
      planned[DateTime.parse(s['at'] as String).toLocal()] = detail;
      continue;
    }
    for (final day in days.nonNulls) {
      final n = s['n'] as int;
      if (s['t'] == 'mins') {
        if (minute != null) planned[DateTime(day.year, day.month, day.day, 0, minute - n)] = '$detail at ${minuteLabel(minute)}';
      } else {
        final m = _outsideQuiet(s['m'] as int, db.profile);
        final when = n == 0 ? 'today' : n == 1 ? 'tomorrow' : 'in $n days';
        planned[DateTime(day.year, day.month, day.day - n, 0, m)] = '$detail, $when';
      }
    }
  }
  return [
    for (final e in planned.entries)
      if (e.key.isAfter(now))
        {
          'parent_type': kind.name,
          'parent_id': row['id'],
          'remind_at': e.key.toUtc().toIso8601String(),
          'title': title,
          'body': detail == e.value ? detail : e.value,
        },
  ];
}

/// Moves a day-based reminder out of quiet hours. Reminders at an exact time are never moved.
int _outsideQuiet(int m, Json profile) {
  if (profile['quiet_enabled'] == false) return m;
  final start = profile['quiet_start'] as int? ?? 1320, end = profile['quiet_end'] as int? ?? 420;
  if (start == end) return m;
  if (start < end) return m >= start && m < end ? end : m;
  if (m < end) return end;
  // Late evening: send just before quiet hours, so it still arrives on the chosen day.
  return m >= start ? start - 1 : m;
}
