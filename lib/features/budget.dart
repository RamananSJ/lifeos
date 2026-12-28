import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/recurrence.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'money.dart';

const _fixed = ['Rent', 'Water', 'Electricity'];
const chennai = 'Travel to Chennai';

/// Starting values for a Chennai trip: one expense with an amount for each leg.
Json chennaiTrip(String? category) => {
  'title': 'Chennai trip', 'category_id': category,
  'parts': [{'t': 'To the boarding point', 'a': 0}, {'t': 'Train', 'a': 0}, {'t': 'To home', 'a': 0}],
};

class BudgetPage extends ConsumerWidget {
  const BudgetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider)), store = ref.read(storeProvider.notifier), scheme = Theme.of(context).colorScheme;
    final spent = <String?, int>{};
    for (final p in db.spending.where((p) => p.paidOn.year == today.year && p.paidOn.month == today.month)) {
      spent[db.paymentCategory(p)] = (spent[db.paymentCategory(p)] ?? 0) + p.amount;
    }
    final due = db.dueIn(today);
    final list = db.categories.where((c) => c.kind == 'money' && !c.archived && c.countsSpending).toList();
    int used(String? id) => (spent[id] ?? 0) + (due[id] ?? 0);
    // Each category counts as its plan, or as what is already used when that is higher.
    int expected(Category c) => (c.budget ?? 0) > used(c.id) ? c.budget! : used(c.id);
    final planned = list.fold(0, (s, c) => s + (c.budget ?? 0));
    final total = list.fold(0, (s, c) => s + expected(c));
    bool hasBill(Category c) => db.commitments.any((x) => x.categoryId == c.id && db.series(x.seriesId)?.ended == false);

    Future<void> plan(Category c) async {
      final v = await askText(context, '${c.name}: plan for a month', label: 'Amount', initial: c.budget == null ? '' : plainMoney(c.budget!), help: 'Leave it empty for no plan.');
      if (v == null) return;
      final amount = v.isEmpty ? null : parseMoney(v);
      if (v.isNotEmpty && amount == null) return toast('Enter an amount, such as 1000.');
      await attempt(() => store.put('categories', {...c.j, 'budget': amount}));
    }

    Widget tile(Category c) {
      final u = used(c.id), over = c.budget != null && u > c.budget!, waiting = due[c.id] ?? 0;
      final trips = c.name != chennai ? 0 : db.spending.where((p) => p.commitmentId == null && p.categoryId == c.id && p.paidOn.year == today.year && p.paidOn.month == today.month).length;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          leading: Icon(Icons.circle, size: 14, color: categoryColor(c.color)), title: Text(c.name), onTap: () => plan(c),
          subtitle: Text([
            c.budget == null ? 'Tap to plan an amount' : over ? '${db.shown(u - c.budget!)} over plan' : '${db.shown(c.budget! - u)} left',
            if (waiting > 0) '${db.shown(waiting)} still due',
            if (c.name == chennai) trips == 0 ? 'no trip recorded yet, at least 1 planned' : '$trips ${trips == 1 ? 'trip' : 'trips'}',
          ].join(', '), style: over ? TextStyle(color: scheme.error) : null),
          trailing: Text(c.budget == null ? db.shown(u) : '${db.shown(u)} of ${db.shown(c.budget!)}'),
        ),
        if ((c.budget ?? 0) > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: LinearProgressIndicator(
              value: (u / c.budget!).clamp(0, 1).toDouble(), minHeight: 6, borderRadius: BorderRadius.circular(3),
              color: over ? scheme.error : categoryColor(c.color), semanticsLabel: '${c.name}, used of plan',
            ),
          ),
        if (_fixed.contains(c.name) && !hasBill(c))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => context.push('/commitment/new', extra: {
                  'direction': 'pay', 'title': c.name, 'category_id': c.id, 'due_on': isoDay(today), 'amount': ?c.budget,
                  '_rule': Rule(freq: Freq.monthly, start: today).toJson(),
                }),
                child: const Text('Set up monthly bill'),
              ),
            ),
          ),
        if (c.name == chennai)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(onPressed: () => context.push('/payment/new', extra: chennaiTrip(c.id)), child: const Text('Add a trip')),
            ),
          ),
      ]);
    }

    final fixed = list.where((c) => _fixed.contains(c.name)).toList();
    final active = list.where((c) => !_fixed.contains(c.name) && (c.budget != null || used(c.id) > 0 || c.name == chennai)).toList();
    final rest = list.where((c) => !fixed.contains(c) && !active.contains(c)).toList();
    return Scaffold(
      appBar: AppBar(title: Text('Plan for ${DateFormat.MMMM().format(today)}')),
      body: PageBody(children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(child: Figure('Spent so far', db.shown(db.spentIn(today)))),
              Expanded(child: Figure('Planned', db.shown(planned))),
              Expanded(child: Figure('Likely total', db.shown(total), color: planned > 0 && total > planned ? scheme.due : null)),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        Section('Every month', children: [for (final c in fixed) tile(c)]),
        if (active.isNotEmpty) Section('Changes by month', children: [for (final c in active) tile(c)]),
        if (rest.isNotEmpty) Section('Not planned yet', children: [for (final c in rest) tile(c)]),
      ]),
    );
  }
}
