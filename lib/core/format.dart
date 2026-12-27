import 'package:intl/intl.dart';

/// Dates without a time are stored as `yyyy-MM-dd` and handled as local midnight.
DateTime? parseDay(Object? v) {
  if (v == null) return null;
  final d = DateTime.parse(v as String);
  return DateTime(d.year, d.month, d.day);
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
int lastDayOf(int year, int month) => DateTime(year, month + 1, 0).day;
String isoDay(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

String dayLabel(DateTime d, DateTime today) => switch (daysBetween(today, d)) {
  0 => 'Today',
  1 => 'Tomorrow',
  -1 => 'Yesterday',
  > 1 && < 7 => DateFormat('EEEE').format(d),
  _ => DateFormat(d.year == today.year ? 'd MMM' : 'd MMM yyyy').format(d),
};

String minuteLabel(int m) => DateFormat('h:mm a').format(DateTime(2000, 1, 1, m ~/ 60, m % 60));

const currencies = {'INR': '₹', 'USD': r'$', 'EUR': '€', 'GBP': '£', 'AED': 'AED ', 'SGD': r'S$'};

String formatMoney(int minor, String currency) {
  final number = NumberFormat.currency(
    locale: currency == 'INR' ? 'en_IN' : 'en_US',
    symbol: currencies[currency] ?? '$currency ',
    decimalDigits: minor % 100 == 0 ? 0 : 2,
  );
  return number.format(minor / 100);
}

/// Reads an amount such as `1,800.50` into whole paise without rounding errors. Null if invalid.
int? parseMoney(String text) {
  final m = RegExp(r'^(\d{1,12})(?:\.(\d{1,2}))?$').firstMatch(text.replaceAll(RegExp(r'[,\s₹$€£]'), ''));
  if (m == null) return null;
  return int.parse(m[1]!) * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
}

String plainMoney(int minor) => minor % 100 == 0 ? '${minor ~/ 100}' : (minor / 100).toStringAsFixed(2);
