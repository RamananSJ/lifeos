import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'tasks.dart';

const _moods = {
  1: (Icons.sentiment_very_dissatisfied, 'Awful'),
  2: (Icons.sentiment_dissatisfied, 'Low'),
  3: (Icons.sentiment_neutral, 'Okay'),
  4: (Icons.sentiment_satisfied, 'Good'),
  5: (Icons.sentiment_very_satisfied, 'Great'),
};

/// Gratitude, mood and journal. Entries are encrypted before they leave this page.
/// An entry holds `g` (gratitude lines), `m` (mood 1-5), `w` (why) and `j` (journal).
class DiaryPage extends ConsumerStatefulWidget {
  const DiaryPage({super.key, this.section = 'gratitude'});
  final String section;
  @override
  ConsumerState<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends ConsumerState<DiaryPage> {
  late final Store _store = ref.read(storeProvider.notifier);
  late String _section = widget.section;
  DateTime _day = dateOnly(DateTime.now());
  final _entries = <String, Json>{}, _ids = <String, String>{}, _dirty = <String>{};
  final _journal = TextEditingController(), _why = TextEditingController();
  bool _open = false, _busy = false;
  String _state = '';
  Timer? _timer;
  Future<void> _queue = Future.value();

  String get _key => isoDay(_day);
  Json get _entry => _entries[_key] ?? {};
  List<String> get _thanks => (_entry['g'] as List? ?? const []).cast<String>();

  @override
  void initState() {
    super.initState();
    _store;
    if (Platform.diaryOpen) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    if (_timer != null) _flush();
    _journal.dispose();
    _why.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    final ok = await attempt(() async {
      final rows = ref.read(dbProvider).diary;
      final texts = await Future.wait([for (final r in rows) Platform.diaryDecrypt(r.text('data'))]);
      for (final (i, r) in rows.indexed) {
        final day = r.text('on_date');
        _ids[day] = r.id;
        _entries[day] = jsonDecode(texts[i]) as Json;
      }
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _open = ok;
    });
    if (ok) _show(_day);
  }

  void _show(DateTime day) => setState(() {
    _day = day;
    _journal.text = _entry['j'] as String? ?? '';
    _why.text = _entry['w'] as String? ?? '';
  });

  void _set(String k, Object? v) {
    setState(() {
      _entries[_key] = {..._entry, k: v};
      _dirty.add(_key);
      _state = 'Saving';
    });
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 900), _flush);
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    final days = {..._dirty};
    _dirty.clear();
    _queue = _queue.then((_) async {
      try {
        for (final day in [...days]) {
          final data = await Platform.diaryEncrypt(jsonEncode(_entries[day]));
          await _store.put('diary', {'id': _ids[day] ??= newId(), 'on_date': day, 'data': data});
          days.remove(day);
        }
        if (mounted && _dirty.isEmpty) setState(() => _state = 'Saved');
      } catch (e) {
        _dirty.addAll(days);
        toast(friendlyError(e), action: 'Try again', onAction: () async => _flush());
        if (mounted) setState(() => _state = 'Not saved');
      }
    });
  }

  /// Saves anything waiting. Returns whether everything reached the server.
  Future<bool> _settled() async {
    if (_dirty.isNotEmpty) _flush();
    await _queue;
    return _dirty.isEmpty;
  }

  Future<void> _unlock() async {
    final rows = ref.read(dbProvider).diary, first = rows.isEmpty;
    final pass = await askText(context, first ? 'Choose a diary passphrase' : 'Unlock your diary', label: 'Passphrase', obscure: true,
        help: first ? 'Use at least 10 characters. If you forget it, your entries cannot be recovered by anyone.' : null);
    if (pass == null || pass.isEmpty || !mounted) return;
    if (first && !await _confirmNew(pass)) return;
    setState(() => _busy = true);
    var ok = false;
    await attempt(() async => ok = await Platform.diaryUnlock(pass, first ? '' : rows.first.text('data')));
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return toast('That passphrase did not open your diary.');
    await _load();
  }

  Future<bool> _confirmNew(String pass) async {
    if (pass.length < 10) {
      toast('Use at least 10 characters.');
      return false;
    }
    final again = await askText(context, 'Type it again', label: 'Passphrase', obscure: true);
    if (again != null && again != pass) toast('The passphrases do not match.');
    return again == pass && mounted;
  }

  Future<void> _lock() async {
    if (!await _settled()) return toast('Your last change is not saved yet. Try again before locking.');
    Platform.diaryLock();
    if (!mounted) return;
    setState(() {
      _entries.clear();
      _ids.clear();
      _journal.clear();
      _why.clear();
      _open = false;
      _state = '';
    });
  }

  Future<void> _changePassphrase() async {
    final pass = await askText(context, 'New diary passphrase', label: 'Passphrase', obscure: true, help: 'Every entry is encrypted again with the new passphrase.');
    if (pass == null || !mounted || !await _confirmNew(pass)) return;
    if (!await _settled()) return toast('Your last change is not saved yet. Try again first.');
    setState(() => _busy = true);
    final ok = await attempt(() async {
      await Platform.diaryUnlock(pass, '');
      await _store.putAll('diary', [
        for (final r in ref.read(dbProvider).diary)
          {...r.j, 'data': await Platform.diaryEncrypt(jsonEncode(_entries[r.text('on_date')]))},
      ]);
    }, done: 'Passphrase changed');
    if (!mounted) return;
    setState(() => _busy = false);
    // The server still has the old encryption, so ask for the old passphrase again.
    if (!ok) await _lock();
  }

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(ref.watch(clockProvider)), theme = Theme.of(context);
    if (!_open) {
      return Scaffold(
        appBar: AppBar(title: const Text('Diary')),
        body: Center(
          child: _busy
              ? const CircularProgressIndicator()
              : Empty(Icons.lock_outline, 'Your private diary', 'Gratitude, mood and journal, encrypted so only your passphrase can open them.',
                  action: ref.watch(dbProvider).diary.isEmpty ? 'Set a passphrase' : 'Unlock', onAction: _unlock),
        ),
      );
    }
    final past = _entries.keys.toList()..sort((a, b) => b.compareTo(a));
    Widget older(String title, bool Function(Json) has, String Function(Json) text) {
      final days = past.where((d) => d != _key && has(_entries[d]!)).take(30).toList();
      return days.isEmpty ? const SizedBox.shrink() : Section(title, children: [
        for (final d in days)
          ListTile(title: Text(DateFormat('EEE, d MMM yyyy').format(parseDay(d)!)),
              subtitle: Text(text(_entries[d]!), maxLines: 3, overflow: TextOverflow.ellipsis), onTap: () => _show(parseDay(d)!)),
      ]);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Diary'),
        actions: [
          Text(_state, style: theme.textTheme.bodySmall),
          IconButton(icon: const Icon(Icons.lock_outline), tooltip: 'Lock diary', onPressed: _busy ? null : _lock),
          PopupMenuButton<String>(
            tooltip: 'More', onSelected: (_) => _changePassphrase(),
            itemBuilder: (_) => const [PopupMenuItem(value: 'pass', child: Text('Change passphrase'))],
          ),
        ],
      ),
      body: _busy ? const Center(child: CircularProgressIndicator()) : PageBody(width: 680, children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'gratitude', label: Text('Gratitude')), ButtonSegment(value: 'mood', label: Text('Mood')), ButtonSegment(value: 'journal', label: Text('Journal')),
          ],
          selected: {_section}, onSelectionChanged: (v) => setState(() => _section = v.first),
        ),
        Row(children: [
          IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Previous day', onPressed: () => _show(addDays(_day, -1))),
          Expanded(
            child: TextButton(
              onPressed: () async {
                final d = await pickDay(context, _day);
                if (d != null) d.isAfter(today) ? toast('Choose today or an earlier day.') : _show(d);
              },
              child: Text('${dayLabel(_day, today)}, ${DateFormat('d MMMM').format(_day)}'),
            ),
          ),
          IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Next day', onPressed: _day.isBefore(today) ? () => _show(addDays(_day, 1)) : null),
        ]),
        const SizedBox(height: 8),
        ...switch (_section) {
          'mood' => [
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final m in _moods.entries)
                ChoiceChip(
                  avatar: Icon(m.value.$1, size: 20), label: Text(m.value.$2), showCheckmark: false, selected: _entry['m'] == m.key,
                  onSelected: (_) => _set('m', m.key),
                ),
            ]),
            const SizedBox(height: 16),
            TextField(controller: _why, minLines: 2, maxLines: 6, onChanged: (v) => _set('w', v), decoration: const InputDecoration(labelText: 'What shaped your mood?', alignLabelWithHint: true)),
            const SizedBox(height: 20),
            Section('Last 30 days', children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(spacing: 4, runSpacing: 4, children: [
                  for (var i = 29; i >= 0; i--)
                    () {
                      final d = addDays(today, -i), mood = _moods[_entries[isoDay(d)]?['m']];
                      return IconButton(
                        tooltip: '${DateFormat('d MMM').format(d)}: ${mood?.$2 ?? 'not recorded'}', onPressed: () => _show(d),
                        icon: Icon(mood?.$1 ?? Icons.circle_outlined, color: mood == null ? theme.colorScheme.outlineVariant : theme.colorScheme.primary),
                      );
                    }(),
                ]),
              ),
            ]),
          ],
          'journal' => [
            TextField(
              controller: _journal, minLines: 12, maxLines: null, textCapitalization: TextCapitalization.sentences, onChanged: (v) => _set('j', v),
              decoration: const InputDecoration(labelText: 'How was your day?', alignLabelWithHint: true),
            ),
            const SizedBox(height: 20),
            older('Earlier entries', (e) => '${e['j'] ?? ''}'.trim().isNotEmpty, (e) => '${e['j']}'),
          ],
          _ => [
            Section('Today I am grateful for', children: [
              for (final (i, t) in _thanks.indexed)
                ListTile(
                  leading: const Icon(Icons.favorite_outline), title: Text(t),
                  trailing: IconButton(icon: const Icon(Icons.close), tooltip: 'Remove', onPressed: () => _set('g', [..._thanks]..removeAt(i))),
                ),
              AddLine(label: _thanks.isEmpty ? 'One good thing' : 'Another one', onAdd: (v) => _set('g', [..._thanks, v])),
            ]),
            older('Earlier', (e) => (e['g'] as List? ?? const []).isNotEmpty, (e) => (e['g'] as List).join(', ')),
          ],
        },
      ]),
    );
  }
}
