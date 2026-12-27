import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart';
import '../app/theme.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/recurrence.dart';
import '../core/reminders.dart';
import '../core/store.dart';
import '../shared/schedule_fields.dart';
import '../shared/widgets.dart';
import 'open_action.dart';

int byTimeThenPriority(Task a, Task b) {
  final time = (a.dueMinute ?? 1440).compareTo(b.dueMinute ?? 1440);
  return time != 0 ? time : b.priority.compareTo(a.priority);
}

int _byDue(Task a, Task b) {
  final day = (a.due ?? DateTime(9999)).compareTo(b.due ?? DateTime(9999));
  return day != 0 ? day : byTimeThenPriority(a, b);
}

Future<void> completeTask(Store store, Task t) => attempt(() async {
  final next = await store.finishTask(t);
  toast('Completed "${t.title}"', action: 'Undo', onAction: () => store.reopenTask(t.id, status: t.status, createdNext: next));
});

/// Completes a task, checking first if subtasks are still open.
Future<void> tickTask(BuildContext context, Store store, Task t) async {
  if (!t.open) {
    await attempt(() => store.reopenTask(t.id));
    return;
  }
  final left = t.subtasks.where((s) => s['d'] != true).length;
  if (left > 0 &&
      !await confirm(context, 'Complete with open subtasks?', '$left ${left == 1 ? 'subtask is' : 'subtasks are'} not done.', 'Complete task')) {
    return;
  }
  await completeTask(store, t);
}

/// New day for tasks. Null means dismissed; a null `.$1` clears the date.
Future<(DateTime?,)?> pickNewDay(BuildContext context, DateTime? current) async {
  final today = dateOnly(DateTime.now());
  final pick = await choose<Object>(context, 'Reschedule', {
    today: 'Today', addDays(today, 1): 'Tomorrow', addDays(today, (6 - today.weekday) % 7 == 0 ? 7 : (6 - today.weekday) % 7): 'Saturday',
    addDays(today, 8 - today.weekday): 'Next Monday', 'pick': 'Choose a date', 'none': 'No date',
  });
  if (pick is DateTime) return (pick,);
  if (pick == 'none') return (null,);
  if (pick == null || !context.mounted) return null;
  final d = await pickDay(context, current);
  return d == null ? null : (d,);
}

Json moved(Task t, DateTime? day) => {...t.j, 'due_on': day == null ? null : isoDay(day), if (day == null) 'due_minute': null};

Future<void> moveToTrash(Store store, Kind kind, String id, String title) => attempt(() async {
  await store.trash(kind, id);
  toast('Moved "$title" to trash', action: 'Undo', onAction: () => store.restore(kind, id));
});

class TaskTile extends ConsumerWidget {
  const TaskTile(this.task, {super.key, this.selected, this.onSelect});
  final Task task;

  /// Set while several tasks are being selected.
  final bool? selected;
  final VoidCallback? onSelect;

