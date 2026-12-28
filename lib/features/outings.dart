import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart';
import '../app/theme.dart';
import '../core/catalogue.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/split.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'money.dart';
import 'tasks.dart';

String _name(Db db, String id) => id == me ? 'You' : db.row('people', id)?['name'] as String? ?? 'Someone';

class OutingTile extends ConsumerWidget {
  const OutingTile(this.outing, {super.key});
  final Outing outing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), o = outing;
    final open = db.commitments.where((c) => c.outingId == o.id && db.isOpen(c)).length;
    return ListTile(
      leading: const Icon(Icons.groups_outlined), title: Text(o.title),
      subtitle: Wrap(spacing: 12, runSpacing: 4, children: [
        Tag(dayLabel(o.on, DateTime.now()), icon: Icons.event_outlined),
        Tag(o.personIds.map((p) => _name(db, p)).join(', '), icon: Icons.person_outline),
        if (open > 0) Tag('$open to settle', icon: Icons.timelapse, color: Theme.of(context).colorScheme.due),
      ]),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(db.shown(sharesOf(o.expenses)[me] ?? 0), style: Theme.of(context).textTheme.titleSmall),
        Text('of ${db.shown(o.total)}', style: Theme.of(context).textTheme.bodySmall),
      ]),
      onTap: () => openRecord(context, Kind.outing, o.id),
    );
  }
}

class OutingsPage extends ConsumerWidget {
  const OutingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), now = ref.watch(clockProvider);
    final month = db.outings.where((o) => o.on.year == now.year && o.on.month == now.month);
    void add() => context.push('/outing/new');
    return Scaffold(
      appBar: AppBar(title: const Text('Outings'), actions: [IconButton(icon: const Icon(Icons.add), tooltip: 'New outing', onPressed: add), const SizedBox(width: 8)]),
      body: PageBody(children: [
        if (db.outings.isEmpty)
          Empty(Icons.groups_outlined, 'No outings yet', 'Add who came and what each person paid. LifeOS works out who owes what.', action: 'New outing', onAction: add)
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(child: Figure('Your share this month', db.shown(month.fold(0, (s, o) => s + (sharesOf(o.expenses)[me] ?? 0))))),
                Expanded(child: Figure('Outings this month', '${month.length}')),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Section('Outings', count: db.outings.length, children: [for (final o in db.outings) OutingTile(o)]),
        ],
      ]),
    );
  }
}

class OutingEditor extends ConsumerStatefulWidget {
  const OutingEditor({super.key, required this.id, required this.start});
  final String? id;
  final Json start;
  @override
  ConsumerState<OutingEditor> createState() => _OutingEditorState();
}

class _OutingEditorState extends ConsumerState<OutingEditor> {
  late final String _id = widget.id ?? newId();
  late Json _row;
  late final TextEditingController _title, _notes;
  bool _missing = false;
  late bool _dirty = false;

  @override
  void initState() {
    super.initState();
    final found = widget.id == null ? null : ref.read(dbProvider).row('outings', widget.id);
    _missing = widget.id != null && (found == null || found['deleted_at'] != null);
    _row = {'on_date': isoDay(DateTime.now()), 'person_ids': <String>[], 'expenses': <Json>[], ...?found, if (found == null) ...widget.start, 'id': _id};
    _title = TextEditingController(text: _row['title'] as String?);
    _notes = TextEditingController(text: _row['notes'] as String?);
  }

  void _set(String k, Object? v) => setState(() {
    _row[k] = v;
    _dirty = true;
  });

  void _people(List<String> next) {
    final used = {for (final e in Outing(_row).expenses) ...[e['by'], ...e['for'] as List]};
    final gone = Outing(_row).personIds.where((p) => !next.contains(p) && used.contains(p)).firstOrNull;
    if (gone != null) return toast('${_name(ref.read(dbProvider), gone)} is part of an expense. Change that expense first.');
    _set('person_ids', next);
  }

