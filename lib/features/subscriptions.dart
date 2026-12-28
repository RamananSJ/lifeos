import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalogue.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'money.dart';

const _cycles = {1: 'Monthly', 3: 'Every 3 months', 6: 'Every 6 months', 12: 'Yearly'};

/// The next unpaid payment of a running subscription.
Commitment? _nextPayment(Db db, Subscription s, DateTime today) => (db.commitments
    .where((c) => c.seriesId != null && c.seriesId == s.seriesId && db.isOpen(c) && c.due != null && !c.due!.isBefore(today)).toList()
  ..sort((a, b) => a.due!.compareTo(b.due!))).firstOrNull;

class SubscriptionsPage extends ConsumerStatefulWidget {
  const SubscriptionsPage({super.key});
  @override
  ConsumerState<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends ConsumerState<SubscriptionsPage> {
  /// Subscriptions being changed, so a second tap cannot start one twice.
  final _busy = <String>{};
  Store get _store => ref.read(storeProvider.notifier);

  Future<void> _run(String id, Future<void> Function() work, String done) async {
    if (!_busy.add(id)) return;
    setState(() {});
    await attempt(work, done: done);
    if (mounted) setState(() => _busy.remove(id));
  }

  Future<void> _toggle(Subscription s, bool on) async {
    if (!on) return _run(s.id, () => _store.stopSubscription(s), '${s.name} is off. Unpaid payments were removed from Money.');
    final from = await showDatePicker(
      context: context, helpText: 'First payment date', initialDate: DateTime.now(),
      firstDate: addDays(DateTime.now(), -31), lastDate: addDays(DateTime.now(), 366),
    );
    if (from != null) await _run(s.id, () => _store.startSubscription(s, from), '${s.name} added to Money');
  }

  /// Adds or edits a subscription, then restarts its payments if it is running.
  Future<void> _edit({Subscription? s, String name = ''}) async {
    final db = ref.read(dbProvider), today = dateOnly(DateTime.now());
    final title = TextEditingController(text: s?.name ?? name), amount = TextEditingController(text: s == null ? '' : plainMoney(s.amount));
    var months = s?.months ?? 1;
    final series = db.series(s?.seriesId);
    var next = s != null && s.active ? _nextPayment(db, s, today)?.due ?? series?.rule.nextAfter(today) ?? today : today;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) {
        final valid = title.text.trim().isNotEmpty && (parseMoney(amount.text) ?? 0) > 0;
        return AlertDialog(
          title: Text(s == null ? 'Add subscription' : 'Edit subscription'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: title, autofocus: title.text.isEmpty, onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'Name')),
                const SizedBox(height: 12),
                TextField(
                  controller: amount, autofocus: title.text.isNotEmpty, onChanged: (_) => set(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Amount each time', prefixText: currencies[db.currency]),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: months, decoration: const InputDecoration(labelText: 'You pay'),
                  items: [for (final c in _cycles.entries) DropdownMenuItem(value: c.key, child: Text(c.value))],
                  onChanged: (v) => months = v ?? 1,
                ),
                if (s == null || s.active) ...[
                  const SizedBox(height: 12),
                  FieldTile(
                    icon: Icons.event_outlined, label: 'Next payment', value: dayLabel(next, today),
                    onTap: () async {
                      final p = await pickDay(d, next);
                      if (p != null) set(() => next = p);
                    },
                  ),
                ],
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close')),
            FilledButton(onPressed: valid ? () => Navigator.pop(d, true) : null, child: const Text('Save')),
          ],
        );
      }),
    );
    if (ok != true) return;
    final row = {...?s?.j, 'id': s?.id ?? newId(), 'name': title.text.trim(), 'amount': parseMoney(amount.text), 'months': months};
    Subscription current() => Subscription(ref.read(dbProvider).row('subscriptions', row['id'] as String)!);
    await _run(row['id'] as String, () async {
      if (s != null && s.active) await _store.stopSubscription(s);
      await _store.put('subscriptions', {...row, 'active': false});
      if (s == null || s.active) await _store.startSubscription(current(), next);
    }, 'Saved');
  }

  Future<void> _action(Subscription s, String a, Commitment? next) async {
    switch (a) {
      case 'edit':
        await _edit(s: s);
      case 'skip':
        await attempt(() async {
          await _store.trash(Kind.commitment, next!.id);
          toast('Skipped the payment on ${dayLabel(next.due!, DateTime.now())}', action: 'Undo', onAction: () => _store.restore(Kind.commitment, next.id));
        });
      case 'delete':
        if (await confirm(context, 'Delete ${s.name}?', 'Payments you already recorded stay in Money.', 'Delete', danger: true)) {
          await _run(s.id, () async {
            if (s.active) await _store.stopSubscription(s);
            await _store.hide('subscriptions', s.id);
          }, 'Deleted ${s.name}');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider));
    final active = db.subscriptions.where((s) => s.active).toList(), off = db.subscriptions.where((s) => !s.active).toList();
    final monthly = active.fold(0.0, (t, s) => t + s.amount / s.months).round();
    final have = {for (final s in db.subscriptions) s.name.toLowerCase()};

    Widget tile(Subscription s) {
      final next = s.active ? _nextPayment(db, s, today) : null;
      return ListTile(
        leading: Switch(value: s.active, onChanged: _busy.contains(s.id) ? null : (v) => _toggle(s, v)),
        title: Text(s.name),
        subtitle: Text([
          '${db.shown(s.amount)}, ${_cycles[s.months]?.toLowerCase() ?? 'every ${s.months} months'}',
          if (next != null) 'next ${dayLabel(next.due!, today)}',
        ].join(', ')),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (next != null)
            IconButton(icon: const Icon(Icons.price_check), tooltip: 'Record payment', onPressed: () => recordPayment(context, _store, db, next)),
          PopupMenuButton<String>(
            tooltip: 'More', onSelected: (a) => _action(s, a, next),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (next != null) const PopupMenuItem(value: 'skip', child: Text('Skip next payment')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ]),
        onTap: () => _edit(s: s),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subscriptions'),
        actions: [IconButton(icon: const Icon(Icons.add), tooltip: 'Add your own', onPressed: _edit), const SizedBox(width: 8)],
      ),
      body: PageBody(children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(child: Figure('Average a month', db.shown(monthly))),
              Expanded(child: Figure('Per year', db.shown(monthly * 12))),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        if (active.isNotEmpty) Section('On', count: active.length, children: [for (final s in active) tile(s)]),
        if (off.isNotEmpty) Section('Off', count: off.length, children: [for (final s in off) tile(s)]),
        Text('Add a subscription', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in subscriptionIdeas)
            if (!have.contains(i.toLowerCase())) ActionChip(avatar: const Icon(Icons.add, size: 18), label: Text(i), onPressed: () => _edit(name: i)),
          ActionChip(avatar: const Icon(Icons.edit_outlined, size: 18), label: const Text('Something else'), onPressed: _edit),
        ]),
      ]),
    );
  }
}
