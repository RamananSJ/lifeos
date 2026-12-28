import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'db.dart';
import 'format.dart';
import 'models.dart';
import 'platform.dart';
import 'recurrence.dart';
import 'reminders.dart';
import 'split.dart';

SupabaseClient get _api => Supabase.instance.client;

final authProvider = StreamProvider<AuthState>((ref) => _api.auth.onAuthStateChange);
final userIdProvider = Provider<String?>((ref) {
  ref.watch(authProvider);
  return _api.auth.currentUser?.id;
});

/// The current time, refreshed every minute and when the app is reopened,
/// so overdue items and the midnight rollover stay right.
class Clock extends Notifier<DateTime> {
  @override
  DateTime build() {
    final timer = Timer.periodic(const Duration(minutes: 1), (_) => state = DateTime.now());
    final life = AppLifecycleListener(onResume: () => state = DateTime.now());
    ref.onDispose(() {
      timer.cancel();
      life.dispose();
    });
    return DateTime.now();
  }
}

final clockProvider = NotifierProvider<Clock, DateTime>(Clock.new);
final storeProvider = AsyncNotifierProvider<Store, Db>(Store.new, retry: (_, _) => null);

/// The loaded data. Only used below the shell, which waits for loading to finish.
final dbProvider = Provider<Db>((ref) => ref.watch(storeProvider).requireValue);

String newId() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String friendlyError(Object e) => switch (e) {
  AuthException(:final message) => message,
  PostgrestException(code: '42P01' || '42703' || 'PGRST204' || 'PGRST205') =>
    'The database needs an update. Run supabase/schema.sql in the Supabase SQL Editor, then try again.',
  PostgrestException(code: '23505') => 'This was already added on another device. Reload LifeOS to see it.',
  PostgrestException(code: 'PGRST301' || 'PGRST303') => 'Your session has expired. Please log in again.',
  PostgrestException(:final message) => 'The change was not saved: $message',
  _ when '$e'.contains('ClientException') || '$e'.contains('Failed to fetch') =>
    'No connection. Check your internet and try again.',
  _ => '$e'.replaceFirst(RegExp(r'^(Exception|Error): '), ''),
};

const _tables = [
  'categories', 'people', 'series', 'tasks', 'commitments', 'payments', 'notes', 'important_dates', 'inbox_items', 'links',
  'subscriptions', 'outings', 'dishes', 'meal_plans', 'grocery_items', 'diary', 'study_weeks', 'habits', 'habit_logs', 'books',
];

const _defaultCategories = {
  'task': ['Work', 'Personal', 'Learning', 'Finance', 'Social', 'Health and fitness'],
  'money': ['Rent', 'Bills', 'Subscriptions', 'Groceries', 'Food', 'Travel', 'Shopping', 'Health', 'Credit card bill', 'Loan or EMI', 'Other',
    'Water', 'Electricity', 'Outings', 'Clothes', 'Office cafeteria', 'Rapido', 'Petrol', 'Travel to Chennai'],
  'note': ['Ideas', 'Personal', 'Work', 'Shopping', 'Travel', 'Journal'],
};

/// Payments in these categories do not count as spending by default, so a card purchase is not counted twice.
const _notSpending = {'Credit card bill', 'Loan or EMI'};

/// Loads all of the user's data and applies every change to the server and the local copy.
class Store extends AsyncNotifier<Db> {
  DateTime _loadedAt = DateTime.now();

  @override
  Future<Db> build() async {
    final user = ref.watch(userIdProvider);
    if (user == null) return Db({for (final t in _tables) t: {}}, {});
    final life = AppLifecycleListener(onResume: () {
      // Pick up changes made on another device.
      if (DateTime.now().difference(_loadedAt).inMinutes >= 5) unawaited(refresh().catchError((_) {}));
    });
    ref.onDispose(life.dispose);
    return _load();
  }

  Db get _db => state.requireValue;

