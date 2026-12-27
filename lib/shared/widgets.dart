import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/store.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String message, {String? action, Future<void> Function()? onAction}) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      persist: false,
      duration: Duration(seconds: action == null ? 4 : 7),
      action: action == null ? null : SnackBarAction(label: action, onPressed: () => attempt(onAction!)),
    ));
}

/// Runs a change and shows any failure. Returns whether it worked.
Future<bool> attempt(Future<void> Function() work, {String? done}) async {
  try {
    await work();
    if (done != null) toast(done);
    return true;
  } catch (e) {
    toast(friendlyError(e));
    return false;
  }
}

Future<bool> confirm(BuildContext context, String title, String body, String action, {bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep as is')),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error, foregroundColor: Theme.of(c).colorScheme.onError)
                : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// A short list of choices. Returns the chosen value, or null if dismissed.
Future<T?> choose<T>(BuildContext context, String title, Map<T, String> options) => showDialog<T>(
  context: context,
  builder: (c) => SimpleDialog(
    title: Text(title),
    children: [
      for (final o in options.entries)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, o.key),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(o.value)),
        ),
    ],
  ),
);

Future<String?> askText(BuildContext context, String title, {String initial = '', String label = 'Name', bool obscure = false, String? help}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (help != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(help)),
          TextField(
            controller: c, autofocus: true, obscureText: obscure,
            decoration: InputDecoration(labelText: label),
            onSubmitted: (v) => Navigator.pop(d, v.trim()),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Continue')),
      ],
    ),
  );
}

Future<DateTime?> pickDay(BuildContext context, DateTime? initial) => showDatePicker(
  context: context, initialDate: initial ?? DateTime.now(), firstDate: DateTime(1900), lastDate: DateTime(2100),
);

Future<int?> pickMinute(BuildContext context, int? initial) async {
  final m = initial ?? 540;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
  return t == null ? null : t.hour * 60 + t.minute;
}

/// A page's scrolling content, kept to a readable width on large screens.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.width = 760, this.controller});
  final List<Widget> children;
  final double width;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = ((box.maxWidth - width) / 2).clamp(16.0, double.infinity);
      return ListView(controller: controller, padding: EdgeInsets.fromLTRB(side, 8, side, 112), children: children);
    },
  );
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, required this.children, this.count, this.onMore, this.trailing, this.color});
  final String title;
  final List<Widget> children;
  final int? count;
  final VoidCallback? onMore;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            Expanded(child: Text(count == null ? title : '$title  $count', style: theme.textTheme.titleMedium?.copyWith(color: color))),
            ?trailing,
            if (onMore != null) TextButton(onPressed: onMore, child: const Text('See all')),
          ]),
        ),
        Card(
          child: Column(children: [
            for (final (i, c) in children.indexed) ...[if (i > 0) const Divider(indent: 16, endIndent: 16), c],
          ]),
        ),
      ]),
    );
  }
}

class Empty extends StatelessWidget {
  const Empty(this.icon, this.title, this.body, {super.key, this.action, this.onAction});
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 24),
      child: Column(children: [
        Icon(icon, size: 40, color: theme.colorScheme.outline),
        const SizedBox(height: 16),
        Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(body, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        if (action != null) ...[const SizedBox(height: 20), FilledButton.tonal(onPressed: onAction, child: Text(action!))],
      ]),
    );
  }
}

/// A small label with an optional icon, for due dates, priorities and statuses.
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.icon, this.color});
  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(icon, size: 14, color: c)),
      Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c))),
    ]);
  }
}

class CategoryTag extends ConsumerWidget {
  const CategoryTag(this.id, {super.key});
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(dbProvider).category(id);
    return c == null ? const SizedBox.shrink() : Tag(c.name, icon: Icons.circle, color: categoryColor(c.color));
  }
}

void openRecord(BuildContext context, Kind kind, String id) => context.push(kind == Kind.inbox ? '/inbox' : '/${kind.name}/$id');

/// A scaffold for editing one record: asks before losing changes and blocks double saves.
class EditorScaffold extends StatefulWidget {
  const EditorScaffold({
    super.key, required this.title, required this.children, required this.onSave, required this.dirty,
    this.actions = const [], this.saveLabel = 'Save',
  });
  final String title, saveLabel;
  final List<Widget> children, actions;

  /// Returns false to stay on the page.
  final Future<bool> Function() onSave;
  final bool dirty;

  @override
  State<EditorScaffold> createState() => _EditorScaffoldState();
}

class _EditorScaffoldState extends State<EditorScaffold> {
  bool _saving = false;

