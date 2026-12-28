import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart' show NotFound;
import '../app/theme.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/reminders.dart';
import '../core/store.dart';
import '../shared/schedule_fields.dart';
import '../shared/widgets.dart';
import 'money.dart';
import 'tasks.dart';

const _dateIcons = {
  'birthday': Icons.cake_outlined,
  'anniversary': Icons.favorite_outline,
  'appointment': Icons.event_available_outlined,
  'renewal': Icons.autorenew,
  'custom': Icons.star_outline,
};

class DateTile extends ConsumerWidget {
  const DateTile(this.item, this.day, {super.key});
  final ImportantDate item;

  /// The occurrence being shown.
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider), person = ref.watch(dbProvider).person(item.personId);
    return ListTile(
      leading: Icon(_dateIcons[item.type]),
      title: Text([item.title, ?item.milestone(day)].join(', ')),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(spacing: 12, runSpacing: 4, children: [
          dueTag(context, day, now, minute: item.minute),
          Tag(dateTypes[item.type]!),
          if (person != null) Tag(person.name, icon: Icons.person_outline),
        ]),
      ),
      onTap: () => openRecord(context, Kind.date, item.id),
    );
  }
}

enum _Show { tasks('Tasks'), pay('To pay'), receive('To receive'), dates('Dates');

