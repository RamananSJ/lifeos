import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart';
import '../app/theme.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'calendar.dart';
import 'money.dart';
import 'notes.dart';
import 'tasks.dart';

/// Positive when they owe you, negative when you owe them.
int balanceWith(Db db, String person) => db.commitments
    .where((c) => c.personId == person)
    .fold(0, (s, c) => s + (c.isPay ? -db.outstanding(c) : db.outstanding(c)));

String balanceText(Db db, int b) =>
    b == 0 ? 'Settled up' : b > 0 ? 'Owes you ${db.shown(b)}' : 'You owe ${db.shown(-b)}';

Future<void> _add(BuildContext context, WidgetRef ref) async {
  final name = await askText(context, 'Add a person');
  if (name == null || name.isEmpty) return;
  await attempt(() async {
    final id = await ref.read(storeProvider.notifier).save(Kind.person, {'name': name});
    if (context.mounted) openRecord(context, Kind.person, id);
  });
}

class PeoplePage extends ConsumerWidget {
  const PeoplePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('People'),
        actions: [IconButton(icon: const Icon(Icons.person_add_alt), tooltip: 'Add a person', onPressed: () => _add(context, ref))],
      ),
      body: PageBody(children: [
        if (db.people.isEmpty)
          Empty(Icons.people_outline, 'No people yet', 'Add someone to see their dues, dates, tasks and notes together.',
              action: 'Add a person', onAction: () => _add(context, ref))
        else
          Card(
            child: Column(children: [
              for (final p in db.people)
                ListTile(
                  leading: CircleAvatar(child: Text(p.name.characters.first.toUpperCase())), title: Text(p.name),
                  subtitle: Text(balanceText(db, balanceWith(db, p.id))), onTap: () => openRecord(context, Kind.person, p.id),
                ),
            ]),
          ),
      ]),
    );
  }
}

class PersonPage extends ConsumerWidget {
  const PersonPage(this.id, {super.key});
  final String id;

  Future<void> _merge(BuildContext context, WidgetRef ref, Person p) async {
    final into = await pickPerson(context, ref, exclude: {id});
    if (into == null || !context.mounted) return;
    final target = ref.read(dbProvider).person(into)!;
    if (!await confirm(context, 'Merge into ${target.name}?', 'Everything linked to ${p.name} moves to ${target.name}. This cannot be undone.', 'Merge')) return;
    if (await attempt(() => ref.read(storeProvider.notifier).movePerson(id, into), done: 'Merged into ${target.name}') && context.mounted) {
      context.pushReplacement('/person/$into');
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Person p, int linked) async {
    final store = ref.read(storeProvider.notifier);
    if (linked == 0) {
      await moveToTrash(store, Kind.person, id, p.name);
    } else {
      final pick = await choose(context, '${p.name} has $linked linked ${linked == 1 ? 'item' : 'items'}', {
        'merge': 'Move them to someone else', 'unlink': 'Keep them without a person',
      });
      if (pick == null || !context.mounted) return;
      if (pick == 'merge') return _merge(context, ref, p);
      if (!await attempt(() => store.movePerson(id, null), done: 'Moved ${p.name} to trash')) return;
    }
    if (context.mounted) context.canPop() ? context.pop() : context.go('/people');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), p = db.person(id), now = ref.watch(clockProvider), store = ref.read(storeProvider.notifier);
    if (p == null) return const NotFound();
    final scheme = Theme.of(context).colorScheme;
    final tasks = db.tasks.where((t) => t.personIds.contains(id)).toList()..sort((a, b) => a.open == b.open ? 0 : a.open ? -1 : 1);
    final money = db.commitments.where((c) => c.personId == id).toList()..sort((a, b) => db.isOpen(a) == db.isOpen(b) ? 0 : db.isOpen(a) ? -1 : 1);
    final dates = db.dates.where((d) => d.personId == id).toList();
    final notes = db.notes.where((n) => n.personIds.contains(id)).toList();
    final expenses = db.payments.where((x) => x.commitmentId == null && x.personId == id).toList();
    final linked = tasks.length + money.length + dates.length + notes.length + expenses.length;
    final balance = balanceWith(db, id);

    Future<void> edit(String field, String title, String label) async {
      final v = await askText(context, title, initial: p.text(field), label: label);
      if (v == null || field == 'name' && v.isEmpty) return;
      await attempt(() => store.save(Kind.person, {...p.j, field: v}));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Rename', onPressed: () => edit('name', 'Rename', 'Name')),
          PopupMenuButton<String>(
            tooltip: 'More', onSelected: (a) => a == 'merge' ? _merge(context, ref, p) : _delete(context, ref, p, linked),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'merge', child: Text('Merge with someone')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: PageBody(children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Figure('Balance', balanceText(db, balance), color: balance == 0 ? null : balance > 0 ? scheme.good : scheme.due),
          ),
        ),
        const SizedBox(height: 12),
        FieldTile(icon: Icons.phone_outlined, label: 'Phone', value: p.phone.isEmpty ? null : p.phone, onTap: () => edit('phone', 'Phone', 'Phone number')),
        if (p.phone.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(icon: const Icon(Icons.call_outlined), label: const Text('Call'),
                onPressed: () => Platform.openUrl('tel:${p.phone.replaceAll(RegExp(r'[^\d+]'), '')}')),
          ),
        const SizedBox(height: 12),
        FieldTile(icon: Icons.notes, label: 'About', value: p.notes.isEmpty ? null : p.notes, onTap: () => edit('notes', 'About ${p.name}', 'Notes')),
        const SizedBox(height: 12),
        TagsField(tags: p.tags, onChanged: (v) => attempt(() => store.save(Kind.person, {...p.j, 'tags': v}))),
        const SizedBox(height: 12),
        LinksField(kind: Kind.person, id: id),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (!dates.any((d) => d.type == 'birthday'))
            OutlinedButton.icon(icon: const Icon(Icons.cake_outlined), label: const Text('Add birthday'),
                onPressed: () => context.push('/date/new', extra: {'title': "${p.name}'s birthday", 'person_id': id})),
          OutlinedButton.icon(icon: const Icon(Icons.payments_outlined), label: const Text('Add money'),
              onPressed: () => context.push('/commitment/new', extra: {'direction': 'receive', 'person_id': id})),
          OutlinedButton.icon(icon: const Icon(Icons.add_task), label: const Text('Add task'),
              onPressed: () => context.push('/task/new', extra: {'person_ids': [id]})),
        ]),
        const SizedBox(height: 16),
        if (money.isNotEmpty) Section('Money', count: money.length, children: [for (final c in money) CommitmentTile(c)]),
        if (expenses.isNotEmpty) Section('Expenses', count: expenses.length, children: [for (final x in expenses) PaymentTile(x)]),
        if (dates.isNotEmpty) Section('Dates', count: dates.length, children: [for (final d in dates) DateTile(d, d.next(dateOnly(now)) ?? d.on)]),
        if (tasks.isNotEmpty) Section('Tasks', count: tasks.length, children: [for (final t in tasks) TaskTile(t)]),
        if (notes.isNotEmpty) Section('Notes', count: notes.length, children: [for (final n in notes) NoteTile(n)]),
      ]),
    );
  }
}