  Future<Db> _load() async {
    var profile = await _api.from('profiles').select().maybeSingle();
    profile ??= await _api.from('profiles').upsert({'user_id': _api.auth.currentUser!.id, 'timezone': Platform.timezone}).select().single();
    if ((profile['plan_version'] as int? ?? 0) < 1) {
      await _seedCategories();
      profile = await _api.from('profiles').update({'plan_version': 1}).eq('user_id', profile['user_id'] as String).select().single();
    }
    await _purgeTrash();
    final loaded = await Future.wait([for (final t in _tables) _all(t)]);
    var db = Db({
      for (final (i, t) in _tables.indexed) t: {for (final r in loaded[i]) r['id'] as String: r},
    }, profile);
    db = await _generatePayments(db);
    await _topUpYearly(db);
    _loadedAt = DateTime.now();
    return db;
  }

  /// The server returns at most 1,000 rows at a time.
  Future<List<Json>> _all(String table) async {
    final rows = <Json>[];
    while (true) {
      final page = await _api.from(table).select().order('id').range(rows.length, rows.length + 999);
      rows.addAll(page);
      if (page.length < 1000) return rows;
    }
  }

  /// Adds the standard categories that are missing. Existing ones are left alone.
  Future<void> _seedCategories() async {
    final have = {for (final r in await _api.from('categories').select('kind, name')) '${r['kind']} ${r['name']}'.toLowerCase()};
    var color = 0;
    final rows = [
      for (final MapEntry(key: kind, value: names) in _defaultCategories.entries)
        for (final (i, name) in names.indexed)
          {
            'kind': kind, 'name': name, 'sort': i, 'color': color++ % 8, 'counts_spending': !_notSpending.contains(name),
            'budget': name == 'Petrol' ? 100000 : null,
          },
    ].where((r) => !have.contains('${r['kind']} ${r['name']}'.toLowerCase())).toList();
    if (rows.isNotEmpty) await _api.from('categories').insert(rows);
  }

  /// Trash is kept for 30 days, as are records of sent reminders.
  Future<void> _purgeTrash() async {
    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String();
    await Future.wait<void>([
      for (final k in Kind.values) _api.from(k.table).delete().lt('deleted_at', cutoff),
      _api.from('reminder_queue').delete().lt('sent_at', cutoff),
    ]);
  }

  Future<void> refresh() async {
    final db = await _load();
    if (ref.mounted) state = AsyncData(db);
  }

  /// Saves a full row. The screen updates at once and goes back if the server refuses.
  Future<String> put(String table, Json row) async {
    final before = _db.row(table, row['id'] as String?);
    final now = DateTime.now().toUtc().toIso8601String();
    final next = {...?before, ...row, 'id': row['id'] ?? newId(), 'updated_at': now};
    next['created_at'] ??= now;
    final id = next['id'] as String;
    state = AsyncData(_db.withRow(table, next));
    try {
      final saved = await _api.from(table).upsert(next).select().single();
      state = AsyncData(_db.withRow(table, saved));
      return id;
    } catch (_) {
      state = AsyncData(before == null ? _db.withoutRow(table, id) : _db.withRow(table, before));
      rethrow;
    }
  }

  /// Saves a record and rewrites its waiting notifications.
  Future<String> save(Kind kind, Json row) async {
    final id = await put(kind.table, row);
    await syncReminders(kind, id);
    if (kind == Kind.outing) await _syncOuting(id);
    return id;
  }

  /// Removes a record that has no trash page. Reversed by [unhide].
  Future<void> hide(String table, String id) =>
      put(table, {'id': id, 'deleted_at': DateTime.now().toUtc().toIso8601String()});
  Future<void> unhide(String table, String id) => put(table, {'id': id, 'deleted_at': null});