  void _leave() => context.canPop() ? context.pop() : context.go('/today');

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final ok = await widget.onSave();
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) _leave();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.dirty || _saving,
    onPopInvokedWithResult: (popped, _) async {
      if (popped) return;
      if (await confirm(context, 'Leave without saving?', 'Your changes will be lost.', 'Discard changes', danger: true) && context.mounted) {
        setState(() => _saving = true);
        WidgetsBinding.instance.addPostFrameCallback((_) => _leave());
      }
    },
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close), tooltip: 'Close',
          onPressed: () => context.canPop() ? Navigator.maybePop(context) : _leave(),
        ),
        title: Text(widget.title),
        actions: [
          ...widget.actions,
          Padding(
            padding: const EdgeInsets.only(right: 12, left: 4),
            child: FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving' : widget.saveLabel)),
          ),
        ],
      ),
      body: PageBody(width: 680, children: [
        for (final c in widget.children) Padding(padding: const EdgeInsets.only(top: 12), child: c),
      ]),
    ),
  );
}

/// A tappable form row that shows a value and can be cleared.
class FieldTile extends StatelessWidget {
  const FieldTile({super.key, required this.icon, required this.label, this.value, required this.onTap, this.onClear});
  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(icon),
      title: Text(value ?? label),
      subtitle: value == null ? null : Text(label),
      onTap: onTap,
      trailing: value != null && onClear != null ? IconButton(icon: const Icon(Icons.close), tooltip: 'Clear', onPressed: onClear) : null,
    ),
  );
}

class CategoryField extends ConsumerWidget {
  const CategoryField({super.key, required this.kind, required this.value, required this.onChanged});
  final String kind;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(dbProvider).categories.where((c) => c.kind == kind && (!c.archived || c.id == value));
    return DropdownButtonFormField<String?>(
      initialValue: list.any((c) => c.id == value) ? value : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Category'),
      items: [
        const DropdownMenuItem(value: null, child: Text('No category')),
        for (final c in list) DropdownMenuItem(value: c.id, child: Text(c.name)),
      ],
      onChanged: onChanged,
    );
  }
}

/// Finds a person by name or adds a new one. Returns the id, or null if dismissed.
Future<String?> pickPerson(BuildContext context, WidgetRef ref, {Set<String> exclude = const {}}) => showDialog<String>(
  context: context,
  builder: (_) => _PersonPicker(exclude),
);

class _PersonPicker extends ConsumerStatefulWidget {
  const _PersonPicker(this.exclude);
  final Set<String> exclude;
  @override
  ConsumerState<_PersonPicker> createState() => _PersonPickerState();
}

class _PersonPickerState extends ConsumerState<_PersonPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(dbProvider).people
        .where((p) => !widget.exclude.contains(p.id) && p.name.toLowerCase().contains(_q.toLowerCase())).toList();
    final exact = people.any((p) => p.name.toLowerCase() == _q.trim().toLowerCase());
    return AlertDialog(
      title: const Text('Choose a person'),
      content: SizedBox(
        width: 360, height: 360,
        child: Column(children: [
          TextField(autofocus: true, decoration: const InputDecoration(labelText: 'Name'), onChanged: (v) => setState(() => _q = v)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              if (_q.trim().isNotEmpty && !exact)
                ListTile(
                  leading: const Icon(Icons.person_add_alt), title: Text('Add "${_q.trim()}"'),
                  onTap: () => attempt(() async {
                    final id = await ref.read(storeProvider.notifier).save(Kind.person, {'name': _q.trim()});
                    if (context.mounted) Navigator.pop(context, id);
                  }),
                ),
              for (final p in people)
                ListTile(leading: const Icon(Icons.person_outline), title: Text(p.name), onTap: () => Navigator.pop(context, p.id)),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

class PeopleField extends ConsumerWidget {
  const PeopleField({super.key, required this.ids, required this.onChanged});
  final List<String> ids;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);
    return Wrap(spacing: 8, runSpacing: 4, children: [
      for (final id in ids)
        if (db.person(id) case final p?)
          InputChip(
            avatar: const Icon(Icons.person_outline, size: 18), label: Text(p.name),
            onPressed: () => openRecord(context, Kind.person, id),
            onDeleted: () => onChanged([...ids]..remove(id)),
          ),
      ActionChip(
        avatar: const Icon(Icons.add, size: 18), label: const Text('Person'),
        onPressed: () async {
          final id = await pickPerson(context, ref, exclude: ids.toSet());
          if (id != null) onChanged([...ids, id]);
        },
      ),
    ]);
  }
}

class TagsField extends StatelessWidget {
  const TagsField({super.key, required this.tags, required this.onChanged});
  final List<String> tags;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
    for (final t in tags) InputChip(label: Text('#$t'), onDeleted: () => onChanged([...tags]..remove(t))),
    ActionChip(
      avatar: const Icon(Icons.add, size: 18), label: const Text('Tag'),
      onPressed: () async {
        final t = (await askText(context, 'Add a tag', label: 'Tag'))?.replaceAll('#', '').trim();
        if (t != null && t.isNotEmpty && !tags.contains(t)) onChanged([...tags, t]);
      },
    ),
  ]);
}

/// Labels a day with its state in words, not only colour.
Tag dueTag(BuildContext context, DateTime due, DateTime now, {bool overdue = false, int? minute}) {
  final c = Theme.of(context).colorScheme;
  final label = '${dayLabel(due, now)}${minute == null ? '' : ', ${minuteLabel(minute)}'}';
  return overdue
      ? Tag('Overdue, $label', icon: Icons.error_outline, color: c.error)
      : Tag(label, icon: Icons.event_outlined, color: daysBetween(now, due) == 0 ? c.due : null);
}

/// Records linked in either direction, with a search to add more.
class LinksField extends ConsumerWidget {
  const LinksField({super.key, required this.kind, required this.id});
  final Kind kind;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);
    final chips = <Widget>[];
    for (final l in db.links) {
      final out = l.j['from_id'] == id;
      if (!out && l.j['to_id'] != id) continue;
      final other = Kind.values.asNameMap()[l.j[out ? 'to_type' : 'from_type']];
      final otherId = l.j[out ? 'to_id' : 'from_id'] as String;
      final row = other == null ? null : db.row(other.table, otherId);
      if (row == null || row['deleted_at'] != null) continue;
      chips.add(InputChip(
        avatar: const Icon(Icons.link, size: 18),
        label: Text('${other!.label}: ${db.titleOf(other, row)}', overflow: TextOverflow.ellipsis),
        onPressed: () => openRecord(context, other, otherId),
        onDeleted: () => attempt(() => ref.read(storeProvider.notifier).deleteForever('links', l.id)),
      ));
    }
    return Wrap(spacing: 8, runSpacing: 4, children: [
      ...chips,
      ActionChip(
        avatar: const Icon(Icons.add_link, size: 18), label: const Text('Link an item'),
        onPressed: () async {
          final hit = await showDialog<(Kind, String)>(context: context, builder: (_) => _LinkPicker(id));
          if (hit == null) return;
          await attempt(() => ref.read(storeProvider.notifier)
              .put('links', {'from_type': kind.name, 'from_id': id, 'to_type': hit.$1.name, 'to_id': hit.$2}));
        },
      ),
    ]);
  }
}

