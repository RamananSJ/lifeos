import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart';
import '../app/theme.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/recurrence.dart';
import '../core/reminders.dart';
import '../core/store.dart';
import '../shared/schedule_fields.dart';
import '../shared/widgets.dart';
import 'open_action.dart';
import 'tasks.dart';

const paymentMethods = ['UPI', 'Bank transfer', 'Credit card', 'Debit card', 'Cash', 'Auto-debit', 'Other'];

class Figure extends StatelessWidget {
  const Figure(this.label, this.value, {super.key, this.color});
  final String label, value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
        child: Text(value, style: t.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
      ),
    ]);
  }
}

class CommitmentTile extends ConsumerWidget {
  const CommitmentTile(this.item, {super.key});
  final Commitment item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), now = ref.watch(clockProvider), store = ref.read(storeProvider.notifier);
    final c = item, scheme = Theme.of(context).colorScheme, status = db.status(c, now), open = db.isOpen(c);
    final who = db.person(c.personId)?.name ?? (c.payee.isEmpty ? null : c.payee);
    return ListTile(
      leading: Icon(c.isPay ? Icons.north_east : Icons.south_west, color: c.isPay ? scheme.due : scheme.good,
          semanticLabel: c.isPay ? 'To pay' : 'To receive'),
      title: Text(c.title),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(spacing: 12, runSpacing: 4, children: [
          if (c.due != null && open) dueTag(context, c.due!, now, overdue: status == MoneyStatus.overdue),
          if (!open) Tag(moneyStatusLabels[status]!, icon: Icons.check_circle_outline),
          if (open && db.paid(c) > 0) Tag('${db.shown(db.paid(c))} of ${db.shown(c.amount)} ${c.isPay ? 'paid' : 'received'}', icon: Icons.timelapse),
          if (who != null) Tag(who, icon: Icons.person_outline),
          if (open && db.series(c.seriesId)?.ended == false) const Tag('Repeats', icon: Icons.repeat),
        ]),
      ),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(db.shown(open ? db.outstanding(c) : c.amount),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        if (open)
          IconButton(
            icon: const Icon(Icons.price_check), tooltip: c.isPay ? 'Record payment' : 'Record money received',
            onPressed: () => recordPayment(context, store, db, c),
          ),
      ]),
      onTap: () => openRecord(context, Kind.commitment, c.id),
    );
  }
}

/// Asks for the amount, date and method, starting with everything outstanding.
Future<void> recordPayment(BuildContext context, Store store, Db db, Commitment c) async {
  final amount = TextEditingController(text: plainMoney(db.outstanding(c))), note = TextEditingController();
  var on = dateOnly(DateTime.now());
  String? method = paymentMethods.contains(c.method) ? c.method : null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) {
        final value = parseMoney(amount.text), left = db.outstanding(c);
        final tooMuch = value != null && value > left;
        return AlertDialog(
          title: Text(c.isPay ? 'Record payment' : 'Record money received'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${db.money(left)} outstanding for ${c.title}'),
                const SizedBox(height: 16),
                TextField(
                  controller: amount, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => set(() {}),
                  decoration: InputDecoration(
                    labelText: 'Amount', prefixText: currencies[db.currency],
                    errorText: tooMuch ? 'More than the ${db.money(left)} outstanding' : null,
                  ),
                ),
                if (tooMuch) TextButton(onPressed: () => set(() => amount.text = plainMoney(left)), child: Text('Use ${db.money(left)}')),
                const SizedBox(height: 12),
                FieldTile(
                  icon: Icons.event_outlined, label: 'Date', value: dayLabel(on, DateTime.now()),
                  onTap: () async {
                    final p = await pickDay(d, on);
                    if (p != null) set(() => on = p);
                  },
                ),
                const SizedBox(height: 12),
                MethodField(value: method, onChanged: (v) => set(() => method = v)),
                const SizedBox(height: 12),
                TextField(controller: note, decoration: const InputDecoration(labelText: 'Note')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close')),
            FilledButton(onPressed: value == null || value == 0 || tooMuch ? null : () => Navigator.pop(d, true), child: const Text('Record')),
          ],
        );
      },
    ),
  );
  if (ok != true) return;
  await attempt(() async {
    final id = await store.recordPayment(c, amount: parseMoney(amount.text)!, on: on, method: method ?? '', note: note.text.trim());
    toast('Recorded for "${c.title}"', action: 'Undo', onAction: () => store.deletePayment(id));
  });
}