  Future<void> _reschedule(BuildContext context, Store store) async {
    final day = await pickNewDay(context, task.due);
    if (day != null) await attempt(() => store.save(Kind.task, moved(task, day.$1)), done: 'Rescheduled');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider), store = ref.read(storeProvider.notifier), db = ref.watch(dbProvider);
    final c = Theme.of(context).colorScheme, t = task;
    final done = t.subtasks.where((s) => s['d'] == true).length;
    final tile = ListTile(
      selected: selected ?? false,
      leading: selected != null
          ? Checkbox(value: selected, onChanged: (_) => onSelect?.call())
          : IconButton(
              tooltip: t.open ? 'Complete' : 'Reopen',
              icon: Icon(t.status == 'cancelled' ? Icons.cancel_outlined : t.open ? Icons.radio_button_unchecked : Icons.check_circle,
                  color: t.open ? c.outline : c.primary),
              onPressed: () => tickTask(context, store, t),
            ),
      title: Text(t.title, style: t.open ? null : TextStyle(decoration: TextDecoration.lineThrough, color: c.onSurfaceVariant)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(spacing: 12, runSpacing: 4, children: [
          if (t.due != null) dueTag(context, t.due!, now, overdue: t.overdue(now), minute: t.dueMinute),
          if (t.status == 'in_progress') const Tag('In progress', icon: Icons.timelapse),
          if (t.priority >= 2) Tag(priorities[t.priority], icon: Icons.flag_outlined, color: t.priority == 3 ? c.error : c.due),
          if (t.subtasks.isNotEmpty) Tag('$done of ${t.subtasks.length}', icon: Icons.checklist),
          if (t.open && db.series(t.seriesId)?.ended == false) const Tag('Repeats', icon: Icons.repeat),
          if (db.category(t.categoryId) != null) CategoryTag(t.categoryId),
        ]),
      ),
      onTap: selected != null ? onSelect : () => openRecord(context, Kind.task, t.id),
      onLongPress: onSelect,
      trailing: selected != null
          ? null
          : PopupMenuButton<String>(
              tooltip: 'Task actions',
              onSelected: (a) => switch (a) {
                'move' => _reschedule(context, store),
                'snooze' => snoozeRecord(context, store, Kind.task, t.id),
                'copy' => context.push('/task/new', extra: duplicateOf(t.j)),
                _ => moveToTrash(store, Kind.task, t.id, t.title),
              },
              itemBuilder: (_) => [
                if (t.open) const PopupMenuItem(value: 'move', child: Text('Reschedule')),
                if (t.open) const PopupMenuItem(value: 'snooze', child: Text('Remind me later')),
                const PopupMenuItem(value: 'copy', child: Text('Duplicate')),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
    );
    if (selected != null || !t.open) return tile;
    Widget back(IconData icon, String label, Alignment side) => Container(
      color: c.secondaryContainer, alignment: side, padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Tag(label, icon: icon, color: c.onSecondaryContainer),
    );
    return Dismissible(
      key: ValueKey('swipe-${t.id}'),
      background: back(Icons.check, 'Complete', Alignment.centerLeft),
      secondaryBackground: back(Icons.event_repeat, 'Reschedule', Alignment.centerRight),
      confirmDismiss: (direction) async {
        await (direction == DismissDirection.startToEnd ? tickTask(context, store, t) : _reschedule(context, store));
        return false;
      },
      child: tile,
    );
  }
}

Json duplicateOf(Json row) => {...row}
  ..removeWhere((k, _) => const {'id', 'created_at', 'updated_at', 'series_id', 'occurrence_on', 'completed_at', 'status', 'closed_as'}.contains(k));

enum _View { today('Today'), upcoming('Upcoming'), noDate('No date'), all('All open'), done('Finished');