  Future<void> syncReminders(Kind kind, String id) async {
    if (kind != Kind.task && kind != Kind.commitment && kind != Kind.date) return;
    final row = _db.row(kind.table, id);
    final planned = row == null ? <Json>[] : plannedReminders(kind, row, _db, DateTime.now());
    final active = row != null &&
        row['deleted_at'] == null &&
        switch (kind) {
          Kind.task => Task(row).open,
          Kind.commitment => _db.isOpen(Commitment(row)),
          _ => true,
        };
    var old = _api.from('reminder_queue').delete().eq('parent_id', id).isFilter('sent_at', null);
    if (active) old = old.eq('snoozed', false);
    await old;
    if (planned.isNotEmpty) await _api.from('reminder_queue').insert(planned);
  }

  /// Rebuilds every waiting notification, after a restore or a change to quiet hours.
  Future<void> syncAllReminders() async {
    await _api.from('reminder_queue').delete().isFilter('sent_at', null).eq('snoozed', false);
    final now = DateTime.now();
    final all = [
      for (final t in _db.tasks) ...plannedReminders(Kind.task, t.j, _db, now),
      for (final c in _db.commitments) ...plannedReminders(Kind.commitment, c.j, _db, now),
      for (final d in _db.dates) ...plannedReminders(Kind.date, d.j, _db, now),
    ];
    if (all.isNotEmpty) await _api.from('reminder_queue').insert(all);
  }

  /// Queues the coming years' notifications for yearly dates that have none waiting.
  Future<void> _topUpYearly(Db db) async {
    final yearly = db.dates.where((d) => d.yearly && d.maps('reminders').isNotEmpty).toList();
    if (yearly.isEmpty) return;
    final waiting = {
      for (final r in await _api.from('reminder_queue').select('parent_id').eq('parent_type', 'date').isFilter('sent_at', null))
        r['parent_id'],
    };
    final missing = [
      for (final d in yearly)
        if (!waiting.contains(d.id)) ...plannedReminders(Kind.date, d.j, db, DateTime.now()),
    ];
    if (missing.isNotEmpty) await _api.from('reminder_queue').insert(missing);
  }

  Future<void> snooze(Kind kind, String id, DateTime until) async {
    final row = _db.row(kind.table, id);
    if (row == null) throw Exception('This item no longer exists.');
    await _api.from('reminder_queue').insert({
      'parent_type': kind.name, 'parent_id': id, 'remind_at': until.toUtc().toIso8601String(),
      'title': _db.titleOf(kind, row), 'body': 'Snoozed reminder', 'snoozed': true,
    });
  }

  /// Moves a record to the trash. Reversed by [restore].
  Future<void> trash(Kind kind, String id) =>
      save(kind, {..._db.row(kind.table, id)!, 'deleted_at': DateTime.now().toUtc().toIso8601String()});

  Future<void> restore(Kind kind, String id) => save(kind, {..._db.row(kind.table, id)!, 'deleted_at': null});

  Future<void> deleteForever(String table, String id) async {
    await _api.from(table).delete().eq('id', id);
    state = AsyncData(_db.withoutRow(table, id));
  }

  // Tasks

  /// Completes or cancels a task and, if it repeats, creates the next one. Returns the new task's id.
  Future<String?> finishTask(Task t, {bool cancelled = false, bool stopRepeating = false}) async {
    await save(Kind.task, {
      ...t.j,
      'status': cancelled ? 'cancelled' : 'completed',
      'completed_at': cancelled ? null : DateTime.now().toUtc().toIso8601String(),
    });
    final series = _db.series(t.seriesId);
    if (series == null || series.ended) return null;
    if (stopRepeating) {
      await endSeries(series.id);
      return null;
    }
    if (_db.tasks.any((x) => x.seriesId == series.id && x.open)) return null;
    final today = dateOnly(DateTime.now());
    final rule = series.rule;
    final last = t.occurrence ?? t.due ?? today;
    // Missed dates in between are not recreated: only one occurrence is open at a time.
    final next = rule.afterCompletion
        ? rule.nextFromCompletion(today)
        : rule.nextAfter(last.isBefore(today) ? addDays(today, -1) : last);
    if (next == null) {
      await endSeries(series.id);
      return null;
    }
    return save(Kind.task, _occurrence(series, next));
  }

