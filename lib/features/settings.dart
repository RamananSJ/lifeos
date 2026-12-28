import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/config.dart';
import '../app/theme.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'tasks.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), store = ref.read(storeProvider.notifier), p = db.profile;
    Future<void> save(Json changes) => attempt(() => store.saveProfile(changes));
    Future<void> pick<T>(String title, String key, Map<T, String> options) async {
      final v = await choose(context, title, options);
      if (v != null) await save({key: v});
    }

    const themes = {'system': 'Match device', 'light': 'Light', 'dark': 'Dark'};
    const weekStarts = {1: 'Monday', 7: 'Sunday', 6: 'Saturday'};
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: PageBody(children: [
        Section('Preferences', children: [
          ListTile(title: const Text('Theme'), subtitle: Text(themes[p['theme']] ?? 'Match device'), onTap: () => pick('Theme', 'theme', themes)),
          ListTile(
            title: const Text('Currency'), subtitle: Text(db.currency),
            onTap: () async {
              final v = await choose(context, 'Currency', {for (final k in currencies.keys) k: k});
              if (v == null || v == db.currency || !context.mounted) return;
              if (await confirm(context, 'Change currency to $v?', 'Amounts keep their numbers. They are not converted.', 'Change currency')) await save({'currency': v});
            },
          ),
          ListTile(title: const Text('Week starts on'), subtitle: Text(weekStarts[p['week_start']] ?? 'Monday'), onTap: () => pick('Week starts on', 'week_start', weekStarts)),
        ]),
        Section('More', children: [
          ListTile(leading: const Icon(Icons.notifications_outlined), title: const Text('Reminders'), onTap: () => context.push('/settings/reminders')),
          ListTile(leading: const Icon(Icons.label_outline), title: const Text('Categories'), onTap: () => context.push('/settings/categories')),
          ListTile(leading: const Icon(Icons.save_outlined), title: const Text('Backup and export'), onTap: () => context.push('/settings/data')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Trash'), onTap: () => context.push('/trash')),
        ]),
        Section('Account', children: [
          ListTile(title: const Text('Logged in as'), subtitle: Text(Supabase.instance.client.auth.currentUser?.email ?? '')),
          ListTile(
            title: const Text('Change password'),
            onTap: () async {
              final v = await askText(context, 'Change password', label: 'New password', obscure: true, help: 'Use at least 8 characters.');
              if (v == null) return;
              if (v.length < 8) return toast('Use at least 8 characters.');
              await attempt(() => Supabase.instance.client.auth.updateUser(UserAttributes(password: v)), done: 'Password changed');
            },
          ),
          ListTile(
            leading: const Icon(Icons.logout), title: const Text('Log out'),
            onTap: () => attempt(() async {
              // This device should not keep showing reminders for a logged-out account.
              final endpoint = await Platform.unsubscribe();
              if (endpoint.isNotEmpty) await store.removeDevice(endpoint);
              Platform.diaryLock();
              await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
            }),
          ),
        ]),
      ]),
    );
  }
}

class CategoriesPage extends ConsumerWidget {
  const CategoriesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), store = ref.read(storeProvider.notifier);
    Future<void> save(Json row) => attempt(() => store.put('categories', row));

    Widget group(String kind, String title) {
      final list = db.categories.where((c) => c.kind == kind).toList();
      return Section(
        title,
        trailing: IconButton(
          icon: const Icon(Icons.add), tooltip: 'Add a category',
          onPressed: () async {
            final name = await askText(context, 'New category');
            if (name != null && name.isNotEmpty) await save({'kind': kind, 'name': name, 'sort': list.length, 'color': list.length % 8});
          },
        ),
        children: [
          ReorderableListView(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), buildDefaultDragHandles: false,
            onReorderItem: (from, to) => attempt(() async {
              for (final (i, c) in reordered(list, from, to).indexed) {
                if (c.sort != i) await store.put('categories', {...c.j, 'sort': i});
              }
            }),
            children: [
              for (final (i, c) in list.indexed)
                ListTile(
                  key: ValueKey(c.id), leading: Icon(Icons.circle, color: categoryColor(c.color)), title: Text(c.name),
                  subtitle: c.archived ? const Text('Archived') : null,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    PopupMenuButton<String>(
                      tooltip: 'Category actions',
                      onSelected: (a) async {
                        switch (a) {
                          case 'rename':
                            final name = await askText(context, 'Rename category', initial: c.name);
                            if (name != null && name.isNotEmpty) await save({...c.j, 'name': name});
                          case 'color':
                            final color = await showDialog<int>(
                              context: context,
                              builder: (d) => AlertDialog(
                                title: const Text('Choose a colour'),
                                content: Wrap(children: [
                                  for (var n = 0; n < categoryColors.length; n++)
                                    IconButton(
                                      tooltip: 'Colour ${n + 1}', onPressed: () => Navigator.pop(d, n),
                                      icon: Icon(n == c.color ? Icons.check_circle : Icons.circle, size: 32, color: categoryColor(n)),
                                    ),
                                ]),
                              ),
                            );
                            if (color != null) await save({...c.j, 'color': color});
                          case 'archive':
                            await save({...c.j, 'archived': !c.archived});
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'rename', child: Text('Rename')),
                        const PopupMenuItem(value: 'color', child: Text('Change colour')),
                        PopupMenuItem(value: 'archive', child: Text(c.archived ? 'Restore' : 'Archive')),
                      ],
                    ),
                    ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle))),
                  ]),
                ),
            ],
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      body: PageBody(children: [group('task', 'Tasks'), group('money', 'Money'), group('note', 'Notes')]),
    );
  }
}