  const _View(this.label);
  final String label;
}

class TasksPage extends ConsumerStatefulWidget {
  const TasksPage({super.key});
  @override
  ConsumerState<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends ConsumerState<TasksPage> {
  _View _view = _View.today;
  String _sort = 'due';
  String? _category;
  int? _priority;
  Set<String>? _picked;

  void _toggle(String id) => setState(() {
    final next = {...?_picked};
    next.contains(id) ? next.remove(id) : next.add(id);
    _picked = next.isEmpty ? null : next;
  });

  Future<void> _bulk(Future<void> Function(Task) work, String done) async {
    final db = ref.read(dbProvider);
    final tasks = [for (final id in _picked!) if (db.row('tasks', id) case final r?) Task(r)];
    setState(() => _picked = null);
    await attempt(() async {
      for (final t in tasks) {
        await work(t);
      }
    }, done: '$done ${tasks.length} ${tasks.length == 1 ? 'task' : 'tasks'}');
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), now = ref.watch(clockProvider), store = ref.read(storeProvider.notifier);
    final today = dateOnly(now);
    final list = db.tasks.where((t) {
      if (_category != null && t.categoryId != _category || _priority != null && t.priority != _priority) return false;
      return switch (_view) {
        _View.today => t.open && t.due != null && !t.due!.isAfter(today),
        _View.upcoming => t.open && t.due != null && t.due!.isAfter(today),
        _View.noDate => t.open && t.due == null,
        _View.all => t.open,
        _View.done => !t.open,
      };
    }).toList();
    if (_view == _View.done) {
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    } else {
      list.sort(switch (_sort) {
        'priority' => (a, b) => a.priority != b.priority ? b.priority.compareTo(a.priority) : _byDue(a, b),
        'title' => (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        'new' => (a, b) => b.createdAt.compareTo(a.createdAt),
        _ => _byDue,
      });
    }
    // Large histories stay quick by showing the latest 200.
    final shown = list.take(200).toList();
    final picked = _picked;

    return Scaffold(
      appBar: picked != null
          ? AppBar(
              leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Stop selecting', onPressed: () => setState(() => _picked = null)),
              title: Text('${picked.length} selected'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.check), tooltip: 'Complete',
                  onPressed: () => _bulk((t) async => t.open ? store.finishTask(t) : null, 'Completed'),
                ),
                IconButton(
                  icon: const Icon(Icons.event_repeat), tooltip: 'Reschedule',
                  onPressed: () async {
                    final day = await pickNewDay(context, null);
                    if (day != null) await _bulk((t) => store.save(Kind.task, moved(t, day.$1)), 'Rescheduled');
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.flag_outlined), tooltip: 'Set priority',
                  onPressed: () async {
                    final p = await choose(context, 'Priority', {for (var i = 3; i >= 0; i--) i: priorities[i]});
                    if (p != null) await _bulk((t) => store.save(Kind.task, {...t.j, 'priority': p}), 'Updated');
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline), tooltip: 'Delete',
                  onPressed: () => _bulk((t) => store.trash(Kind.task, t.id), 'Moved to trash:'),
                ),
              ],
            )
          : AppBar(
              title: const Text('Tasks'),
              actions: [
                PopupMenuButton<String>(
                  icon: const Icon(Icons.sort), tooltip: 'Sort', initialValue: _sort, onSelected: (v) => setState(() => _sort = v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'due', child: Text('Due date')),
                    PopupMenuItem(value: 'priority', child: Text('Priority')),
                    PopupMenuItem(value: 'title', child: Text('Title')),
                    PopupMenuItem(value: 'new', child: Text('Newest first')),
                  ],
                ),
                ...commonActions(context, ref),
              ],
            ),
      body: PageBody(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final v in _View.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(v.label), selected: _view == v, onSelected: (_) => setState(() {
                  _view = v;
                  _picked = null;
                })),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilterMenu<String>(
              label: 'Category', value: _category, onChanged: (v) => setState(() => _category = v),
              options: {for (final c in db.categories.where((c) => c.kind == 'task' && !c.archived)) c.id: c.name},
            ),
            FilterMenu<int>(
              label: 'Priority', value: _priority, onChanged: (v) => setState(() => _priority = v),
              options: {for (var i = 3; i >= 0; i--) i: priorities[i]},
            ),
          ]),
        ),
        if (shown.isEmpty)
          Empty(
            Icons.check_circle_outline,
            _category != null || _priority != null ? 'No tasks match these filters' : switch (_view) {
              _View.today => 'Nothing due today',
              _View.upcoming => 'Nothing scheduled ahead',
              _View.noDate => 'Every task has a date',
              _View.all => 'No open tasks',
              _View.done => 'No finished tasks yet',
            },
            'Tasks are anything you need to do, with or without a date.',
            action: 'Add a task', onAction: () => context.push('/task/new'),
          )
        else
          Card(
            child: Column(children: [
              for (final (i, t) in shown.indexed) ...[
                if (i > 0) const Divider(indent: 16, endIndent: 16),
                TaskTile(t, key: ValueKey(t.id), selected: picked?.contains(t.id), onSelect: () => _toggle(t.id)),
              ],
            ]),
          ),
        if (list.length > shown.length)
          Padding(padding: const EdgeInsets.all(16), child: Text('Showing 200 of ${list.length}. Use search to find older ones.', textAlign: TextAlign.center)),
      ]),
    );
  }
}