  const _Show(this.label);
  final String label;
}

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});
  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime _day = dateOnly(DateTime.now());
  late DateTime _month = DateTime(_day.year, _day.month);
  bool _agenda = false;
  final _show = {..._Show.values};

  Color _color(_Show s) {
    final c = Theme.of(context).colorScheme;
    return switch (s) { _Show.tasks => c.primary, _Show.pay => c.due, _Show.receive => c.good, _Show.dates => c.tertiary };
  }

  List<(_Show, Widget)> _on(Db db, DateTime day) => [
    if (_show.contains(_Show.dates))
      for (final d in db.dates.where((d) => d.fallsOn(day))) (_Show.dates, DateTile(d, day)),
    if (_show.contains(_Show.tasks))
      for (final t in db.tasks.where((t) => t.due == day && t.status != 'cancelled').toList()..sort(byTimeThenPriority)) (_Show.tasks, TaskTile(t)),
    for (final c in db.commitments.where((c) => c.due == day && c.closedAs == null))
      if (_show.contains(c.isPay ? _Show.pay : _Show.receive)) (c.isPay ? _Show.pay : _Show.receive, CommitmentTile(c)),
  ];

  Future<void> _add() async {
    final day = isoDay(_day);
    final pick = await choose(context, 'Add on ${DateFormat('d MMMM').format(_day)}', {
      'task': 'Task', 'pay': 'Payment to make', 'receive': 'Money to receive', 'date': 'Birthday, event or renewal',
    });
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'task':
        context.push('/task/new', extra: {'due_on': day});
      case 'date':
        context.push('/date/new', extra: {'on_date': day});
      default:
        context.push('/commitment/new', extra: {'direction': pick, 'due_on': day});
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider)), theme = Theme.of(context);
    final grid = _agenda ? const SizedBox.shrink() : _grid(db, today);
    final selected = _agenda ? const <(_Show, Widget)>[] : _on(db, _day);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar'),
        actions: [
          IconButton(
            icon: Icon(_agenda ? Icons.calendar_view_month : Icons.view_agenda_outlined), tooltip: _agenda ? 'Month view' : 'Agenda view',
            onPressed: () => setState(() => _agenda = !_agenda),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageBody(children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in _Show.values)
            FilterChip(
              label: Text(s.label), selected: _show.contains(s), avatar: Icon(Icons.circle, size: 12, color: _color(s)), showCheckmark: false,
              onSelected: (on) => setState(() => on ? _show.add(s) : _show.remove(s)),
            ),
        ]),
        const SizedBox(height: 12),
        grid,
        if (_agenda) ..._agendaList(db, today)
        else ...[
          const SizedBox(height: 16),
          if (selected.isEmpty)
            Row(children: [
              Expanded(child: Text('Nothing on ${DateFormat('EEEE, d MMMM').format(_day)}', style: theme.textTheme.titleMedium)),
              TextButton.icon(icon: const Icon(Icons.add), label: const Text('Add'), onPressed: _add),
            ])
          else
            Section(DateFormat('EEEE, d MMMM').format(_day),
                trailing: IconButton(icon: const Icon(Icons.add), tooltip: 'Add on this day', onPressed: _add),
                children: [for (final (_, w) in selected) w]),
        ],
      ]),
    );
  }

  Widget _grid(Db db, DateTime today) {
    final theme = Theme.of(context), c = theme.colorScheme;
    final weekStart = db.profile['week_start'] as int? ?? 1;
    final first = addDays(_month, -((_month.weekday - weekStart) % 7));
    final weeks = ((daysBetween(first, _month) + lastDayOf(_month.year, _month.month)) / 7).ceil();
    void month(int by) => setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _day = _month.year == today.year && _month.month == today.month ? today : _month;
    });

    Widget cell(DateTime d) {
      final types = {for (final (s, _) in _on(db, d)) s}, selected = d == _day, inMonth = d.month == _month.month;
      final names = types.map((t) => t.label).join(', ');
      return Expanded(
        child: Semantics(
          button: true, selected: selected, label: '${DateFormat('d MMMM').format(d)}${names.isEmpty ? '' : ', $names'}', excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _day = d),
            child: Container(
              height: 52, margin: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10), color: selected ? c.primaryContainer : null,
                border: d == today ? Border.all(color: c.primary, width: 1.5) : null,
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('${d.day}', style: TextStyle(
                  color: selected ? c.onPrimaryContainer : inMonth ? c.onSurface : c.outline,
                  fontWeight: d == today ? FontWeight.w700 : null,
                )),
                const SizedBox(height: 4),
                SizedBox(height: 6, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final t in types)
                    Container(width: 6, height: 6, margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(color: _color(t), shape: BoxShape.circle)),
                ])),
              ]),
            ),
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(children: [
          Row(children: [
            IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Previous month', onPressed: () => month(-1)),
            Expanded(child: Text(DateFormat.yMMMM().format(_month), textAlign: TextAlign.center, style: theme.textTheme.titleMedium)),
            TextButton(
              onPressed: () => setState(() {
                _day = today;
                _month = DateTime(today.year, today.month);
              }), child: const Text('Today'),
            ),
            IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Next month', onPressed: () => month(1)),
          ]),
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(child: Text(DateFormat.E().format(addDays(first, i)), textAlign: TextAlign.center, style: theme.textTheme.bodySmall)),
          ]),
          const SizedBox(height: 4),
          for (var w = 0; w < weeks; w++) Row(children: [for (var i = 0; i < 7; i++) cell(addDays(first, w * 7 + i))]),
        ]),
      ),
    );
  }

  List<Widget> _agendaList(Db db, DateTime today) {
    final days = [
      for (var i = 0; i < 60; i++)
        if (_on(db, addDays(today, i)) case final items when items.isNotEmpty) (addDays(today, i), items),
    ];
    if (days.isEmpty) return const [Empty(Icons.calendar_month_outlined, 'Nothing in the next 60 days', 'Items with a date appear here.')];
    return [
      for (final (d, items) in days)
        Section(daysBetween(today, d) < 2 ? dayLabel(d, today) : DateFormat('EEEE, d MMMM').format(d), children: [for (final (_, w) in items) w]),
    ];
  }
}

class DateEditor extends ConsumerStatefulWidget {
  const DateEditor({super.key, required this.id, required this.start});
  final String? id;
  final Json start;
  @override
  ConsumerState<DateEditor> createState() => _DateEditorState();
}

class _DateEditorState extends ConsumerState<DateEditor> {
  late Json _row;
  late final TextEditingController _title, _notes;
  bool _missing = false;
  late bool _dirty = widget.id == null && widget.start['title'] != null;

  /// Default reminders follow the type until the user changes them.
  late bool _ownReminders = widget.id != null;

  @override
  void initState() {
    super.initState();
    final found = widget.id == null ? null : ref.read(dbProvider).row('important_dates', widget.id);
    _missing = widget.id != null && (found == null || found['deleted_at'] != null);
    _row = {
      'type': 'birthday', 'yearly': true, 'year_known': false, 'reminders': ReminderSpec.defaults(Kind.date, type: 'birthday'),
      ...?found, if (found == null) ...widget.start,
    };
    _title = TextEditingController(text: _row['title'] as String?);
    _notes = TextEditingController(text: _row['notes'] as String?);
  }

