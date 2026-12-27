import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/capture_parser.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/reminders.dart';
import '../core/store.dart';
import '../shared/widgets.dart';

const _typeLabels = {
  CaptureType.task: 'Task',
  CaptureType.pay: 'To pay',
  CaptureType.receive: 'To receive',
  CaptureType.expense: 'Expense',
  CaptureType.note: 'Note',
  CaptureType.date: 'Date',
  CaptureType.inbox: 'Inbox',
};

/// Opens quick capture. With [inbox], converts that item and keeps its original text.
Future<void> showCapture(BuildContext context, {Rec? inbox}) => showModalBottomSheet<void>(
  context: context, isScrollControlled: true, useRootNavigator: true, showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (_) => _CaptureSheet(inbox),
);

class _CaptureSheet extends ConsumerStatefulWidget {
  const _CaptureSheet(this.inbox);
  final Rec? inbox;
  @override
  ConsumerState<_CaptureSheet> createState() => _CaptureSheetState();
}

class _CaptureSheetState extends ConsumerState<_CaptureSheet> {
  static const _draft = 'capture';
  late final _text = TextEditingController(text: widget.inbox?.text('text') ?? Platform.load(_draft));
  CaptureType? _chosen;
  final _dropped = <String>{};
  bool _busy = false;

  /// What was understood, minus the parts the user removed or changed.
  Capture get _parsed {
    final c = parseCapture(_text.text, DateTime.now(), [for (final p in ref.read(dbProvider).people) p.name]);
    if (_chosen != null) c.type = _chosen!;
    if (_dropped.contains('day')) {
      c.day = c.minute = c.rule = null;
    }
    if (_dropped.contains('minute')) c.minute = null;
    if (_dropped.contains('rule')) c.rule = null;
    if (_dropped.contains('person')) c.person = null;
    if (c.title.isEmpty) c.title = c.raw;
    return c;
  }

  Future<String?> _personId(Store store, String? name) async {
    if (name == null) return null;
    final match = ref.read(dbProvider).people.where((p) => p.name.toLowerCase() == name.toLowerCase()).firstOrNull;
    return match?.id ?? await store.save(Kind.person, {'name': name});
  }

  Future<(Kind, Json)> _row(Capture c, Store store) async {
    final person = await _personId(store, c.person);
    final day = c.day == null ? null : isoDay(c.day!);
    final today = isoDay(DateTime.now());
    final origin = widget.inbox == null || widget.inbox!.text('text') == c.title ? '' : widget.inbox!.text('text');
    return switch (c.type) {
      CaptureType.task => (Kind.task, {
        'title': c.title, 'description': origin, 'due_on': day, 'due_minute': c.minute, 'person_ids': [?person],
        'reminders': ReminderSpec.defaults(Kind.task, timed: c.minute != null),
      }),
      CaptureType.pay || CaptureType.receive => (Kind.commitment, {
        'direction': c.type == CaptureType.pay ? 'pay' : 'receive', 'title': c.title, 'amount': c.amount, 'due_on': day,
        'person_id': person, 'notes': origin,
        // Repaying a loan from a friend is not spending.
        'counts_spending': c.type == CaptureType.pay && !RegExp(r'\b(owe|borrowed)\b', caseSensitive: false).hasMatch(c.raw),
        'reminders': day == null ? <Json>[] : ReminderSpec.defaults(Kind.commitment),
      }),
      CaptureType.expense => (Kind.payment, {'title': c.title, 'amount': c.amount, 'paid_on': day ?? today, 'person_id': person, 'note': origin}),
      CaptureType.date => (Kind.date, {
        'title': c.title, 'type': c.dateType, 'on_date': day ?? today, 'at_minute': c.minute, 'person_id': person, 'notes': origin,
        'yearly': c.dateType != 'custom', 'year_known': c.dateType == 'custom',
        'reminders': ReminderSpec.defaults(Kind.date, timed: c.minute != null, type: c.dateType),
      }),
      CaptureType.note => (Kind.note, {
        'title': '', 'content': c.raw,
        'category_id': ref.read(dbProvider).categories
            .where((x) => x.kind == 'note' && x.name == 'Ideas' && c.raw.toLowerCase().contains('idea')).firstOrNull?.id,
      }),
      CaptureType.inbox => (Kind.inbox, {'text': c.raw}),
    };
  }

  void _finish() {
    if (widget.inbox == null) Platform.store(_draft, '');
    Navigator.pop(context);
  }