/// A chip that opens a menu to narrow a list, with an "Any" choice.
class FilterMenu<T> extends StatelessWidget {
  const FilterMenu({super.key, required this.label, required this.value, required this.options, required this.onChanged});
  final String label;
  final T? value;
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      MenuItemButton(onPressed: () => onChanged(null), child: Text('Any ${label.toLowerCase()}')),
      for (final o in options.entries) MenuItemButton(onPressed: () => onChanged(o.key), child: Text(o.value)),
    ],
    builder: (_, menu, _) => FilterChip(
      label: Text(options[value] ?? label), selected: value != null, showCheckmark: false,
      avatar: const Icon(Icons.arrow_drop_down, size: 18), onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

class TaskEditor extends ConsumerStatefulWidget {
  const TaskEditor({super.key, required this.id, required this.start});
  final String? id;
  final Json start;
  @override
  ConsumerState<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends ConsumerState<TaskEditor> {
  late Json _row;
  late final TextEditingController _title, _description;
  Rule? _rule;
  bool _missing = false;
  late bool _dirty = widget.id == null && widget.start.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final db = ref.read(dbProvider);
    final found = widget.id == null ? null : db.row('tasks', widget.id);
    _missing = widget.id != null && (found == null || found['deleted_at'] != null);
    _row = {'title': '', 'status': 'not_started', 'priority': 1, ...?found, if (found == null) ...widget.start};
    final series = db.series(_row['series_id'] as String?);
    _rule = switch (_row.remove('_rule')) {
      final Map<dynamic, dynamic> m => Rule.fromJson(Map<String, dynamic>.from(m)),
      _ => series == null || series.ended ? null : series.rule,
    };
    _title = TextEditingController(text: _row['title'] as String?);
    _description = TextEditingController(text: _row['description'] as String? ?? '');
  }

  void _set(String k, Object? v) => setState(() {
    _row[k] = v;
    _dirty = true;
  });

  Future<bool> _save() async {
    if (_title.text.trim().isEmpty) {
      toast('Give the task a title.');
      return false;
    }
    final store = ref.read(storeProvider.notifier), db = ref.read(dbProvider);
    final inbox = _row.remove('_inbox') as String?;
    final before = widget.id == null ? null : Task(db.row('tasks', widget.id)!);
    final row = {..._row, 'title': _title.text.trim(), 'description': _description.text.trim()};
    final status = Task(row).status;
    // Finishing goes through finishTask, so a repeating task creates its next occurrence.
    final finishing = before != null && before.open && !Task(row).open;
    if (finishing) row['status'] = before.status;
    if (Task(row).open) row['completed_at'] = null;

    var future = true;
    final series = db.series(before?.seriesId);
    if (series != null && !series.ended && !finishing && _dirty) {
      final pick = await choose(context, 'This task repeats', {true: 'Save for this and future ones', false: 'Save for this one only'});
      if (pick == null) return false;
      future = pick;
    }
    return attempt(() async {
      final id = await store.saveRepeating(Kind.task, row, _rule, future: future);
      if (inbox != null) await store.trash(Kind.inbox, inbox);
      if (finishing) await store.finishTask(Task(ref.read(dbProvider).row('tasks', id)!), cancelled: status == 'cancelled');
    }, done: 'Task saved');
  }

  Future<void> _delete() async {
    final store = ref.read(storeProvider.notifier), t = Task(ref.read(dbProvider).row('tasks', widget.id)!);
    final series = ref.read(dbProvider).series(t.seriesId);
    var stop = false;
    if (series != null && !series.ended && t.open) {
      final pick = await choose(context, 'This task repeats', {'skip': 'Skip this one', 'stop': 'Delete it and stop repeating'});
      if (pick == null) return;
      if (pick == 'skip') {
        if (await attempt(() => store.finishTask(t, cancelled: true), done: 'Skipped') && mounted) _close();
        return;
      }
      stop = true;
    }
    await moveToTrash(store, Kind.task, t.id, t.title);
    if (stop) await attempt(() => store.endSeries(series!.id));
    if (mounted) _close();
  }

  void _close() {
    setState(() => _dirty = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.canPop() ? context.pop() : context.go('/tasks'));
  }

  @override
  Widget build(BuildContext context) {
    if (_missing) return const NotFound();
    final t = Task(_row), today = dateOnly(DateTime.now());
    final subtasks = t.subtasks;
    void setSubtasks(List<Json> s) => _set('subtasks', s);
    return EditorScaffold(
      title: widget.id == null ? 'New task' : 'Task', dirty: _dirty, onSave: _save,
      actions: [if (widget.id != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _delete)],
      children: [
        TextField(
          controller: _title, autofocus: widget.id == null, textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Title'), onChanged: (_) => setState(() => _dirty = true),
        ),
        TextField(
          controller: _description, minLines: 2, maxLines: 8,
          decoration: const InputDecoration(labelText: 'Description', alignLabelWithHint: true), onChanged: (_) => setState(() => _dirty = true),
        ),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: t.priority, decoration: const InputDecoration(labelText: 'Priority'),
              items: [for (var i = 3; i >= 0; i--) DropdownMenuItem(value: i, child: Text(priorities[i]))],
              onChanged: (v) => _set('priority', v),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: t.status, isExpanded: true, decoration: const InputDecoration(labelText: 'Status'),
              items: [for (final s in taskStatuses.entries) DropdownMenuItem(value: s.key, child: Text(s.value))],
              onChanged: (v) => _set('status', v),
            ),
          ),
        ]),
        CategoryField(kind: 'task', value: t.categoryId, onChanged: (v) => _set('category_id', v)),
        FieldTile(
          icon: Icons.event_outlined, label: 'Due date', value: t.due == null ? null : dayLabel(t.due!, today),
          onTap: () async {
            final d = await pickDay(context, t.due);
            if (d != null) _set('due_on', isoDay(d));
          },
          onClear: () => setState(() {
            _row['due_on'] = _row['due_minute'] = null;
            _rule = null;
            _dirty = true;
          }),
        ),
        if (t.due != null) ...[
          FieldTile(
            icon: Icons.schedule, label: 'Due time', value: t.dueMinute == null ? null : minuteLabel(t.dueMinute!),
            onTap: () async {
              final m = await pickMinute(context, t.dueMinute);
              if (m == null) return;
              if (t.dueMinute == null && t.maps('reminders').isEmpty) _row['reminders'] = ReminderSpec.defaults(Kind.task, timed: true);
              _set('due_minute', m);
            },
            onClear: () => _set('due_minute', null),
          ),
          RepeatField(
            rule: _rule, start: t.due!, allowAfter: true,
            onChanged: (r) => setState(() {
              _rule = r;
              _dirty = true;
            }),
          ),
        ],
        RemindersField(
          specs: t.maps('reminders'), hasDate: t.due != null, hasTime: t.dueMinute != null, onChanged: (v) => _set('reminders', v),
        ),
        Section('Subtasks', children: [
          ReorderableListView(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), buildDefaultDragHandles: false,
            onReorderItem: (from, to) => setSubtasks(reordered(subtasks, from, to)),
            children: [
              for (final (i, s) in subtasks.indexed)
                ListTile(
                  key: ValueKey('$i-${s['t']}'),
                  leading: Checkbox(value: s['d'] == true, onChanged: (v) => setSubtasks([...subtasks]..[i] = {...s, 'd': v})),
                  title: Text('${s['t']}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(icon: const Icon(Icons.close), tooltip: 'Remove', onPressed: () => setSubtasks([...subtasks]..removeAt(i))),
                    ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle))),
                  ]),
                ),
            ],
          ),
          AddLine(label: 'Add a subtask', onAdd: (v) => setSubtasks([...subtasks, {'t': v, 'd': false}])),
        ]),
        PeopleField(ids: t.personIds, onChanged: (v) => _set('person_ids', v)),
        TagsField(tags: t.tags, onChanged: (v) => _set('tags', v)),
        if (widget.id != null) LinksField(kind: Kind.task, id: widget.id!),
      ],
    );
  }
}

/// [to] is the item's index after the move.
List<T> reordered<T>(List<T> list, int from, int to) {
  final next = [...list];
  next.insert(to, next.removeAt(from));
  return next;
}

/// A line that adds an item on Enter and stays ready for the next one.
class AddLine extends StatefulWidget {
  const AddLine({super.key, required this.label, required this.onAdd});
  final String label;
  final ValueChanged<String> onAdd;
  @override
  State<AddLine> createState() => _AddLineState();
}

class _AddLineState extends State<AddLine> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  void _add() {
    if (_text.text.trim().isEmpty) return;
    widget.onAdd(_text.text.trim());
    _text.clear();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
    child: Row(children: [
      Expanded(
        child: TextField(
          controller: _text, focusNode: _focus, onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            hintText: widget.label, filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
          ),
        ),
      ),
      IconButton(icon: const Icon(Icons.add), tooltip: widget.label, onPressed: _add),
    ]),
  );
}