class _LinkPicker extends ConsumerStatefulWidget {
  const _LinkPicker(this.self);
  final String self;
  @override
  ConsumerState<_LinkPicker> createState() => _LinkPickerState();
}

class _LinkPickerState extends ConsumerState<_LinkPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider);
    final hits = searchAll(db, _q).where((h) => h.$2['id'] != widget.self && h.$1 != Kind.payment && h.$1 != Kind.inbox).take(30);
    return AlertDialog(
      title: const Text('Link an item'),
      content: SizedBox(
        width: 400, height: 380,
        child: Column(children: [
          TextField(autofocus: true, decoration: const InputDecoration(labelText: 'Search'), onChanged: (v) => setState(() => _q = v)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final (kind, row) in hits)
                ListTile(
                  title: Text(db.titleOf(kind, row)), subtitle: Text(kind.label),
                  onTap: () => Navigator.pop(context, (kind, row['id'] as String)),
                ),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

/// Finds records where every word appears in the title, content, tags, people or amount.
/// A locked note matches by title and tags only.
Iterable<(Kind, Json)> searchAll(Db db, String query) sync* {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return;
  String names(Iterable<String?> ids) => ids.map((i) => db.person(i)?.name ?? '').join(' ');
  bool match(Rec r, List<String> parts) {
    final text = [...parts, for (final t in r.tags) '#$t', db.category(r.categoryId)?.name ?? ''].join(' ').toLowerCase();
    return words.every(text.contains);
  }

  for (final t in db.tasks) {
    if (match(t, [t.title, t.description, names(t.personIds), for (final s in t.subtasks) '${s['t']}'])) yield (Kind.task, t.j);
  }
  for (final c in db.commitments) {
    if (match(c, [c.title, c.payee, c.notes, c.method, names([c.personId]), plainMoney(c.amount)])) yield (Kind.commitment, c.j);
  }
  for (final p in db.payments.where((p) => p.commitmentId == null)) {
    if (match(p, [p.title, p.note, p.method, names([p.personId]), plainMoney(p.amount)])) yield (Kind.payment, p.j);
  }
  for (final n in db.notes) {
    if (match(n, [n.title, if (!n.locked) ...[n.content, for (final i in n.checklist) '${i['t']}'], names(n.personIds)])) yield (Kind.note, n.j);
  }
  for (final d in db.dates) {
    if (match(d, [d.title, d.notes, dateTypes[d.type]!, names([d.personId])])) yield (Kind.date, d.j);
  }
  for (final p in db.people) {
    if (match(p, [p.name, p.phone, p.notes])) yield (Kind.person, p.j);
  }
  for (final i in db.inbox) {
    if (match(i, [i.text('text')])) yield (Kind.inbox, i.j);
  }
}