  Future<void> _save({bool details = false}) async {
    final c = _parsed;
    if (c.raw.isEmpty || _busy) return;
    final needsAmount = const {CaptureType.pay, CaptureType.receive, CaptureType.expense}.contains(c.type);
    if (needsAmount && c.amount == null && !details) return toast('Add an amount, such as 1800.');
    if (c.type == CaptureType.date && c.day == null && !details) return toast('Add a date, such as 14 March.');
    setState(() => _busy = true);
    final store = ref.read(storeProvider.notifier), router = GoRouter.of(context), inbox = widget.inbox;
    final ok = await attempt(() async {
      final (kind, row) = await _row(c, store);
      if (details) {
        router.push('/${kind.name}/new', extra: {...row, if (c.rule != null) '_rule': c.rule!.toJson(), if (inbox != null) '_inbox': inbox.id});
        return;
      }
      if (kind == Kind.inbox && inbox != null) return;
      if (kind == Kind.task || kind == Kind.commitment) {
        await store.saveRepeating(kind, row, c.rule);
      } else {
        await store.save(kind, row);
      }
      if (inbox != null) await store.trash(Kind.inbox, inbox.id);
      toast(kind == Kind.inbox ? 'Saved to Inbox' : 'Saved: ${kind == Kind.note ? 'note' : c.title}');
    });
    if (!mounted) return;
    ok ? _finish() : setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), now = DateTime.now(), c = _parsed, theme = Theme.of(context);
    Widget chip(String key, IconData icon, String label) => InputChip(
      avatar: Icon(icon, size: 18), label: Text(label), deleteButtonTooltipMessage: 'Remove',
      onDeleted: () => setState(() => _dropped.add(key)),
    );
    final record = c.type != CaptureType.inbox && c.type != CaptureType.note;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _text, autofocus: true, minLines: 1, maxLines: 5, textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'What do you want to remember?', hintText: 'Pay electricity 1800 on 5 Jan'),
            onSubmitted: (_) => _save(),
            onChanged: (v) {
              if (widget.inbox == null) Platform.store(_draft, v);
              setState(() => _dropped.clear());
            },
          ),
          if (c.raw.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in _typeLabels.entries)
                ChoiceChip(label: Text(t.value), selected: c.type == t.key, onSelected: (_) => setState(() => _chosen = t.key)),
            ]),
            const SizedBox(height: 16),
            Text(c.type == CaptureType.note ? c.raw : c.title, style: theme.textTheme.titleMedium),
            if (record) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 4, children: [
                if (c.amount != null) Chip(avatar: const Icon(Icons.payments_outlined, size: 18), label: Text(db.money(c.amount!))),
                if (c.day != null) chip('day', Icons.event_outlined, dayLabel(c.day!, now)),
                if (c.minute != null) chip('minute', Icons.schedule, minuteLabel(c.minute!)),
                if (c.rule != null) chip('rule', Icons.repeat, c.rule!.label),
                if (c.person != null) chip('person', Icons.person_outline, c.person!),
              ]),
            ],
            if (c.type == CaptureType.inbox)
              Padding(padding: const EdgeInsets.only(top: 4), child: Text('Saved as written. You can sort it later.', style: theme.textTheme.bodySmall)),
          ],
          const SizedBox(height: 20),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (c.raw.isNotEmpty && c.type != CaptureType.inbox)
              TextButton(onPressed: _busy ? null : () => _save(details: true), child: const Text('Add details')),
            const SizedBox(width: 8),
            FilledButton(onPressed: c.raw.isEmpty || _busy ? null : _save, child: Text(_busy ? 'Saving' : 'Save')),
          ]),
        ]),
      ),
    );
  }
}

class InboxPage extends ConsumerWidget {
  const InboxPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(dbProvider).inbox, now = ref.watch(clockProvider), store = ref.read(storeProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Inbox')),
      body: PageBody(children: [
        if (items.isEmpty)
          Empty(Icons.inbox_outlined, 'Inbox is empty', 'Quick notes that need sorting later wait here.',
              action: 'Quick add', onAction: () => showCapture(context))
        else
          Card(
            child: Column(children: [
              for (final i in items)
                ListTile(
                  title: Text(i.text('text')), subtitle: Text('Added ${dayLabel(i.createdAt, now).toLowerCase()}. Tap to sort.'),
                  onTap: () => showCapture(context, inbox: i),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline), tooltip: 'Delete',
                    onPressed: () => attempt(() async {
                      await store.trash(Kind.inbox, i.id);
                      toast('Moved to trash', action: 'Undo', onAction: () => store.restore(Kind.inbox, i.id));
                    }),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}