class RemindersPage extends ConsumerStatefulWidget {
  const RemindersPage({super.key});
  @override
  ConsumerState<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends ConsumerState<RemindersPage> {
  late final _store = ref.read(storeProvider.notifier);
  String _status = '';
  List<Json> _next = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => attempt(() async {
    final status = await Platform.pushStatus();
    final next = await _store.upcomingReminders();
    if (!mounted) return;
    setState(() {
      _status = status;
      _next = next;
    });
  });

  Future<void> _toggle(bool on) async {
    if (on && Config.vapidPublicKey.isEmpty) return toast('Add VAPID_PUBLIC_KEY to env.json first. See docs/SETUP.md.');
    setState(() => _busy = true);
    await attempt(() async {
      if (on) {
        await _store.addDevice(await Platform.subscribe(Config.vapidPublicKey));
      } else {
        final endpoint = await Platform.unsubscribe();
        if (endpoint.isNotEmpty) await _store.removeDevice(endpoint);
      }
    });
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save(Json changes, {bool resync = false}) => attempt(() async {
    await _store.saveProfile(changes);
    if (resync) await _store.syncAllReminders();
    await _load();
  });

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(dbProvider).profile;
    Future<void> time(String key, {bool resync = false}) async {
      final m = await pickMinute(context, p[key] as int?);
      if (m != null) await _save({key: m}, resync: resync);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      body: PageBody(children: [
        Section('This device', children: [
          SwitchListTile(
            value: _status == 'on', onChanged: _busy || _status != 'on' && _status != 'off' ? null : _toggle,
            title: const Text('Notifications'),
            subtitle: Text(switch (_status) {
              'on' => 'On. Reminders arrive even when LifeOS is closed.',
              'off' => 'Off. Turn on to get reminders on this device.',
              'denied' => "Blocked. Allow notifications for this site in your browser's settings.",
              'unsupported' => 'Not available here. On iPhone, add LifeOS to the Home Screen and open it from there.',
              _ => 'Checking',
            }),
          ),
          if (_status == 'on')
            ListTile(
              title: const Text('Send a test'), subtitle: const Text('Arrives within about a minute.'), trailing: const Icon(Icons.send_outlined),
              onTap: () => attempt(_store.sendTest, done: 'Test queued. You can close LifeOS now.'),
            ),
        ]),
        Section('Morning summary', children: [
          SwitchListTile(value: p['summary_enabled'] != false, onChanged: (v) => _save({'summary_enabled': v}), title: const Text('Send a morning summary')),
          if (p['summary_enabled'] != false)
            ListTile(title: const Text('Time'), subtitle: Text(minuteLabel(p['summary_minute'] as int? ?? 480)), onTap: () => time('summary_minute')),
          ListTile(
            title: const Text('Time zone'), subtitle: Text('${p['timezone']}'),
            trailing: p['timezone'] == Platform.timezone
                ? null
                : TextButton(onPressed: () => _save({'timezone': Platform.timezone}, resync: true), child: Text('Use ${Platform.timezone}')),
          ),
        ]),
        Section('Quiet hours and privacy', children: [
          SwitchListTile(
            value: p['quiet_enabled'] != false, onChanged: (v) => _save({'quiet_enabled': v}, resync: true), title: const Text('Quiet hours'),
            subtitle: const Text('Day-based reminders move out of these hours. Exact times still arrive.'),
          ),
          if (p['quiet_enabled'] != false) ...[
            ListTile(title: const Text('From'), subtitle: Text(minuteLabel(p['quiet_start'] as int? ?? 1320)), onTap: () => time('quiet_start', resync: true)),
            ListTile(title: const Text('To'), subtitle: Text(minuteLabel(p['quiet_end'] as int? ?? 420)), onTap: () => time('quiet_end', resync: true)),
          ],
          SwitchListTile(
            value: p['privacy_mode'] == true, onChanged: (v) => _save({'privacy_mode': v}), title: const Text('Private notifications'),
            subtitle: const Text('Hides titles, names and amounts on the lock screen.'),
          ),
        ]),
        Section('Next reminders', trailing: IconButton(icon: const Icon(Icons.refresh), tooltip: 'Refresh', onPressed: _load), children: [
          if (_next.isEmpty) const ListTile(title: Text('No reminders waiting')),
          for (final r in _next)
            ListTile(
              title: Text('${r['title']}'),
              subtitle: Text('${DateFormat('EEE d MMM, h:mm a').format(DateTime.parse(r['remind_at'] as String).toLocal())}. ${r['body']}'),
              onTap: () {
                final kind = Kind.values.asNameMap()[r['parent_type']];
                if (kind != null && r['parent_id'] != null) openRecord(context, kind, r['parent_id'] as String);
              },
            ),
        ]),
      ]),
    );
  }
}

class DataPage extends ConsumerWidget {
  const DataPage({super.key});