class MethodField extends StatelessWidget {
  const MethodField({super.key, required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String?>(
    initialValue: paymentMethods.contains(value) ? value : null, isExpanded: true,
    decoration: const InputDecoration(labelText: 'Payment method'),
    items: [
      const DropdownMenuItem(value: null, child: Text('Not set')),
      for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(m)),
    ],
    onChanged: onChanged,
  );
}

class PaymentTile extends ConsumerWidget {
  const PaymentTile(this.payment, {super.key, this.showTitle = true});
  final Payment payment;
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), store = ref.read(storeProvider.notifier), p = payment;
    final c = p.commitmentId == null ? null : Commitment(db.row('commitments', p.commitmentId)!);
    final incoming = c != null && !c.isPay;
    return ListTile(
      title: Text(showTitle ? db.paymentTitle(p) : dayLabel(p.paidOn, DateTime.now()),
          style: p.reversed ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
      subtitle: Wrap(spacing: 12, runSpacing: 4, children: [
        if (showTitle) Tag(dayLabel(p.paidOn, DateTime.now()), icon: Icons.event_outlined),
        if (p.reversed) const Tag('Reversed', icon: Icons.undo),
        if (incoming) const Tag('Received', icon: Icons.south_west),
        if (p.method.isNotEmpty) Tag(p.method),
        if (showTitle && db.category(db.paymentCategory(p)) != null) CategoryTag(db.paymentCategory(p)),
        if (p.note.isNotEmpty) Tag(p.note),
      ]),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(db.shown(p.amount), style: Theme.of(context).textTheme.titleSmall),
        PopupMenuButton<String>(
          tooltip: 'Payment actions',
          onSelected: (a) async {
            switch (a) {
              case 'reverse':
                await attempt(() => store.setReversed(p, !p.reversed), done: p.reversed ? 'Payment restored' : 'Payment reversed');
              case 'delete' when c == null:
                await moveToTrash(store, Kind.payment, p.id, db.paymentTitle(p));
              case 'delete':
                if (await confirm(context, 'Delete this payment?', 'The balance will go back up. To keep a record, reverse it instead.', 'Delete payment', danger: true)) {
                  await attempt(() => store.deletePayment(p.id), done: 'Payment deleted');
                }
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'reverse', child: Text(p.reversed ? 'Undo reversal' : 'Reverse')),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ]),
      onTap: () => c == null ? openRecord(context, Kind.payment, p.id) : (showTitle ? openRecord(context, Kind.commitment, c.id) : null),
    );
  }
}

enum _Tab { pay('To pay'), receive('To receive'), spending('Spending'), history('History');

  const _Tab(this.label);
  final String label;
}

class MoneyPage extends ConsumerStatefulWidget {
  const MoneyPage({super.key});
  @override
  ConsumerState<MoneyPage> createState() => _MoneyPageState();
}

