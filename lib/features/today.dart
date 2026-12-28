import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'calendar.dart';
import 'capture.dart';
import 'growth.dart';
import 'money.dart';
import 'notes.dart';
import 'tasks.dart';

class TodayPage extends ConsumerWidget {
  const TodayPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), now = ref.watch(clockProvider), store = ref.read(storeProvider.notifier);
    final today = dateOnly(now), theme = Theme.of(context);

    final lateTasks = db.tasks.where((t) => t.overdue(now)).toList()..sort((a, b) => a.due!.compareTo(b.due!));
    final latePay = db.commitments.where((c) => db.status(c, today) == MoneyStatus.overdue).toList()
      ..sort((a, b) => a.due!.compareTo(b.due!));
    final due = db.tasks.where((t) => t.open && t.due == today && !t.overdue(now)).toList()..sort(byTimeThenPriority);
    final events = db.dates.where((d) => d.fallsOn(today)).toList()..sort((a, b) => (a.minute ?? -1).compareTo(b.minute ?? -1));
    final soonPay = db.commitments
        .where((c) => db.isOpen(c) && c.due != null && !c.due!.isBefore(today) && daysBetween(today, c.due!) <= 7)
        .toList()..sort((a, b) => a.due!.compareTo(b.due!));
    final coming = [
      for (final d in db.dates)
        if (d.next(addDays(today, 1)) case final n? when daysBetween(today, n) <= 14) (d, n),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final notes = db.notes.where((n) => !n.archived).take(3).toList();
    final hasMoney = db.commitments.any(db.isOpen);
    final clear = lateTasks.isEmpty && latePay.isEmpty && due.isEmpty && events.isEmpty;
    final started = db.tasks.isNotEmpty || db.commitments.isNotEmpty || db.notes.isNotEmpty || db.dates.isNotEmpty;

    final nextTask = (db.tasks.where((t) => t.open && t.due != null && t.due!.isAfter(today)).toList()
      ..sort((a, b) => a.due!.compareTo(b.due!))).firstOrNull;
    final backup = switch (db.profile['last_backup_at']) { final String s => DateTime.parse(s), _ => null };
    final created = DateTime.tryParse('${db.profile['created_at']}') ?? now;
    final backupDue = started && now.difference(backup ?? created).inDays >= 14;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Today'),
        actions: [
          IconButton(
            icon: Icon(db.hideAmounts ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            tooltip: db.hideAmounts ? 'Show amounts' : 'Hide amounts',
            onPressed: () => attempt(() => store.saveProfile({'hide_amounts': !db.hideAmounts})),
          ),
          ...commonActions(context, ref),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => attempt(store.refresh),
        child: PageBody(children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(DateFormat('EEEE, d MMMM').format(now), style: theme.textTheme.headlineSmall),
          ),
          if (backupDue)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.save_outlined), title: const Text('Time for a backup'),
                  subtitle: Text(backup == null ? 'You have not made one yet.' : 'Your last one is ${now.difference(backup).inDays} days old.'),
                  onTap: () => context.push('/settings/data'),
                ),
              ),
            ),
          if (!started)
            Empty(Icons.wb_sunny_outlined, 'Add your first item', 'Try "Pay rent 12000 every month on 5th" or "Buy groceries tomorrow 6pm".',
                action: 'Quick add', onAction: () => showCapture(context))
          else if (clear)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Card(
                child: ListTile(
                  leading: Icon(Icons.check_circle_outline, color: theme.colorScheme.primary),
                  title: const Text('Nothing needs you today'),
                  subtitle: Text(nextTask == null ? 'No upcoming tasks.' : 'Next: ${nextTask.title}, ${dayLabel(nextTask.due!, now)}'),
                  onTap: nextTask == null ? null : () => openRecord(context, Kind.task, nextTask.id),
                ),
              ),
            ),
          if (lateTasks.isNotEmpty || latePay.isNotEmpty)
            Section(
              'Overdue', count: lateTasks.length + latePay.length, color: theme.colorScheme.error,
              onMore: lateTasks.length + latePay.length > 3 ? () => context.go(lateTasks.length >= latePay.length ? '/tasks' : '/money') : null,
              children: [
                ...[for (final t in lateTasks) TaskTile(t), for (final c in latePay) CommitmentTile(c)].take(3),
              ],
            ),
          if (due.isNotEmpty || events.isNotEmpty)
            Section(
              'Today', count: due.length + events.length,
              onMore: due.length + events.length > 5 ? () => context.go('/tasks') : null,
              children: [...[for (final d in events) DateTile(d, today), for (final t in due) TaskTile(t)].take(5)],
            ),
          RoutineSection(open: (path) => context.push(path)),
          if (hasMoney)
            Section(
              'Money', onMore: () => context.go('/money'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    Expanded(child: Figure('To pay this month', db.shown(db.total(pay: true, today: today)))),
                    Expanded(child: Figure('To receive this month', db.shown(db.total(pay: false, today: today)))),
                  ]),
                ),
                for (final c in soonPay.take(3)) CommitmentTile(c),
              ],
            ),
          if (coming.isNotEmpty)
            Section(
              'Coming up', count: coming.length, onMore: coming.length > 3 ? () => context.push('/calendar') : null,
              children: [for (final (d, n) in coming.take(3)) DateTile(d, n)],
            ),
          if (notes.isNotEmpty)
            Section('Notes', onMore: () => context.go('/notes'), children: [for (final n in notes) NoteTile(n)]),
        ]),
      ),
    );
  }
}
