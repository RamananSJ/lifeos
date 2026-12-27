import 'format.dart';
import 'models.dart';

enum MoneyStatus { pending, partlyPaid, paid, overdue, cancelled, writtenOff }

const moneyStatusLabels = {
  MoneyStatus.pending: 'Pending',
  MoneyStatus.partlyPaid: 'Partly paid',
  MoneyStatus.paid: 'Paid',
  MoneyStatus.overdue: 'Overdue',
  MoneyStatus.cancelled: 'Cancelled',
  MoneyStatus.writtenOff: 'Written off',
};

/// An immutable snapshot of the user's data, with the money rules that read across records.
class Db {
  Db(this.tables, this.profile);

  final Map<String, Map<String, Json>> tables;
  final Json profile;

  Db withRow(String table, Json row) => Db({
    ...tables,
    table: {...tables[table]!, row['id'] as String: row},
  }, profile);
  Db withoutRow(String table, String id) => Db({...tables, table: {...tables[table]!}..remove(id)}, profile);
  Db withProfile(Json p) => Db(tables, p);

  Json? row(String table, String? id) => id == null ? null : tables[table]?[id];
  Iterable<Json> _live(String t) => (tables[t] ?? const {}).values.where((r) => r['deleted_at'] == null);

  late final tasks = [for (final r in _live('tasks')) Task(r)];
  late final commitments = [for (final r in _live('commitments')) Commitment(r)];
  late final notes = [for (final r in _live('notes')) Note(r)]
    ..sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : b.updatedAt.compareTo(a.updatedAt));
  late final dates = [for (final r in _live('important_dates')) ImportantDate(r)];
  late final people = [for (final r in _live('people')) Person(r)]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  late final inbox = [for (final r in _live('inbox_items')) Rec(r)]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  late final links = [for (final r in _live('links')) Rec(r)];
  late final categories = [for (final r in _live('categories')) Category(r)]..sort((a, b) => a.sort.compareTo(b.sort));

  /// Payments whose commitment is not in the trash.
  late final payments = [
    for (final r in _live('payments'))
      if (r['commitment_id'] == null || row('commitments', r['commitment_id'] as String)?['deleted_at'] == null) Payment(r),
  ]..sort((a, b) => b.paidOn.compareTo(a.paidOn));

  late final Map<String, int> _paid = () {
    final sums = <String, int>{};
    for (final p in payments) {
      if (p.commitmentId case final id? when !p.reversed) sums[id] = (sums[id] ?? 0) + p.amount;
    }
    return sums;
  }();

  Category? category(String? id) => switch (row('categories', id)) { final r? => Category(r), _ => null };
  Person? person(String? id) => switch (row('people', id)) { final r? when r['deleted_at'] == null => Person(r), _ => null };
  Series? series(String? id) => switch (row('series', id)) { final r? => Series(r), _ => null };

  int paid(Commitment c) => _paid[c.id] ?? 0;
  int outstanding(Commitment c) => c.closedAs != null ? 0 : (c.amount - paid(c)).clamp(0, c.amount);
  bool isOpen(Commitment c) => outstanding(c) > 0;

  MoneyStatus status(Commitment c, DateTime today) {
    if (c.closedAs == 'cancelled') return MoneyStatus.cancelled;
    if (c.closedAs == 'written_off') return MoneyStatus.writtenOff;
    if (!isOpen(c)) return MoneyStatus.paid;
    if (c.due != null && c.due!.isBefore(dateOnly(today))) return MoneyStatus.overdue;
    return paid(c) > 0 ? MoneyStatus.partlyPaid : MoneyStatus.pending;
  }

  int _sum(Iterable<Commitment> list) => list.fold(0, (s, c) => s + outstanding(c));

  /// Open records due by the end of this month, overdue, or without a date.
  int total({required bool pay, required DateTime today}) {
    final end = DateTime(today.year, today.month + 1, 0);
    return _sum(commitments.where((c) => c.isPay == pay && (c.due == null || !c.due!.isAfter(end))));
  }

  int overdueTotal(DateTime today) =>
      _sum(commitments.where((c) => c.isPay && status(c, today) == MoneyStatus.overdue));
  int dueWithin(int days, DateTime today) => _sum(commitments.where(
    (c) => c.isPay && c.due != null && !c.due!.isBefore(dateOnly(today)) && daysBetween(today, c.due!) <= days,
  ));

  /// Expenses plus payments made on payables that count as spending.
  late final spending = [
    for (final p in payments)
      if (!p.reversed && _isSpending(p)) p,
  ];

  bool _isSpending(Payment p) {
    if (p.commitmentId == null) return true;
    final c = Commitment(row('commitments', p.commitmentId)!);
    return c.isPay && c.countsSpending;
  }

  int spentIn(DateTime month) => spending
      .where((p) => p.paidOn.year == month.year && p.paidOn.month == month.month)
      .fold(0, (s, p) => s + p.amount);

  /// What a payment was for: its own title, or its commitment's.
  String paymentTitle(Payment p) =>
      p.commitmentId == null ? (p.title.isEmpty ? 'Expense' : p.title) : Commitment(row('commitments', p.commitmentId)!).title;
  String? paymentCategory(Payment p) =>
      p.commitmentId == null ? p.categoryId : Commitment(row('commitments', p.commitmentId)!).categoryId;

  String get currency => profile['currency'] as String? ?? 'INR';
  bool get hideAmounts => profile['hide_amounts'] == true;
  String money(int minor) => formatMoney(minor, currency);
  String shown(int minor) => hideAmounts ? '••••' : money(minor);

  /// A record's display title, for links, search and trash.
  String titleOf(Kind kind, Json r) => switch (kind) {
    Kind.note => Note(r).heading,
    Kind.person => Person(r).name,
    Kind.inbox => r['text'] as String,
    Kind.payment => paymentTitle(Payment(r)),
    _ => r['title'] as String? ?? '',
  };
}