  /// Undoes [finishTask], removing the occurrence it created.
  Future<void> reopenTask(String id, {String status = 'not_started', String? createdNext}) async {
    if (createdNext != null) {
      await deleteForever('tasks', createdNext);
      await _api.from('reminder_queue').delete().eq('parent_id', createdNext).isFilter('sent_at', null);
    }
    await save(Kind.task, {..._db.row('tasks', id)!, 'status': status, 'completed_at': null});
  }

  // Repeating records

  Json _occurrence(Series s, DateTime day) => {...s.template, 'series_id': s.id, 'due_on': isoDay(day), 'occurrence_on': isoDay(day)};

  static Json _template(Json row) {
    final t = {...row}..removeWhere((k, _) => const {
      'id', 'user_id', 'created_at', 'updated_at', 'deleted_at', 'series_id', 'due_on', 'occurrence_on',
      'completed_at', 'closed_as', 'status',
    }.contains(k));
    // An exact-time reminder belongs to one occurrence only.
    t['reminders'] = [for (final r in Rec(row).maps('reminders')) if (r['t'] != 'exact') r];
    if (row['subtasks'] != null) t['subtasks'] = [for (final s in Rec(row).maps('subtasks')) {...s, 'd': false}];
    return t;
  }

  Future<void> endSeries(String id) => put('series', {..._db.row('series', id)!, 'ended': true});

  /// Saves a task or commitment along with its repeat rule. With [future], the change also
  /// applies to later occurrences; otherwise only this one changes.
  Future<String> saveRepeating(Kind kind, Json row, Rule? rule, {bool future = true}) async {
    final old = _db.series(row['series_id'] as String?);
    if (!future && old != null) return save(kind, row);
    if (rule == null) {
      final id = await save(kind, row);
      if (old != null && !old.ended) await endSeries(old.id);
      return id;
    }
    final due = parseDay(row['due_on']) ?? dateOnly(DateTime.now());
    final oldDue = parseDay(_db.row(kind.table, row['id'] as String?)?['due_on']);
    final ruleChanged = old == null || '${old.rule.toJson()}' != '${rule.toJson()}';
    final moved = oldDue != null && oldDue != due;
    // A new rule or date restarts the schedule here, leaving past occurrences alone.
    final restart = ruleChanged || moved;
    final seriesId = await put('series', {
      if (old != null && !restart) 'id': old.id,
      'kind': kind.name,
      'rule': (restart ? rule.copyWith(start: due) : rule).toJson(),
      'template': _template(row),
      'ended': false,
    });
    if (old != null && restart) await endSeries(old.id);
    final id = await save(kind, {
      ...row, 'series_id': seriesId, 'due_on': isoDay(due),
      'occurrence_on': restart ? isoDay(due) : row['occurrence_on'] ?? isoDay(due),
    });
    if (old != null) await _updateLater(kind, old.id, id, restart ? due : parseDay(row['occurrence_on']) ?? due, restart, _template(row));
    if (kind == Kind.commitment) state = AsyncData(await _generatePayments(_db));
    return id;
  }

  /// Applies a "this and future" edit to later occurrences that already exist and have no payments.
  Future<void> _updateLater(Kind kind, String series, String self, DateTime from, bool restart, Json template) async {
    final later = [
      for (final r in _db.tables[kind.table]!.values)
        if (r['series_id'] == series && r['id'] != self && r['deleted_at'] == null &&
            (parseDay(r['occurrence_on'])?.isAfter(from) ?? false) &&
            (kind == Kind.task ? Task(r).open : _db.isOpen(Commitment(r)) && _db.paid(Commitment(r)) == 0))
          r,
    ];
    for (final r in later) {
      if (restart) {
        await deleteForever(kind.table, r['id'] as String);
        await _api.from('reminder_queue').delete().eq('parent_id', r['id'] as String).isFilter('sent_at', null);
      } else {
        await save(kind, {...r, ...template});
      }
    }
  }