class _MoneyPageState extends ConsumerState<MoneyPage> {
  _Tab _tab = _Tab.pay;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _allMonths = false;
  String? _category, _person, _method;

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider)), scheme = Theme.of(context).colorScheme;
    final overdue = db.overdueTotal(today);
    final figures = [
      Figure('To pay this month', db.shown(db.total(pay: true, today: today))),
      Figure('To receive this month', db.shown(db.total(pay: false, today: today))),
      Figure('Overdue', db.shown(overdue), color: overdue > 0 ? scheme.error : null),
      Figure('Spent in ${DateFormat.MMMM().format(today)}', db.shown(db.spentIn(today))),
      Figure('Due in 7 days', db.shown(db.dueWithin(7, today))),
      Figure('Due in 30 days', db.shown(db.dueWithin(30, today))),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Money'), actions: commonActions(context, ref)),
      body: PageBody(children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(builder: (_, box) {
              final columns = box.maxWidth > 520 ? 3 : 2;
              return Wrap(spacing: 16, runSpacing: 16, children: [
                for (final f in figures) SizedBox(width: (box.maxWidth - 16 * (columns - 1)) / columns, child: f),
              ]);
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('This month includes overdue and undated amounts.', style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (icon, label, path) in const [
            (Icons.donut_large, 'Monthly plan', '/plan'), (Icons.subscriptions_outlined, 'Subscriptions', '/subscriptions'),
            (Icons.groups_outlined, 'Outings', '/outings'),
          ])
            ActionChip(avatar: Icon(icon, size: 18), label: Text(label), onPressed: () => context.push(path)),
        ]),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final t in _Tab.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(t.label), selected: _tab == t, onSelected: (_) => setState(() => _tab = t)),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        ...switch (_tab) {
          _Tab.pay => _commitments(db, today, true),
          _Tab.receive => _commitments(db, today, false),
          _Tab.spending => _spending(db),
          _Tab.history => _history(db),
        },
      ]),
    );
  }

  List<Widget> _commitments(Db db, DateTime today, bool pay) {
    final all = db.commitments.where((c) => c.isPay == pay).toList()
      ..sort((a, b) => (a.due ?? DateTime(9999)).compareTo(b.due ?? DateTime(9999)));
    final open = all.where(db.isOpen).toList();
    final closed = all.where((c) => !db.isOpen(c)).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    void add() => context.push('/commitment/new', extra: {'direction': pay ? 'pay' : 'receive'});
    return [
      if (open.isEmpty)
        Empty(Icons.payments_outlined, pay ? 'Nothing to pay' : 'Nobody owes you money',
            pay ? 'Add rent, bills, subscriptions or money you borrowed.' : 'Add money you lent or a shared cost you covered.',
            action: pay ? 'Add a payment' : 'Add money owed to you', onAction: add)
      else
        Section('Open', count: open.length, trailing: IconButton(icon: const Icon(Icons.add), tooltip: 'Add', onPressed: add),
            children: [for (final c in open) CommitmentTile(c)]),
      if (closed.isNotEmpty) Section('Settled', count: closed.length, children: [for (final c in closed.take(20)) CommitmentTile(c)]),
    ];
  }

  Widget _monthPicker({bool allowAll = false}) => Row(children: [
    IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Previous month',
        onPressed: _allMonths && allowAll ? null : () => setState(() => _month = DateTime(_month.year, _month.month - 1))),
    Expanded(
      child: Text(_allMonths && allowAll ? 'All months' : DateFormat.yMMMM().format(_month),
          textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
    ),
    IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Next month',
        onPressed: _allMonths && allowAll ? null : () => setState(() => _month = DateTime(_month.year, _month.month + 1))),
    if (allowAll) FilterChip(label: const Text('All'), selected: _allMonths, onSelected: (v) => setState(() => _allMonths = v)),
  ]);

  bool _inMonth(Payment p) => p.paidOn.year == _month.year && p.paidOn.month == _month.month;

  List<Widget> _spending(Db db) {
    final list = db.spending.where(_inMonth).toList();
    final totals = <String?, int>{};
    for (final p in list) {
      final id = db.paymentCategory(p);
      totals[id] = (totals[id] ?? 0) + p.amount;
    }
    final sorted = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final sum = list.fold(0, (s, p) => s + p.amount);
    return [
      _monthPicker(),
      const SizedBox(height: 8),
      if (list.isEmpty)
        Empty(Icons.receipt_long_outlined, 'No spending recorded', 'Expenses and paid bills for this month appear here.',
            action: 'Add an expense', onAction: () => context.push('/payment/new'))
      else ...[
        Section('Total ${db.shown(sum)}', children: [
          for (final e in sorted)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(db.category(e.key)?.name ?? 'No category')),
                  Text('${db.shown(e.value)}  ${(e.value * 100 / sum).round()}%'),
                ]),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: e.value / sum, minHeight: 6, borderRadius: BorderRadius.circular(3),
                  color: categoryColor(db.category(e.key)?.color ?? 7), semanticsLabel: 'Share of spending',
                ),
              ]),
            ),
        ]),
        Section('Expenses and payments', count: list.length,
            trailing: IconButton(icon: const Icon(Icons.add), tooltip: 'Add an expense', onPressed: () => context.push('/payment/new')),
            children: [for (final p in list) PaymentTile(p)]),
      ],
      Text('Credit card bills, loans and money you lent are left out, so nothing is counted twice.', style: Theme.of(context).textTheme.bodySmall),
    ];
  }

  List<Widget> _history(Db db) {
    String? person(Payment p) => p.commitmentId == null ? p.personId : Commitment(db.row('commitments', p.commitmentId)!).personId;
    final list = db.payments.where((p) =>
        (_allMonths || _inMonth(p)) && (_category == null || db.paymentCategory(p) == _category) &&
        (_person == null || person(p) == _person) && (_method == null || p.method == _method)).toList();
    return [
      _monthPicker(allowAll: true),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          FilterMenu<String>(label: 'Category', value: _category, onChanged: (v) => setState(() => _category = v),
              options: {for (final c in db.categories.where((c) => c.kind == 'money')) c.id: c.name}),
          FilterMenu<String>(label: 'Person', value: _person, onChanged: (v) => setState(() => _person = v),
              options: {for (final p in db.people) p.id: p.name}),
          FilterMenu<String>(label: 'Method', value: _method, onChanged: (v) => setState(() => _method = v),
              options: {for (final m in paymentMethods) m: m}),
        ]),
      ),
      if (list.isEmpty)
        const Empty(Icons.history, 'No payments here', 'Try another month or clear the filters.')
      else
        Section('Payments', count: list.length, children: [for (final p in list.take(200)) PaymentTile(p)]),
    ];
  }
}

