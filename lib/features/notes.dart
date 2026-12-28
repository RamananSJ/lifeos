import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/shell.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../shared/rich_note.dart';
import '../shared/widgets.dart';
import 'tasks.dart';

class NoteTile extends ConsumerWidget {
  const NoteTile(this.note, {super.key});
  final Note note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = note, db = ref.watch(dbProvider), now = ref.watch(clockProvider);
    final done = n.checklist.where((i) => i['d'] == true).length;
    final preview = n.locked ? '' : (n.title.trim().isEmpty ? n.content.trim().split('\n').skip(1).join(' ') : n.content).trim();
    return ListTile(
      title: Text(n.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (preview.isNotEmpty) Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        Wrap(spacing: 12, runSpacing: 4, children: [
          Tag(dayLabel(n.updatedAt, now)),
          if (n.checklist.isNotEmpty && !n.locked) Tag('$done of ${n.checklist.length}', icon: Icons.checklist),
          if (db.category(n.categoryId) != null) CategoryTag(n.categoryId),
          for (final t in n.tags.take(3)) Tag('#$t'),
        ]),
      ]),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (n.locked) const Icon(Icons.lock_outline, size: 18, semanticLabel: 'Locked'),
        if (n.pinned) const Icon(Icons.push_pin, size: 18, semanticLabel: 'Pinned'),
      ]),
      onTap: () => openRecord(context, Kind.note, n.id),
    );
  }
}

class NotesPage extends ConsumerStatefulWidget {
  const NotesPage({super.key});
  @override
  ConsumerState<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends ConsumerState<NotesPage> {
  String? _category;
  bool _archived = false;
  String _sort = 'recent';

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider);
    final list = db.notes.where((n) => n.archived == _archived && (_category == null || n.categoryId == _category)).toList();
    if (_sort != 'recent') {
      list.sort((a, b) => _sort == 'title'
          ? a.heading.toLowerCase().compareTo(b.heading.toLowerCase())
          : b.createdAt.compareTo(a.createdAt));
    }
    final pinned = list.where((n) => n.pinned).toList(), rest = list.where((n) => !n.pinned).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.sort), tooltip: 'Sort', initialValue: _sort, onSelected: (v) => setState(() => _sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'recent', child: Text('Last edited')),
              PopupMenuItem(value: 'created', child: Text('Newest first')),
              PopupMenuItem(value: 'title', child: Text('Title')),
            ],
          ),
          ...commonActions(context, ref),
        ],
      ),
      body: PageBody(children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilterMenu<String>(
              label: 'Category', value: _category, onChanged: (v) => setState(() => _category = v),
              options: {for (final c in db.categories.where((c) => c.kind == 'note' && !c.archived)) c.id: c.name},
            ),
            FilterChip(label: const Text('Archived'), selected: _archived, onSelected: (v) => setState(() => _archived = v)),
          ]),
        ),
        Section('Diary', children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (icon, label) in const [
                (Icons.favorite_outline, 'Gratitude'), (Icons.sentiment_satisfied, 'Mood'), (Icons.auto_stories_outlined, 'Journal'),
              ])
                ActionChip(avatar: Icon(icon, size: 18), label: Text(label), onPressed: () => context.push('/diary?section=${label.toLowerCase()}')),
            ]),
          ),
        ]),
        if (list.isEmpty)
          Empty(Icons.sticky_note_2_outlined, _archived ? 'No archived notes' : 'No notes here',
              'Keep ideas, lists and anything worth remembering.', action: 'Write a note', onAction: () => context.push('/note/new')),
        if (pinned.isNotEmpty) Section('Pinned', children: [for (final n in pinned) NoteTile(n)]),
        if (rest.isNotEmpty)
          Section(_archived ? 'Archived' : 'Notes', count: rest.length,
              trailing: IconButton(icon: const Icon(Icons.add), tooltip: 'Write a note', onPressed: () => context.push('/note/new')),
              children: [for (final n in rest) NoteTile(n)]),
      ]),
    );
  }
}