  /// Creates repeating payments up to 35 days ahead. Unpaid ones stay open and never block the next.
  Future<Db> _generatePayments(Db db) async {
    final horizon = addDays(dateOnly(DateTime.now()), 35);
    for (final s in db.tables['series']!.values.map(Series.new).where((s) => s.kind == 'commitment' && !s.ended).toList()) {
      final rule = s.rule;
      final existing = [
        for (final r in db.tables['commitments']!.values)
          if (r['series_id'] == s.id) ?parseDay(r['occurrence_on']),
        ?parseDay(s.j['generated_to']),
      ]..sort();
      var last = existing.isEmpty ? addDays(rule.start, -1) : existing.last;
      final rows = <Json>[];
      while (true) {
        final next = rule.nextAfter(last);
        if (next == null || next.isAfter(horizon)) break;
        rows.add(_occurrence(s, next));
        last = next;
      }
      if (rows.isNotEmpty) {
        // Another device may have created the same month already.
        final saved = await _api.from('commitments')
            .upsert(rows, onConflict: 'series_id,occurrence_on', ignoreDuplicates: true).select();
        for (final r in saved) {
          db = db.withRow('commitments', r);
        }
        final reminders = [for (final r in saved) ...plannedReminders(Kind.commitment, r, db, DateTime.now())];
        if (reminders.isNotEmpty) await _api.from('reminder_queue').insert(reminders);
      }
      // Remembered so that a payment deleted for good is not created again.
      if (!last.isBefore(rule.start) && last != parseDay(s.j['generated_to'])) {
        db = db.withRow('series', await _api.from('series').update({'generated_to': isoDay(last)}).eq('id', s.id).select().single());
      }
    }
    return db;
  }

  // Money

  Future<String> recordPayment(Commitment c, {required int amount, required DateTime on, String method = '', String note = ''}) async {
    final left = _db.outstanding(c);
    if (amount > left) throw Exception('Only ${_db.money(left)} is outstanding.');
    final id = await put('payments', {
      'commitment_id': c.id, 'amount': amount, 'paid_on': isoDay(on), 'method': method, 'note': note, 'person_id': c.personId,
    });
    await syncReminders(Kind.commitment, c.id);
    return id;
  }

  /// Removes a payment made by mistake, for Undo.
  Future<void> deletePayment(String id) async {
    final commitment = _db.row('payments', id)?['commitment_id'] as String?;
    await deleteForever('payments', id);
    if (commitment != null) await syncReminders(Kind.commitment, commitment);
  }

  /// Reverses a payment, or puts it back, and updates the balance and reminders.
  Future<void> setReversed(Payment p, bool reversed) async {
    if (p.commitmentId case final id? when !reversed) {
      final left = _db.outstanding(Commitment(_db.row('commitments', id)!));
      if (p.amount > left) throw Exception('Only ${_db.money(left)} is outstanding.');
    }
    await put('payments', {...p.j, 'reversed_at': reversed ? DateTime.now().toUtc().toIso8601String() : null});
    if (p.commitmentId case final id?) await syncReminders(Kind.commitment, id);
  }

  // Subscriptions

  /// Starts a subscription's payments in Money, with the first one on [from].
  Future<void> startSubscription(Subscription s, DateTime from) async {
    final id = await saveRepeating(Kind.commitment, {
      'direction': 'pay', 'title': s.name, 'amount': s.amount, 'due_on': isoDay(from), 'counts_spending': true,
      'category_id': _db.moneyCategory('Subscriptions')?.id, 'reminders': [ReminderSpec.days(2)],
    }, Rule(freq: Freq.monthly, start: from, interval: s.months));
    await put('subscriptions', {...s.j, 'active': true, 'series_id': _db.row('commitments', id)!['series_id']});
  }

