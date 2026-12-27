import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'tasks.dart';

/// Where a notification lands. Runs its button (done, paid or snooze), then shows the right screen.
class OpenAction extends ConsumerStatefulWidget {
  const OpenAction({super.key, required this.kind, required this.id, required this.action});
  final Kind? kind;
  final String id, action;
  @override
  ConsumerState<OpenAction> createState() => _OpenActionState();
}

class _OpenActionState extends ConsumerState<OpenAction> {
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final db = ref.read(dbProvider), store = ref.read(storeProvider.notifier);
    final kind = widget.kind;
    final row = kind == null ? null : db.row(kind.table, widget.id);
    if (row == null || row['deleted_at'] != null) return setState(() => _missing = true);
    final router = GoRouter.of(context);
    switch (widget.action) {
      case 'done' when kind == Kind.task && Task(row).open:
        router.go('/today');
        await completeTask(store, Task(row));
      case 'paid' when kind == Kind.commitment && db.isOpen(Commitment(row)):
        router.go('/today');
        final c = Commitment(row);
        await attempt(() async {
          final id = await store.recordPayment(c, amount: db.outstanding(c), on: dateOnly(DateTime.now()));
          toast('Marked "${c.title}" as ${c.isPay ? 'paid' : 'received'}', action: 'Undo', onAction: () => store.deletePayment(id));
        });
      case 'snooze':
        await snoozeRecord(context, store, kind!, widget.id);
        router.go('/today');
      default:
        router.go('/today');
        router.push('/${kind!.name}/${widget.id}');
    }
  }

  @override
  Widget build(BuildContext context) =>
      _missing ? const NotFound() : const Scaffold(body: Center(child: CircularProgressIndicator()));
}

Future<void> snoozeRecord(BuildContext context, Store store, Kind kind, String id) async {
  final now = DateTime.now();
  final evening = DateTime(now.year, now.month, now.day, 18);
  final until = await choose<DateTime>(context, 'Snooze until', {
    now.add(const Duration(minutes: 10)): 'In 10 minutes',
    now.add(const Duration(hours: 1)): 'In 1 hour',
    if (evening.isAfter(now)) evening: 'This evening, 6:00 PM',
    DateTime(now.year, now.month, now.day + 1, 9): 'Tomorrow, 9:00 AM',
  });
  if (until != null) await attempt(() => store.snooze(kind, id, until), done: 'Reminder snoozed');
}