/// Saves as you type. A copy also stays in the browser until the server confirms it.
class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({super.key, required this.id, required this.start});
  final String? id;
  final Json start;
  @override
  ConsumerState<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<NoteEditor> {
  late final Store _store = ref.read(storeProvider.notifier);
  late final String _id = widget.id ?? newId();
  late Json _row;
  late final TextEditingController _title, _content;
  Timer? _timer;
  Future<void> _queue = Future.value();
  bool _missing = false, _preview = false, _unlocked = false;
  String? _inbox;
  String _state = '';

  String get _draftKey => 'note.$_id';

  @override
  void initState() {
    super.initState();
    _store;
    final found = widget.id == null ? null : ref.read(dbProvider).row('notes', widget.id);
    _missing = widget.id != null && (found == null || found['deleted_at'] != null);
    _row = {'title': '', 'content': '', ...?found, if (found == null) ...widget.start, 'id': _id};
    _inbox = _row.remove('_inbox') as String?;
    final draft = Platform.load(_draftKey);
    _unlocked = !Note(_row).locked;
    if (draft.isNotEmpty) _row.addAll(Map<String, dynamic>.from(jsonDecode(draft) as Map));
    _title = TextEditingController(text: _row['title'] as String);
    _content = TextEditingController(text: _row['content'] as String);
    if (draft.isNotEmpty || widget.id == null && _content.text.isNotEmpty) _changed();
  }

  /// Notes the change and saves shortly after typing pauses.
  void _changed() {
    _row
      ..['title'] = _title.text
      ..['content'] = _content.text;
    // Locked notes are never written to browser storage.
    if (!Note(_row).locked) {
      Platform.store(_draftKey, jsonEncode({'title': _title.text, 'content': _content.text, 'checklist': _row['checklist'] ?? []}));
    }
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 900), _flush);
    if (_state != 'Saving') WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => _state = 'Saving') : null);
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    final row = {..._row};
    if (widget.id == null && Note(row).title.trim().isEmpty && Note(row).content.trim().isEmpty && Note(row).checklist.isEmpty) {
      Platform.store(_draftKey, '');
      return;
    }
    // One save at a time, so an older version can never land last.
    _queue = _queue.then((_) async {
      try {
        await _store.put('notes', row);
        if (_inbox case final inbox?) {
          _inbox = null;
          await _store.trash(Kind.inbox, inbox);
        }
        if (_timer == null) Platform.store(_draftKey, '');
        if (mounted && _timer == null) setState(() => _state = 'Saved');
      } catch (e) {
        toast(friendlyError(e), action: 'Try again', onAction: () async => _flush());
        if (mounted) setState(() => _state = 'Not saved');
      }
    });
  }

  @override
  void dispose() {
    if (_timer != null) _flush();
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  void _set(String k, Object? v) {
    setState(() => _row[k] = v);
    _changed();
  }

  Future<void> _unlock() async {
    final auth = Supabase.instance.client.auth;
    final password = await askText(context, 'Unlock note', label: 'LifeOS password', obscure: true);
    if (password == null || password.isEmpty) return;
    if (await attempt(() => auth.signInWithPassword(email: auth.currentUser!.email, password: password)) && mounted) {
      setState(() => _unlocked = true);
    }
  }

  /// Creates a task from [text] and links it back to this note.
  Future<void> _toTask(String text) => attempt(() async {
    final title = text.trim().split('\n').first;
    if (title.isEmpty) throw Exception('Select some text first.');
    if (_timer != null) _flush();
    await _queue;
    final task = await _store.save(Kind.task, {'title': title, 'description': text.trim() == title ? '' : text.trim()});
    await _store.put('links', {'from_type': 'task', 'from_id': task, 'to_type': 'note', 'to_id': _id});
    toast('Task added', action: 'Open', onAction: () async => mounted ? openRecord(context, Kind.task, task) : null);
  });

  void _format(String before, [String after = '']) {
    final s = _content.selection, t = _content.text;
    final at = s.isValid ? s : TextSelection.collapsed(offset: t.length);
    var start = at.start;
    if (after.isEmpty) start = start == 0 ? 0 : t.lastIndexOf('\n', start - 1) + 1;
    final next = after.isEmpty ? t.replaceRange(start, start, before) : t.replaceRange(at.start, at.end, '$before${at.textInside(t)}$after');
    _content.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: at.end + before.length));
    _changed();
  }

  Future<void> _delete() async {
    _timer?.cancel();
    _timer = null;
    Platform.store(_draftKey, '');
    await _queue;
    if (ref.read(dbProvider).row('notes', _id) != null) await moveToTrash(_store, Kind.note, _id, Note(_row).heading);
    if (mounted) context.canPop() ? context.pop() : context.go('/notes');
  }

  @override
  Widget build(BuildContext context) {
    if (_missing) return const NotFound();
    final n = Note(_row), exists = ref.watch(dbProvider).row('notes', _id) != null;
    if (!_unlocked) {
      return Scaffold(
        appBar: AppBar(title: const Text('Note')),
        body: Center(
          child: Empty(Icons.lock_outline, n.title.trim().isEmpty ? 'Locked note' : n.title, 'Enter your LifeOS password to read it.',
              action: 'Unlock', onAction: _unlock),
        ),
      );
    }
    final list = n.checklist;
    void setList(List<Json> v) => _set('checklist', v);
    const plain = InputDecoration(filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none);
    return Scaffold(
      appBar: AppBar(
        title: Text(_state, style: Theme.of(context).textTheme.bodySmall),
        actions: [
          IconButton(
            icon: Icon(_preview ? Icons.edit_outlined : Icons.visibility_outlined), tooltip: _preview ? 'Edit' : 'Preview',
            onPressed: () => setState(() => _preview = !_preview),
          ),
          IconButton(
            icon: Icon(n.pinned ? Icons.push_pin : Icons.push_pin_outlined), tooltip: n.pinned ? 'Unpin' : 'Pin',
            onPressed: () => _set('pinned', !n.pinned),
          ),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (a) => switch (a) {
              'lock' => () {
                Platform.store(_draftKey, '');
                _set('locked', !n.locked);
                toast(n.locked ? 'Lock removed' : 'Locked. Your password is needed next time.');
              }(),
              'archive' => _set('archived', !n.archived),
              _ => _delete(),
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'lock', child: Text(n.locked ? 'Remove lock' : 'Lock')),
              PopupMenuItem(value: 'archive', child: Text(n.archived ? 'Move out of archive' : 'Archive')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: PageBody(width: 680, children: [
        TextField(
          controller: _title, style: Theme.of(context).textTheme.headlineSmall, onChanged: (_) => _changed(),
          textCapitalization: TextCapitalization.sentences, decoration: plain.copyWith(hintText: 'Title'),
        ),
        if (_preview)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: RichNote(_content.text))
        else ...[
          Wrap(children: [
            IconButton(icon: const Icon(Icons.title), tooltip: 'Heading', onPressed: () => _format('# ')),
            IconButton(icon: const Icon(Icons.format_bold), tooltip: 'Bold', onPressed: () => _format('**', '**')),
            IconButton(icon: const Icon(Icons.format_list_bulleted), tooltip: 'Bullet', onPressed: () => _format('- ')),
            IconButton(
              icon: const Icon(Icons.add_task), tooltip: 'Make a task from the selected text',
              onPressed: () => _toTask(_content.selection.isValid ? _content.selection.textInside(_content.text) : ''),
            ),
          ]),
          TextField(
            controller: _content, autofocus: widget.id == null, minLines: 8, maxLines: null, onChanged: (_) => _changed(),
            textCapitalization: TextCapitalization.sentences, decoration: plain.copyWith(hintText: 'Write anything'),
          ),
        ],
        const SizedBox(height: 16),
        Section(
          'Checklist',
          trailing: list.any((i) => i['d'] == true)
              ? TextButton(onPressed: () => setList([for (final i in list) {...i, 'd': false}]), child: const Text('Untick all'))
              : null,
          children: [
            ReorderableListView(
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), buildDefaultDragHandles: false,
              onReorderItem: (from, to) => setList(reordered(list, from, to)),
              children: [
                for (final (i, item) in list.indexed)
                  ListTile(
                    key: ValueKey('$i-${item['t']}'),
                    leading: Checkbox(value: item['d'] == true, onChanged: (v) => setList([...list]..[i] = {...item, 'd': v})),
                    title: Text('${item['t']}', style: item['d'] == true ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      PopupMenuButton<String>(
                        tooltip: 'Item actions',
                        onSelected: (a) => a == 'task' ? _toTask('${item['t']}') : setList([...list]..removeAt(i)),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'task', child: Text('Make a task')),
                          PopupMenuItem(value: 'remove', child: Text('Remove')),
                        ],
                      ),
                      ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle))),
                    ]),
                  ),
              ],
            ),
            AddLine(label: 'Add an item', onAdd: (v) => setList([...list, {'t': v, 'd': false}])),
          ],
        ),
        CategoryField(kind: 'note', value: n.categoryId, onChanged: (v) => _set('category_id', v)),
        const SizedBox(height: 12),
        TagsField(tags: n.tags, onChanged: (v) => _set('tags', v)),
        const SizedBox(height: 12),
        PeopleField(ids: n.personIds, onChanged: (v) => _set('person_ids', v)),
        const SizedBox(height: 12),
        if (exists) LinksField(kind: Kind.note, id: _id),
      ]),
    );
  }
}