  /// Stops a subscription and removes its unpaid payments from today on. Paid and overdue ones stay.
  Future<void> stopSubscription(Subscription s) async {
    if (s.seriesId case final series?) {
      await endSeries(series);
      final today = dateOnly(DateTime.now());
      for (final c in _db.commitments.where((c) => c.seriesId == series).toList()) {
        if (_db.isOpen(c) && _db.paid(c) == 0 && !(c.due?.isBefore(today) ?? true)) await trash(Kind.commitment, c.id);
      }
    }
    await put('subscriptions', {...s.j, 'active': false});
  }

  // Outings

  /// Who still owes whom, after payments already recorded in Money.
  List<Transfer> outingTransfers(String id, List<Json> expenses) => _outingTransfers(_db, id, expenses);

  static List<Transfer> _outingTransfers(Db db, String id, List<Json> expenses) {
    final nets = netsOf(expenses);
    void add(String who, int v) => nets[who] = (nets[who] ?? 0) + v;
    for (final c in db.commitments.where((c) => c.outingId == id && c.personId != null)) {
      final paid = c.isPay ? -db.paid(c) : db.paid(c);
      add(me, -paid);
      add(c.personId!, paid);
    }
    return settle(nets);
  }

  /// Keeps Money in step with an outing: one expense for your share, and one record per person you settle with.
  Future<void> _syncOuting(String id) async {
    final o = Outing(_db.row('outings', id)!);
    final share = o.trashed ? 0 : sharesOf(o.expenses)[me] ?? 0;
    final now = DateTime.now().toUtc().toIso8601String();

    final mine = _db.tables['payments']!.values.where((r) => r['outing_id'] == id && r['commitment_id'] == null).firstOrNull;
    if (share > 0) {
      await put('payments', {
        ...?mine, 'title': o.title, 'amount': share, 'paid_on': o.j['on_date'], 'outing_id': id, 'deleted_at': null,
        'category_id': mine?['category_id'] ?? _db.moneyCategory('Outings')?.id,
      });
    } else if (mine != null && mine['deleted_at'] == null) {
      await put('payments', {...mine, 'deleted_at': now});
    }

    final wanted = <(String, String), int>{
      if (!o.trashed)
        for (final t in _outingTransfers(_db, id, o.expenses))
          if (t.to == me) (t.from, 'receive'): t.amount else if (t.from == me) (t.to, 'pay'): t.amount,
    };
    final existing = {
      for (final r in _db.tables['commitments']!.values)
        if (r['outing_id'] == id && r['person_id'] != null) (r['person_id'] as String, r['direction'] as String): r,
    };
    for (final key in {...wanted.keys, ...existing.keys}) {
      final row = existing[key];
      final amount = (wanted[key] ?? 0) + (row == null ? 0 : _db.paid(Commitment(row)));
      if (amount > 0) {
        if (row != null && row['deleted_at'] == null && row['amount'] == amount && row['title'] == o.title) continue;
        // Your share is already counted as spending, so settling up is not.
        await save(Kind.commitment, {
          ...?row, 'direction': key.$2, 'person_id': key.$1, 'title': o.title, 'amount': amount,
          'counts_spending': false, 'outing_id': id, 'deleted_at': null,
        });
      } else if (row != null && row['deleted_at'] == null) {
        await trash(Kind.commitment, row['id'] as String);
      }
    }
  }

  // Diary, habits and reading

  /// Replaces several rows in one request, so either all change or none do.
  Future<void> putAll(String table, List<Json> rows) async {
    if (rows.isEmpty) return;
    var db = _db;
    for (final r in await _api.from(table).upsert(rows).select()) {
      db = db.withRow(table, r);
    }
    state = AsyncData(db);
  }

  Future<void> logHabit(Habit h, DateTime day, int amount) => put('habit_logs', {
    ...?_db.habitLog(h.id, day), 'habit_id': h.id, 'on_date': isoDay(day), 'amount': amount < 0 ? 0 : amount,
  });