  static String get _stamp => isoDay(DateTime.now());

  Future<void> _backup(BuildContext context, Store store) async {
    final password = await askText(context, 'Create a backup', label: 'Backup password', obscure: true,
        help: 'Choose a password of at least 8 characters. LifeOS cannot recover it, and the backup cannot be opened without it.');
    if (password == null || password.isEmpty || !context.mounted) return;
    if (password.length < 8) return toast('Use at least 8 characters.');
    final again = await askText(context, 'Type it again', label: 'Backup password', obscure: true);
    if (again == null) return;
    if (again != password) return toast('The passwords do not match.');
    await attempt(() async {
      final data = {'created_at': DateTime.now().toUtc().toIso8601String(), 'tables': store.exportAll()};
      Platform.download('lifeos-backup-$_stamp.json', await Platform.encrypt(jsonEncode(data), password), 'application/json');
      await store.saveProfile({'last_backup_at': data['created_at']});
    }, done: 'Backup downloaded. Keep it somewhere safe.');
  }

  Future<void> _restore(BuildContext context, Store store) async {
    final file = await Platform.pickFile();
    if (file.isEmpty || !context.mounted) return;
    final password = await askText(context, 'Open backup', label: 'Backup password', obscure: true);
    if (password == null || password.isEmpty) return;
    final Json data;
    try {
      data = jsonDecode(await Platform.decrypt(file, password)) as Json;
    } catch (_) {
      return toast('That password is wrong, or the file is not a LifeOS backup. Nothing was changed.');
    }
    if (!context.mounted) return;
    final tables = Map<String, dynamic>.from(data['tables'] as Map);
    int count(String t) => (tables[t] as List? ?? const []).length;
    final made = DateFormat('d MMMM yyyy, h:mm a').format(DateTime.parse(data['created_at'] as String).toLocal());
    if (!await confirm(
      context, 'Replace everything with this backup?',
      'Made $made. It has ${count('tasks')} tasks, ${count('commitments')} payments, ${count('notes')} notes and '
          '${count('important_dates')} dates. Everything now in LifeOS will be replaced.',
      'Replace my data', danger: true,
    )) {
      return;
    }
    await attempt(() => store.restoreAll(tables), done: 'Backup restored');
  }

