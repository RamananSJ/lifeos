import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/capture_parser.dart';
import 'package:lifeos/core/recurrence.dart';

void main() {
  test('a monthly date on the 31st uses short months, then returns', () {
    final rule = Rule(freq: Freq.monthly, start: DateTime(2027, 1, 31));
    expect(rule.nextAfter(DateTime(2027, 1, 31)), DateTime(2027, 2, 28));
    expect(rule.nextAfter(DateTime(2027, 2, 28)), DateTime(2027, 3, 31));
  });

  test('quick capture reads money someone owes', () {
    final c = parseCapture('Rahul owes me 2000 for hotel by 30 Dec', DateTime(2026, 12, 27));
    expect((c.type, c.person, c.amount, c.day, c.title), (CaptureType.receive, 'Rahul', 200000, DateTime(2026, 12, 30), 'Hotel'));
  });
}