  Future<bool> _save() async {
    if (_title.text.trim().isEmpty) {
      toast('Give the outing a name.');
      return false;
    }
    return attempt(() => ref.read(storeProvider.notifier).save(Kind.outing, {..._row, 'title': _title.text.trim(), 'notes': _notes.text.trim()}),
        done: 'Outing saved. Money is up to date.');
  }

  Future<void> _expense([int? index]) async {
    final o = Outing(_row), db = ref.read(dbProvider), everyone = [me, ...o.personIds];
    if (o.personIds.isEmpty) return toast('Add the people who came first.');
    final old = index == null ? null : o.expenses[index];
    final title = TextEditingController(text: old?['t'] as String?), amount = TextEditingController(text: old == null ? '' : plainMoney(old['amount'] as int));
    var by = old?['by'] as String? ?? me;
    final shared = {...(old?['for'] as List? ?? everyone).cast<String>()};
    final result = await showDialog<Object>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) {
        final value = parseMoney(amount.text) ?? 0, valid = value > 0 && shared.isNotEmpty;
        return AlertDialog(
          title: Text(old == null ? 'Add an expense' : 'Edit expense'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(
                  controller: amount, autofocus: true, onChanged: (_) => set(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Total amount', prefixText: currencies[db.currency]),
                ),
                const SizedBox(height: 12),
                TextField(controller: title, onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'What for?')),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final i in outingIdeas) ChoiceChip(label: Text(i), selected: title.text == i, onSelected: (_) => set(() => title.text = i)),
                ]),
                const SizedBox(height: 16),
                const Text('Who paid?'),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final p in everyone) ChoiceChip(label: Text(_name(db, p)), selected: by == p, onSelected: (_) => set(() => by = p)),
                ]),
                const SizedBox(height: 16),
                const Text('Who shared it?'),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final p in everyone)
                    FilterChip(label: Text(_name(db, p)), selected: shared.contains(p), onSelected: (v) => set(() => v ? shared.add(p) : shared.remove(p))),
                ]),
                if (valid) Padding(padding: const EdgeInsets.only(top: 12), child: Text('About ${db.money((value / shared.length).round())} each')),
              ]),
            ),
          ),
          actions: [
            if (old != null) TextButton(onPressed: () => Navigator.pop(d, 'delete'), child: const Text('Remove')),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close')),
            FilledButton(
              onPressed: !valid ? null : () => Navigator.pop(d, <String, dynamic>{
                't': title.text.trim().isEmpty ? 'Expense' : title.text.trim(), 'amount': value, 'by': by,
                'for': [for (final p in everyone) if (shared.contains(p)) p],
              }),
              child: const Text('Done'),
            ),
          ],
        );
      }),
    );
    if (result == null || !mounted) return;
    final list = [...o.expenses];
    if (result == 'delete') {
      list.removeAt(index!);
    } else if (index == null) {
      list.add(result as Json);
    } else {
      list[index] = result as Json;
    }
    _set('expenses', list);
  }

  String _summary(Db db, List<Transfer> transfers) => [
    '${_title.text.trim().isEmpty ? 'Outing' : _title.text.trim()}, ${dayLabel(Outing(_row).on, DateTime.now())}',
    'Total: ${db.money(Outing(_row).total)}',
    for (final t in transfers) _line(db, t),
  ].join('\n');

  static String _line(Db db, Transfer t) => t.from == me
      ? 'You owe ${_name(db, t.to)} ${db.money(t.amount)}'
      : '${_name(db, t.from)} owes ${t.to == me ? 'you' : _name(db, t.to)} ${db.money(t.amount)}';

  Future<void> _delete() async {
    await moveToTrash(ref.read(storeProvider.notifier), Kind.outing, _id, _title.text);
    if (!mounted) return;
    setState(() => _dirty = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.canPop() ? context.pop() : context.go('/money'));
  }

  @override
  Widget build(BuildContext context) {
    if (_missing) return const NotFound();
    final db = ref.watch(dbProvider), o = Outing(_row), shares = sharesOf(o.expenses);
    final transfers = ref.read(storeProvider.notifier).outingTransfers(_id, o.expenses);
    final dues = db.commitments.where((c) => c.outingId == _id).toList();
    return EditorScaffold(
      title: widget.id == null ? 'New outing' : 'Outing', dirty: _dirty, onSave: _save,
      actions: [if (widget.id != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _delete)],
      children: [
        TextField(
          controller: _title, autofocus: widget.id == null, textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() => _dirty = true), decoration: const InputDecoration(labelText: 'Name, such as Dinner at the beach'),
        ),
        FieldTile(
          icon: Icons.event_outlined, label: 'Date', value: dayLabel(o.on, DateTime.now()),
          onTap: () async {
            final d = await pickDay(context, o.on);
            if (d != null) _set('on_date', isoDay(d));
          },
        ),
        Text('Who came with you?', style: Theme.of(context).textTheme.titleMedium),
        PeopleField(ids: o.personIds, onChanged: _people),
        Section(
          o.expenses.isEmpty ? 'Expenses' : 'Expenses, ${db.shown(o.total)} in total',
          trailing: TextButton.icon(icon: const Icon(Icons.add), label: const Text('Add'), onPressed: _expense),
          children: [
            if (o.expenses.isEmpty) const ListTile(title: Text('Nothing added yet')),
            for (final (i, e) in o.expenses.indexed)
              ListTile(
                title: Text('${e['t']}'),
                subtitle: Text('${_name(db, e['by'] as String)} paid, shared by ${(e['for'] as List).map((p) => _name(db, p as String)).join(', ')}'),
                trailing: Text(db.shown(e['amount'] as int)), onTap: () => _expense(i),
              ),
          ],
        ),
        if (shares.isNotEmpty) ...[
          Section("Each person's share", children: [
            for (final s in shares.entries) ListTile(dense: true, title: Text(_name(db, s.key)), trailing: Text(db.shown(s.value))),
          ]),
          Section('To settle', children: [
            if (transfers.isEmpty) const ListTile(leading: Icon(Icons.check_circle_outline), title: Text('Everyone is settled')),
            for (final t in transfers)
              ListTile(
                leading: Icon(t.from == me ? Icons.north_east : Icons.south_west), title: Text(_line(db, t)),
                trailing: IconButton(
                  icon: const Icon(Icons.copy), tooltip: 'Copy amount',
                  onPressed: () => attempt(() => Platform.copy(plainMoney(t.amount)), done: 'Copied ${plainMoney(t.amount)}'),
                ),
              ),
          ]),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(icon: const Icon(Icons.open_in_new), label: const Text('Open GPay'), onPressed: Platform.openGPay),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy), label: const Text('Copy amounts'),
              onPressed: () => attempt(() => Platform.copy(_summary(db, transfers)), done: 'Amounts copied'),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.share_outlined), label: const Text('Share'),
              onPressed: () => attempt(() async {
                final text = _summary(db, transfers);
                if (!await Platform.share(text)) Platform.openUrl('https://wa.me/?text=${Uri.encodeComponent(text)}');
              }),
            ),
          ]),
          const Text('GPay cannot be filled in from here, so enter the split there. Then record each payment below.'),
        ],
        if (dues.isNotEmpty) Section('Track payments', children: [for (final c in dues) CommitmentTile(c)]),
        TextField(
          controller: _notes, minLines: 2, maxLines: 5, onChanged: (_) => setState(() => _dirty = true),
          decoration: const InputDecoration(labelText: 'Notes', alignLabelWithHint: true),
        ),
        if (widget.id != null) LinksField(kind: Kind.outing, id: _id),
      ],
    );
  }
}