class CommitmentEditor extends ConsumerStatefulWidget {
  const CommitmentEditor({super.key, required this.id, required this.start});
  final String? id;
  final Json start;
  @override
  ConsumerState<CommitmentEditor> createState() => _CommitmentEditorState();
}

class _CommitmentEditorState extends ConsumerState<CommitmentEditor> {
  late Json _row;
  late final TextEditingController _title, _amount, _payee, _notes;
  Rule? _rule;
  bool _missing = false;
  late bool _dirty = widget.id == null && widget.start['title'] != null;

  @override
  void initState() {
    super.initState();
    final db = ref.read(dbProvider);
    final found = widget.id == null ? null : db.row('commitments', widget.id);
    _missing = widget.id != null && (found == null || found['deleted_at'] != null);
    _row = {
      'direction': 'pay', 'counts_spending': true, 'reminders': ReminderSpec.defaults(Kind.commitment),
      ...?found, if (found == null) ...widget.start,
    };
    final series = db.series(_row['series_id'] as String?);
    _rule = switch (_row.remove('_rule')) {
      final Map<dynamic, dynamic> m => Rule.fromJson(Map<String, dynamic>.from(m)),
      _ => series == null || series.ended ? null : series.rule,
    };
    final amount = _row['amount'] as int?;
    _title = TextEditingController(text: _row['title'] as String?);
    _amount = TextEditingController(text: amount == null ? '' : plainMoney(amount));
    _payee = TextEditingController(text: _row['payee'] as String?);
    _notes = TextEditingController(text: _row['notes'] as String?);
  }

  void _touch() => setState(() => _dirty = true);
  void _set(String k, Object? v) {
    _row[k] = v;
    _touch();
  }

  Future<bool> _save() async {
    final amount = parseMoney(_amount.text), c = Commitment(_row), db = ref.read(dbProvider);
    if (_title.text.trim().isEmpty) {
      toast('Say what this is for.');
      return false;
    }
    if (amount == null || amount == 0) {
      toast('Enter an amount, such as 1800 or 1800.50.');
      return false;
    }
    if (widget.id != null && amount < db.paid(c)) {
      toast('${db.money(db.paid(c))} is already recorded. Reverse a payment before lowering the amount below that.');
      return false;
    }
    if (!c.isPay && c.personId == null) {
      toast('Choose who owes you.');
      return false;
    }
    var future = true;
    final series = db.series(c.seriesId);
    if (series != null && !series.ended && _dirty) {
      final pick = await choose(context, 'This payment repeats', {false: 'Save for this one only', true: 'Save for this and future ones'});
      if (pick == null) return false;
      future = pick;
    }
    final store = ref.read(storeProvider.notifier), inbox = _row.remove('_inbox') as String?;
    return attempt(() async {
      await store.saveRepeating(Kind.commitment, {
        ..._row, 'title': _title.text.trim(), 'amount': amount, 'payee': _payee.text.trim(), 'notes': _notes.text.trim(),
      }, _rule, future: future);
      if (inbox != null) await store.trash(Kind.inbox, inbox);
    }, done: 'Saved');
  }

