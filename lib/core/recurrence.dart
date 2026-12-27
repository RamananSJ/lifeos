import 'package:intl/intl.dart';

import 'format.dart';

enum Freq { daily, weekly, monthly, yearly }

/// How a task or payment repeats. Dates that a month lacks use its last day,
/// always counted from [start], so the 31st returns after February.
class Rule {
  const Rule({
    required this.freq,
    required this.start,
    this.interval = 1,
    this.weekdays = const [],
    this.byWeekday = false,
    this.afterCompletion = false,
    this.until,
    this.count,
  });

  factory Rule.fromJson(Map<String, dynamic> j) => Rule(
    freq: Freq.values.byName(j['freq'] as String),
    start: parseDay(j['start'])!,
    interval: j['interval'] as int? ?? 1,
    weekdays: (j['weekdays'] as List? ?? const []).cast<int>(),
    byWeekday: j['by_weekday'] == true,
    afterCompletion: j['after'] == true,
    until: parseDay(j['until']),
    count: j['count'] as int?,
  );

  final Freq freq;
  final DateTime start;
  final int interval;

  /// Weekly only: 1 (Monday) to 7. Empty means the weekday of [start].
  final List<int> weekdays;

  /// Monthly only: same weekday position as [start], such as the first Monday.
  final bool byWeekday;
  final bool afterCompletion;
  final DateTime? until;
  final int? count;

  Map<String, dynamic> toJson() => {
    'freq': freq.name,
    'start': isoDay(start),
    'interval': interval,
    'weekdays': weekdays,
    'by_weekday': byWeekday,
    'after': afterCompletion,
    'until': until == null ? null : isoDay(until!),
    'count': count,
  };

  Rule copyWith({DateTime? start}) => Rule(
    freq: freq, start: start ?? this.start, interval: interval, weekdays: weekdays, byWeekday: byWeekday,
    afterCompletion: afterCompletion, until: until, count: count,
  );

  DateTime _month(int offset) {
    final first = DateTime(start.year, start.month + offset);
    final last = lastDayOf(first.year, first.month);
    if (!byWeekday) return DateTime(first.year, first.month, start.day.clamp(1, last));
    final nth = (start.day - 1) ~/ 7;
    final day = 1 + (start.weekday - first.weekday) % 7 + nth * 7;
    // A fifth weekday that a month lacks becomes the last one.
    return DateTime(first.year, first.month, day > last ? day - 7 : day);
  }

  Iterable<DateTime> _dates() sync* {
    switch (freq) {
      case Freq.daily:
        for (var i = 0; ; i++) {
          yield addDays(start, i * interval);
        }
      case Freq.weekly:
        final days = (weekdays.isEmpty ? [start.weekday] : [...weekdays])..sort();
        final monday = addDays(start, 1 - start.weekday);
        for (var week = 0; ; week += interval) {
          for (final d in days) {
            final date = addDays(monday, week * 7 + d - 1);
            if (!date.isBefore(start)) yield date;
          }
        }
      case Freq.monthly:
        for (var i = 0; ; i++) {
          yield _month(i * interval);
        }
      case Freq.yearly:
        for (var i = 0; ; i++) {
          yield _month(i * interval * 12);
        }
    }
  }

  /// The first scheduled date after [day], or null when the series has ended.
  DateTime? nextAfter(DateTime day) {
    var n = 0;
    for (final d in _dates()) {
      n++;
      if (count != null && n > count! || until != null && d.isAfter(until!)) return null;
      if (d.isAfter(day)) return d;
    }
    return null;
  }

  /// The next date when repeating from completion rather than on a schedule.
  DateTime? nextFromCompletion(DateTime done) {
    final months = freq == Freq.monthly ? interval : interval * 12;
    final target = DateTime(done.year, done.month + months);
    final next = switch (freq) {
      Freq.daily => addDays(done, interval),
      Freq.weekly => addDays(done, interval * 7),
      _ => DateTime(target.year, target.month, done.day.clamp(1, lastDayOf(target.year, target.month))),
    };
    return until != null && next.isAfter(until!) ? null : next;
  }

  String get label {
    const units = {Freq.daily: 'day', Freq.weekly: 'week', Freq.monthly: 'month', Freq.yearly: 'year'};
    final every = interval == 1 ? 'Every ${units[freq]}' : 'Every $interval ${units[freq]}s';
    if (afterCompletion) return '$every after it is done';
    final on = switch (freq) {
      Freq.weekly when weekdays.isNotEmpty =>
        ' on ${([...weekdays]..sort()).map((d) => DateFormat.E().format(DateTime(2024, 1, d))).join(', ')}',
      Freq.monthly when byWeekday =>
        ' on the ${const ['first', 'second', 'third', 'fourth', 'last'][(start.day - 1) ~/ 7]} ${DateFormat.EEEE().format(start)}',
      Freq.monthly => ' on day ${start.day}',
      Freq.yearly => ' on ${DateFormat('d MMM').format(start)}',
      _ => '',
    };
    final end = until != null
        ? ', until ${DateFormat('d MMM yyyy').format(until!)}'
        : count != null
        ? ', $count times'
        : '';
    return '$every$on$end';
  }
}
