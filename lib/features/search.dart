import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'calendar.dart';
import 'money.dart';
import 'notes.dart';
import 'tasks.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  String _q = '';
  Kind? _kind;
  bool? _open;
  int? _days;

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), now = ref.watch(clockProvider);
    final hits = searchAll(db, _q).where((h) {
      final (kind, row) = h;
      if (_kind != null && kind != _kind) return false;
      if (_days != null && now.difference(Rec(row).updatedAt).inDays > _days!) return false;
      if (_open == null) return true;
      return switch (kind) {
        Kind.task => Task(row).open == _open,
        Kind.commitment => db.isOpen(Commitment(row)) == _open,
        _ => false,
      };
    }).toList();
    Widget tile(Kind kind, Json row) => switch (kind) {
      Kind.task => TaskTile(Task(row)),
      Kind.commitment => CommitmentTile(Commitment(row)),
      Kind.payment => PaymentTile(Payment(row)),
      Kind.note => NoteTile(Note(row)),
      Kind.date => DateTile(ImportantDate(row), ImportantDate(row).next(dateOnly(now)) ?? ImportantDate(row).on),
      _ => ListTile(title: Text(db.titleOf(kind, row)), subtitle: Text(kind.label), onTap: () => openRecord(context, kind, row['id'] as String)),
    };
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true, onChanged: (v) => setState(() => _q = v),
          decoration: const InputDecoration(
            hintText: 'Search titles, notes, #tags, people or amounts', filled: false,
            border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
          ),
        ),
      ),
      body: PageBody(children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilterMenu<Kind>(label: 'Type', value: _kind, options: {for (final k in Kind.values) k: k.label}, onChanged: (v) => setState(() => _kind = v)),
          FilterMenu<bool>(label: 'Status', value: _open, options: const {true: 'Open', false: 'Finished'}, onChanged: (v) => setState(() => _open = v)),
          FilterMenu<int>(label: 'Changed', value: _days, options: const {7: 'Last 7 days', 30: 'Last 30 days', 365: 'Last year'},
              onChanged: (v) => setState(() => _days = v)),
        ]),
        const SizedBox(height: 16),
        if (_q.trim().isEmpty)
          const Empty(Icons.search, 'Search everything', 'Find anything you have saved.')
        else if (hits.isEmpty)
          Empty(Icons.search_off, 'Nothing found for "${_q.trim()}"', 'Try fewer words or clear the filters.')
        else
          Section('Results', count: hits.length, children: [for (final (k, r) in hits.take(100)) tile(k, r)]),
      ]),
    );
  }
}