  void _close() {
    setState(() => _dirty = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.canPop() ? context.pop() : context.go('/money'));
  }

  Future<void> _action(String a) async {
    final store = ref.read(storeProvider.notifier), db = ref.read(dbProvider);
    final c = Commitment(db.row('commitments', widget.id)!);
    switch (a) {
      case 'snooze':
        await snoozeRecord(context, store, Kind.commitment, c.id);
      case 'cancelled' || 'written_off' || 'reopen':
        if (await attempt(() => store.save(Kind.commitment, {...c.j, 'closed_as': a == 'reopen' ? null : a}), done: 'Updated') && mounted) _close();
      case 'delete':
        final series = db.series(c.seriesId);
        var stop = false;
        if (series != null && !series.ended) {
          final pick = await choose(context, 'This payment repeats', {false: 'Delete this one only', true: 'Delete it and stop repeating'});
          if (pick == null) return;
          stop = pick;
        }
        await moveToTrash(store, Kind.commitment, c.id, c.title);
        if (stop) await attempt(() => store.endSeries(series!.id));
        if (mounted) _close();
    }
  }

  Future<void> _share(Db db, Commitment c) async {
    final name = db.person(c.personId)?.name.split(' ').first ?? 'there';
    final text = 'Hi $name, a small reminder about ${db.money(db.outstanding(c))} for ${c.title}'
        '${c.due == null ? '' : ', due ${DateFormat('d MMMM').format(c.due!)}'}. Thank you!';
    await attempt(() async {
      if (!await Platform.share(text)) Platform.openUrl('https://wa.me/?text=${Uri.encodeComponent(text)}');
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_missing) return const NotFound();
    final db = ref.watch(dbProvider), now = ref.watch(clockProvider), store = ref.read(storeProvider.notifier);
    final c = Commitment(_row);
    final saved = widget.id == null ? null : switch (db.row('commitments', widget.id)) { final r? => Commitment(r), _ => null };
    final payments = saved == null ? <Payment>[] : db.payments.where((p) => p.commitmentId == saved.id).toList();
    return EditorScaffold(
      title: '${widget.id == null ? 'New: ' : ''}${c.isPay ? 'To pay' : 'To receive'}', dirty: _dirty, onSave: _save,
      actions: [
        if (saved != null)
          PopupMenuButton<String>(
            tooltip: 'More', onSelected: _action,
            itemBuilder: (_) => [
              if (db.isOpen(saved)) ...const [
                PopupMenuItem(value: 'snooze', child: Text('Remind me later')),
                PopupMenuItem(value: 'cancelled', child: Text('Mark cancelled')),
                PopupMenuItem(value: 'written_off', child: Text('Write off')),
              ],
              if (saved.closedAs != null) const PopupMenuItem(value: 'reopen', child: Text('Reopen')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
      ],
      children: [
        if (saved != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Figure('Outstanding', db.shown(db.outstanding(saved)))),
                  Expanded(child: Figure(saved.isPay ? 'Paid' : 'Received', db.shown(db.paid(saved)))),
                ]),
                const SizedBox(height: 12),
                Text('Status: ${moneyStatusLabels[db.status(saved, now)]}'),
                if (db.isOpen(saved)) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.price_check), label: Text(saved.isPay ? 'Record payment' : 'Record money received'),
                      onPressed: () => recordPayment(context, store, db, saved),
                    ),
                    if (!saved.isPay)
                      OutlinedButton.icon(icon: const Icon(Icons.share_outlined), label: const Text('Send a reminder'), onPressed: () => _share(db, saved)),
                  ]),
                ],
              ]),
            ),
          ),
        if (widget.id == null)
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'pay', label: Text('I need to pay')), ButtonSegment(value: 'receive', label: Text('Owed to me'))],
            selected: {_row['direction'] as String}, onSelectionChanged: (v) => _set('direction', v.first),
          ),
        TextField(
          controller: _title, autofocus: widget.id == null, textCapitalization: TextCapitalization.sentences, onChanged: (_) => _touch(),
          decoration: InputDecoration(labelText: c.isPay ? 'What is it for?' : 'Reason'),
        ),
        TextField(
          controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => _touch(),
          decoration: InputDecoration(labelText: 'Amount', prefixText: currencies[db.currency]),
        ),
        FieldTile(
          icon: Icons.person_outline, label: c.isPay ? 'Person (optional)' : 'Who owes you', value: db.person(c.personId)?.name,
          onTap: () async {
            final p = await pickPerson(context, ref);
            if (p != null) _set('person_id', p);
          },
          onClear: () => _set('person_id', null),
        ),
        if (c.isPay) TextField(controller: _payee, onChanged: (_) => _touch(), decoration: const InputDecoration(labelText: 'Paid to (company or shop)')),
        FieldTile(
          icon: Icons.event_outlined, label: c.isPay ? 'Due date' : 'Expected date', value: c.due == null ? null : dayLabel(c.due!, now),
          onTap: () async {
            final d = await pickDay(context, c.due);
            if (d != null) _set('due_on', isoDay(d));
          },
          onClear: () {
            _rule = null;
            _set('due_on', null);
          },
        ),
        if (c.due != null)
          RepeatField(rule: _rule, start: c.due!, onChanged: (r) {
            _rule = r;
            _touch();
          }),
        RemindersField(specs: c.maps('reminders'), hasDate: c.due != null, hasTime: false, onChanged: (v) => _set('reminders', v)),
        if (c.isPay) ...[
          CategoryField(
            kind: 'money', value: c.categoryId,
            onChanged: (v) {
              if (v != null) _row['counts_spending'] = db.category(v)!.countsSpending;
              _set('category_id', v);
            },
          ),
          MethodField(value: c.method, onChanged: (v) => _set('method', v ?? '')),
          Card(
            child: SwitchListTile(
              value: c.countsSpending, onChanged: (v) => _set('counts_spending', v), title: const Text('Count as spending'),
              subtitle: const Text('Turn off for credit card bills, loans and repaid money'),
            ),
          ),
        ],
        TextField(
          controller: _notes, minLines: 2, maxLines: 6, onChanged: (_) => _touch(),
          decoration: const InputDecoration(labelText: 'Notes', alignLabelWithHint: true),
        ),
        TagsField(tags: c.tags, onChanged: (v) => _set('tags', v)),
        if (widget.id != null) LinksField(kind: Kind.commitment, id: widget.id!),
        if (payments.isNotEmpty)
          Section(c.isPay ? 'Payment history' : 'Received', children: [for (final p in payments) PaymentTile(p, showTitle: false)]),
      ],
    );
  }
}