  /// Moves a book to [page] and adds the pages read to the reading habit.
  Future<void> readTo(Book b, int page) async {
    final done = b.pages != null && page >= b.pages!, today = dateOnly(DateTime.now());
    await put('books', {...b.j, 'page': page, 'finished_on': done ? isoDay(today) : null});
    final habit = _db.habits.where((h) => h.unit == 'pages').firstOrNull;
    if (habit != null && page > b.page) {
      await logHabit(habit, today, (_db.habitLog(habit.id, today)?['amount'] as int? ?? 0) + page - b.page);
    }
  }

  // People

  /// Moves everything linked to [from] over to [into] (or to nobody), then trashes [from].
  Future<void> movePerson(String from, String? into) async {
    for (final table in ['commitments', 'payments', 'important_dates']) {
      for (final r in _db.tables[table]!.values.where((r) => r['person_id'] == from).toList()) {
        await put(table, {...r, 'person_id': into});
      }
    }
    for (final table in ['tasks', 'notes']) {
      for (final r in _db.tables[table]!.values.where((r) => Rec(r).strings('person_ids').contains(from)).toList()) {
        await put(table, {...r, 'person_ids': {for (final p in Rec(r).strings('person_ids')) if (p != from) p, ?into}.toList()});
      }
    }
    if (into != null) {
      for (final o in _db.outings.where((o) => o.personIds.contains(from)).toList()) {
        await put('outings', {
          ...o.j,
          'person_ids': {for (final p in o.personIds) p == from ? into : p}.toList(),
          'expenses': [
            for (final e in o.expenses)
              {...e, 'by': e['by'] == from ? into : e['by'], 'for': [for (final p in e['for'] as List) p == from ? into : p]},
          ],
        });
      }
    }
    for (final l in _db.links.where((l) => l.j['from_id'] == from || l.j['to_id'] == from).toList()) {
      if (into == null) {
        await deleteForever('links', l.id);
      } else {
        await put('links', {
          ...l.j,
          if (l.j['from_id'] == from) 'from_id': into,
          if (l.j['to_id'] == from) 'to_id': into,
        });
      }
    }
    await trash(Kind.person, from);
  }

  // Settings and data

  Future<void> saveProfile(Json changes) async {
    final before = _db.profile;
    state = AsyncData(_db.withProfile({...before, ...changes}));
    try {
      await _api.from('profiles').update(changes).eq('user_id', before['user_id'] as String);
    } catch (_) {
      state = AsyncData(_db.withProfile(before));
      rethrow;
    }
  }

  Json exportAll() => {for (final t in _tables) t: _db.tables[t]!.values.toList()};

  /// Replaces everything with a backup. The server does this in one step, so a failure changes nothing.
  Future<void> restoreAll(Json data) async {
    await _api.rpc<void>('restore_backup', params: {'data': data});
    // A version 1 backup has no version 2 categories.
    if (data['outings'] == null) await _seedCategories();
    await refresh();
    await syncAllReminders();
  }

  Future<void> deleteEverything() async {
    await _api.rpc<void>('delete_all_data');
    await _seedCategories();
    await refresh();
  }

  // Notifications

  Future<void> addDevice(String subscription) async {
    final s = jsonDecode(subscription) as Json;
    final keys = Map<String, dynamic>.from(s['keys'] as Map);
    await _api.from('push_subscriptions').upsert({
      'endpoint': s['endpoint'], 'p256dh': keys['p256dh'], 'auth': keys['auth'], 'device': Platform.device,
    });
  }

  Future<void> removeDevice(String endpoint) => _api.from('push_subscriptions').delete().eq('endpoint', endpoint);

  Future<void> sendTest() => _api.from('reminder_queue').insert({
    'parent_type': 'today', 'remind_at': DateTime.now().toUtc().toIso8601String(),
    'title': 'Test reminder', 'body': 'Notifications are working.',
  });

  Future<List<Json>> upcomingReminders() =>
      _api.from('reminder_queue').select().isFilter('sent_at', null).order('remind_at').limit(10);
}