  /// Quotes a value and stops spreadsheets from running text as a formula.
  static String _cell(Object? v) {
    var s = '${v ?? ''}';
    if (RegExp(r'^[=+\-@\t\r]').hasMatch(s) && num.tryParse(s) == null) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  static String _csv(List<List<Object?>> rows) => '\uFEFF${rows.map((r) => r.map(_cell).join(',')).join('\r\n')}';

  void _tasks(Db db) => Platform.download('lifeos-tasks-$_stamp.csv', _csv([
    ['Title', 'Description', 'Status', 'Priority', 'Category', 'Due date', 'Due time', 'Tags'],
    for (final t in db.tasks)
      [t.title, t.description, taskStatuses[t.status], priorities[t.priority], db.category(t.categoryId)?.name, t.j['due_on'],
        t.dueMinute == null ? '' : minuteLabel(t.dueMinute!), t.tags.join(' ')],
  ]), 'text/csv');

  void _money(Db db) {
    final now = DateTime.now();
    Platform.download('lifeos-money-$_stamp.csv', _csv([
      ['Record', 'Title', 'Amount', 'Outstanding', 'Date', 'Status', 'Person or payee', 'Category', 'Method', 'Notes'],
      for (final c in db.commitments)
        [c.isPay ? 'To pay' : 'To receive', c.title, plainMoney(c.amount), plainMoney(db.outstanding(c)), c.j['due_on'], moneyStatusLabels[db.status(c, now)],
          db.person(c.personId)?.name ?? c.payee, db.category(c.categoryId)?.name, c.method, c.notes],
      for (final p in db.payments)
        [p.commitmentId == null ? 'Expense' : 'Payment', db.paymentTitle(p), plainMoney(p.amount), '', p.j['paid_on'], p.reversed ? 'Reversed' : 'Recorded',
          db.person(p.personId)?.name, db.category(db.paymentCategory(p))?.name, p.method, p.note],
    ]), 'text/csv');
  }

  /// Locked notes are left out, because this file is not encrypted.
  void _notes(Db db) => Platform.download('lifeos-notes-$_stamp.md', [
    for (final n in db.notes.where((n) => !n.locked))
      [
        '# ${n.heading}', if (n.content.isNotEmpty) n.content,
        for (final i in n.checklist) '- [${i['d'] == true ? 'x' : ' '}] ${i['t']}',
        if (n.tags.isNotEmpty) n.tags.map((t) => '#$t').join(' '),
      ].join('\n\n'),
  ].join('\n\n---\n\n'), 'text/markdown');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), store = ref.read(storeProvider.notifier);
    final last = db.profile['last_backup_at'] as String?;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and export')),
      body: PageBody(children: [
        Section('Backup', children: [
          ListTile(
            leading: const Icon(Icons.save_outlined), title: const Text('Create a backup'),
            subtitle: Text(last == null ? 'You have not made one yet.' : 'Last made ${dayLabel(DateTime.parse(last).toLocal(), DateTime.now()).toLowerCase()}.'),
            onTap: () => _backup(context, store),
          ),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore), title: const Text('Restore a backup'),
            subtitle: const Text('Replaces everything now in LifeOS.'), onTap: () => _restore(context, store),
          ),
        ]),
        Section('Export', children: [
          ListTile(leading: const Icon(Icons.table_view_outlined), title: const Text('Tasks (CSV)'), onTap: () => _tasks(db)),
          ListTile(leading: const Icon(Icons.table_view_outlined), title: const Text('Money (CSV)'), onTap: () => _money(db)),
          ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Notes (Markdown)'),
              subtitle: const Text('Locked notes are left out.'), onTap: () => _notes(db)),
        ]),
        Section('Danger zone', children: [
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error), title: const Text('Delete all data'),
            subtitle: const Text('Your account and settings stay.'),
            onTap: () async {
              final typed = await askText(context, 'Delete all data?', label: 'Type DELETE to confirm',
                  help: 'This removes every task, payment, note, date and person from the server. It cannot be undone.');
              if (typed == null) return;
              if (typed != 'DELETE') return toast('Nothing was deleted.');
              await attempt(store.deleteEverything, done: 'All data deleted');
            },
          ),
        ]),
      ]),
    );
  }
}

class TrashPage extends ConsumerWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), store = ref.read(storeProvider.notifier), now = ref.watch(clockProvider);
    final items = [
      for (final k in Kind.values)
        for (final r in db.tables[k.table]!.values)
          if (r['deleted_at'] != null) (k, r),
    ]..sort((a, b) => (b.$2['deleted_at'] as String).compareTo(a.$2['deleted_at'] as String));
    return Scaffold(
      appBar: AppBar(title: const Text('Trash')),
      body: PageBody(children: [
        if (items.isEmpty)
          const Empty(Icons.delete_outline, 'Trash is empty', 'Deleted items stay here for 30 days.')
        else
          Section('Deleted items', count: items.length, children: [
            for (final (k, r) in items)
              ListTile(
                title: Text(db.titleOf(k, r)),
                subtitle: Text('${k.label}. Removed for good in ${(30 - now.difference(Rec(r).deletedAt!).inDays).clamp(0, 30)} days.'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    icon: const Icon(Icons.restore), tooltip: 'Restore',
                    onPressed: () => attempt(() => store.restore(k, r['id'] as String), done: 'Restored'),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_forever_outlined), tooltip: 'Delete for good',
                    onPressed: () async {
                      if (await confirm(context, 'Delete for good?', '"${db.titleOf(k, r)}" cannot be restored after this.', 'Delete for good', danger: true)) {
                        await attempt(() => store.deleteForever(k.table, r['id'] as String), done: 'Deleted');
                      }
                    },
                  ),
                ]),
              ),
          ]),
      ]),
    );
  }
}