class ExpenseEditor extends ConsumerStatefulWidget {
  const ExpenseEditor({super.key, required this.id, required this.start});
  final String? id;
  final Json start;
  @override
  ConsumerState<ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends ConsumerState<ExpenseEditor> {
  late Json _row;
  late final TextEditingController _title, _amount, _note;

  /// One amount for each part of a trip. Empty for an ordinary expense.
  late final List<TextEditingController> _legs;

  List<Json> get _parts => [for (final (i, p) in Payment(_row).parts.indexed) {...p, 'a': _legs[i].text.trim().isEmpty ? 0 : parseMoney(_legs[i].text) ?? -1}];
  bool _missing = false;
  late bool _dirty = widget.id == null && widget.start.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final found = widget.id == null ? null : ref.read(dbProvider).row('payments', widget.id);
    _missing = widget.id != null && (found == null || found['deleted_at'] != null || found['commitment_id'] != null);
    // An outing's expense is worked out from the outing, so it is edited there.
    if (found?['outing_id'] case final String outing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? context.replace('/outing/$outing') : null);
    }
    _row = {'paid_on': isoDay(DateTime.now()), ...?found, if (found == null) ...widget.start};
    // A single expense does not repeat.
    _row.remove('_rule');
    final amount = _row['amount'] as int?;
    _title = TextEditingController(text: _row['title'] as String?);
    _amount = TextEditingController(text: amount == null ? '' : plainMoney(amount));
    _note = TextEditingController(text: _row['note'] as String?);
    _legs = [for (final p in Payment(_row).parts) TextEditingController(text: p['a'] == 0 ? '' : plainMoney(p['a'] as int))];
  }

  void _set(String k, Object? v) => setState(() {
    _row[k] = v;
    _dirty = true;
  });

  Future<bool> _save() async {
    final parts = _parts;
    final amount = parts.isEmpty ? parseMoney(_amount.text) : parts.any((p) => p['a'] == -1) ? null : parts.fold<int>(0, (s, p) => s + (p['a'] as int));
    if (amount == null || amount == 0) {
      toast('Enter an amount, such as 250 or 99.50.');
      return false;
    }
    final store = ref.read(storeProvider.notifier), inbox = _row.remove('_inbox') as String?;
    return attempt(() async {
      await store.save(Kind.payment, {..._row, 'title': _title.text.trim(), 'amount': amount, 'note': _note.text.trim(), 'parts': parts.isEmpty ? null : parts});
      if (inbox != null) await store.trash(Kind.inbox, inbox);
    }, done: 'Expense saved');
  }

  @override
  Widget build(BuildContext context) {
    if (_missing) return const NotFound();
    final db = ref.watch(dbProvider), p = Payment(_row);
    return EditorScaffold(
      title: widget.id == null ? 'New expense' : 'Expense', dirty: _dirty, onSave: _save,
      children: [
        if (_legs.length == 3)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final mode in ['Train', 'Flight', 'Bus'])
              ChoiceChip(
                label: Text(mode), selected: p.parts[1]['t'] == mode,
                onSelected: (_) => _set('parts', [for (final (i, x) in p.parts.indexed) i == 1 ? {...x, 't': mode} : x]),
              ),
          ]),
        for (final (i, x) in p.parts.indexed)
          TextField(
            controller: _legs[i], keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() => _dirty = true),
            decoration: InputDecoration(
              labelText: '${x['t']}', prefixText: currencies[db.currency], helperText: i == 1 ? 'Ticket' : 'Auto, metro, cab or bus',
            ),
          ),
        if (_legs.isNotEmpty)
          Text('Total ${db.money(_parts.fold<int>(0, (s, x) => s + ((x['a'] as int) < 0 ? 0 : x['a'] as int)))}', style: Theme.of(context).textTheme.titleMedium),
        if (_legs.isEmpty) TextField(
          controller: _amount, autofocus: widget.id == null, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() => _dirty = true),
          decoration: InputDecoration(labelText: 'Amount', prefixText: currencies[db.currency]),
        ),
        TextField(
          controller: _title, textCapitalization: TextCapitalization.sentences, onChanged: (_) => setState(() => _dirty = true),
          decoration: const InputDecoration(labelText: 'What was it for?'),
        ),
        FieldTile(
          icon: Icons.event_outlined, label: 'Date', value: dayLabel(p.paidOn, DateTime.now()),
          onTap: () async {
            final d = await pickDay(context, p.paidOn);
            if (d != null) _set('paid_on', isoDay(d));
          },
        ),
        CategoryField(kind: 'money', value: p.categoryId, onChanged: (v) => _set('category_id', v)),
        MethodField(value: p.method, onChanged: (v) => _set('method', v ?? '')),
        FieldTile(
          icon: Icons.person_outline, label: 'Person (optional)', value: db.person(p.personId)?.name,
          onTap: () async {
            final id = await pickPerson(context, ref);
            if (id != null) _set('person_id', id);
          },
          onClear: () => _set('person_id', null),
        ),
        TextField(controller: _note, onChanged: (_) => setState(() => _dirty = true), decoration: const InputDecoration(labelText: 'Note')),
        TagsField(tags: p.tags, onChanged: (v) => _set('tags', v)),
      ],
    );
  }
}