  void _set(String k, Object? v) => setState(() {
    _row[k] = v;
    _dirty = true;
  });

  void _type(String type) {
    final yearly = type == 'birthday' || type == 'anniversary';
    _row
      ..['yearly'] = yearly
      ..['year_known'] = !yearly;
    if (!_ownReminders) _row['reminders'] = ReminderSpec.defaults(Kind.date, type: type, timed: _row['at_minute'] != null);
    _set('type', type);
  }

  Future<bool> _save() async {
    if (_title.text.trim().isEmpty || _row['on_date'] == null) {
      toast(_title.text.trim().isEmpty ? 'Give it a title.' : 'Choose a date.');
      return false;
    }
    final store = ref.read(storeProvider.notifier), inbox = _row.remove('_inbox') as String?;
    _row.remove('_rule');
    return attempt(() async {
      await store.save(Kind.date, {..._row, 'title': _title.text.trim(), 'notes': _notes.text.trim()});
      if (inbox != null) await store.trash(Kind.inbox, inbox);
    }, done: 'Date saved');
  }

  Future<void> _delete() async {
    await moveToTrash(ref.read(storeProvider.notifier), Kind.date, widget.id!, _title.text);
    if (!mounted) return;
    setState(() => _dirty = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.canPop() ? context.pop() : context.go('/calendar'));
  }

  @override
  Widget build(BuildContext context) {
    if (_missing) return const NotFound();
    final db = ref.watch(dbProvider), d = ImportantDate(_row), on = parseDay(_row['on_date']);
    return EditorScaffold(
      title: widget.id == null ? 'New date' : 'Date', dirty: _dirty, onSave: _save,
      actions: [if (widget.id != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _delete)],
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in dateTypes.entries) ChoiceChip(label: Text(t.value), selected: d.type == t.key, onSelected: (_) => _type(t.key)),
        ]),
        TextField(
          controller: _title, autofocus: widget.id == null, textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() => _dirty = true), decoration: const InputDecoration(labelText: 'Title'),
        ),
        FieldTile(
          icon: Icons.event_outlined, label: 'Date',
          value: on == null ? null : DateFormat(d.yearly && !d.yearKnown ? 'd MMMM' : 'd MMMM yyyy').format(on),
          onTap: () async {
            final p = await pickDay(context, on);
            if (p == null) return;
            if (d.yearly && p.year < DateTime.now().year) _row['year_known'] = true;
            _set('on_date', isoDay(p));
          },
        ),
        FieldTile(
          icon: Icons.schedule, label: 'Time (optional)', value: d.minute == null ? null : minuteLabel(d.minute!),
          onTap: () async {
            final m = await pickMinute(context, d.minute);
            if (m != null) _set('at_minute', m);
          },
          onClear: () => _set('at_minute', null),
        ),
        Card(
          child: Column(children: [
            SwitchListTile(value: d.yearly, onChanged: (v) => _set('yearly', v), title: const Text('Repeats every year')),
            if (d.yearly)
              SwitchListTile(
                value: d.yearKnown, onChanged: (v) => _set('year_known', v), title: const Text('The year is correct'),
                subtitle: const Text('Shows the age or number of years'),
              ),
          ]),
        ),
        RemindersField(
          specs: d.maps('reminders'), hasDate: true, hasTime: d.minute != null,
          onChanged: (v) {
            _ownReminders = true;
            _set('reminders', v);
          },
        ),
        FieldTile(
          icon: Icons.person_outline, label: 'Person (optional)', value: db.person(d.personId)?.name,
          onTap: () async {
            final p = await pickPerson(context, ref);
            if (p == null) return;
            if (_title.text.trim().isEmpty && d.type == 'birthday') _title.text = "${ref.read(dbProvider).person(p)!.name}'s birthday";
            _set('person_id', p);
          },
          onClear: () => _set('person_id', null),
        ),
        TextField(
          controller: _notes, minLines: 2, maxLines: 6, onChanged: (_) => setState(() => _dirty = true),
          decoration: const InputDecoration(labelText: 'Notes', alignLabelWithHint: true),
        ),
        TagsField(tags: d.tags, onChanged: (v) => _set('tags', v)),
        if (widget.id != null) LinksField(kind: Kind.date, id: widget.id!),
      ],
    );
  }
}
