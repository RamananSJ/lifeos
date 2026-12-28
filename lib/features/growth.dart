import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalogue.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'meals.dart';
import 'money.dart';
import 'tasks.dart';

DateTime mondayOf(DateTime d) => addDays(dateOnly(d), 1 - d.weekday);
StudyWeek? studyWeek(Db db, DateTime monday) => db.studyWeeks.where((w) => w.on == monday).firstOrNull;

Future<void> tickTopic(Store store, StudyWeek w, int i) => attempt(() => store.put('study_weeks', {
  ...w.j, 'topics': [for (final (n, t) in w.topics.indexed) n == i ? {...t, 'd': t['d'] != true} : t],
}));

class StudyPage extends ConsumerStatefulWidget {
  const StudyPage({super.key});
  @override
  ConsumerState<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends ConsumerState<StudyPage> {
  DateTime _monday = mondayOf(DateTime.now());
  Store get _store => ref.read(storeProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider)), week = studyWeek(db, _monday);
    // Suggested weeks move on only when used, so skipping a week skips no topics.
    final n = db.studyWeeks.where((w) => w.suggested && w.on.isBefore(_monday)).length, ideas = suggestedWeek(n);
    Future<void> start(bool suggested) =>
        attempt(() => _store.put('study_weeks', {'week_on': isoDay(_monday), 'suggested': suggested, 'topics': suggested ? ideas : <Json>[]}));
    Future<void> topics(List<Json> t) => attempt(() => _store.put('study_weeks', {...week!.j, 'topics': t}));
    String day(Object? w) => w == null ? 'Any day' : DateFormat('EEEE').format(addDays(_monday, (w as int) - 1));
    final done = week?.topics.where((t) => t['d'] == true).length ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Study')),
      body: PageBody(children: [
        Row(children: [
          IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Previous week', onPressed: () => setState(() => _monday = addDays(_monday, -7))),
          Expanded(
            child: Text(_monday == mondayOf(today) ? 'This week' : 'Week of ${DateFormat('d MMM').format(_monday)}',
                textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          ),
          IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Next week', onPressed: () => setState(() => _monday = addDays(_monday, 7))),
        ]),
        const SizedBox(height: 12),
        if (week == null) ...[
          Section('Suggested, week ${n % 12 + 1} of 12', children: [
            for (final t in ideas) ListTile(title: Text('${t['t']}'), subtitle: Text('${day(t['w'])}, ${tracks[t['k']]}')),
          ]),
          const Text('Plan 1 to 2 hours a day.'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(onPressed: () => start(true), child: const Text('Use this plan')),
            OutlinedButton(onPressed: () => start(false), child: const Text('Enter my own topics')),
          ]),
        ] else ...[
          if (week.topics.isNotEmpty) ...[
            LinearProgressIndicator(value: done / week.topics.length, minHeight: 6, borderRadius: BorderRadius.circular(3), semanticsLabel: 'Topics finished'),
            const SizedBox(height: 12),
          ],
          Section('$done of ${week.topics.length} finished', children: [
            for (final (i, t) in week.topics.indexed)
              CheckboxListTile(
                value: t['d'] == true, onChanged: (_) => tickTopic(_store, week, i), controlAffinity: ListTileControlAffinity.leading,
                title: Text('${t['t']}'), subtitle: Text('${day(t['w'])}, ${tracks[t['k']] ?? 'My topic'}'),
                secondary: PopupMenuButton<int>(
                  tooltip: 'Change day or remove',
                  onSelected: (v) => topics(v == -1 ? ([...week.topics]..removeAt(i)) : [for (final (n, x) in week.topics.indexed) n == i ? {...x, 'w': v == 0 ? null : v} : x]),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 0, child: Text('Any day')),
                    for (var d = 1; d <= 7; d++) PopupMenuItem(value: d, child: Text(day(d))),
                    const PopupMenuItem(value: -1, child: Text('Remove')),
                  ],
                ),
              ),
            AddLine(label: 'Add a topic', onAdd: (v) => topics([...week.topics, {'t': v, 'k': 'own', 'w': null, 'd': false}])),
          ]),
          TextButton(
            onPressed: () async {
              if (await confirm(context, 'Choose this week again?', 'This clears the topics and ticks for this week.', 'Clear week', danger: true)) {
                await attempt(() => _store.deleteForever('study_weeks', week.id));
              }
            },
            child: const Text('Start this week over'),
          ),
        ],
      ]),
    );
  }
}

class HabitTile extends ConsumerWidget {
  const HabitTile(this.habit, {super.key, this.menu = false});
  final Habit habit;
  final bool menu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider)), store = ref.read(storeProvider.notifier), h = habit;
    final amount = db.habitLog(h.id, today)?['amount'] as int? ?? 0, done = amount >= h.target, streak = db.streak(h, today);
    void log(int v) => attempt(() => store.logHabit(h, today, v));
    return ListTile(
      leading: Checkbox(value: done, onChanged: (v) => log(v == true ? h.target : 0)), title: Text(h.name),
      subtitle: Text([if (h.target > 1 || h.unit.isNotEmpty) '$amount of ${h.target} ${h.unit}'.trim(), streak == 0 ? 'No streak yet' : '$streak-day streak'].join(', ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (h.target > 1) ...[
          IconButton(icon: const Icon(Icons.remove), tooltip: 'Less', onPressed: amount == 0 ? null : () => log(amount - 1)),
          IconButton(icon: const Icon(Icons.add), tooltip: 'More', onPressed: () => log(amount + 1)),
        ],
        if (menu)
          IconButton(
            icon: const Icon(Icons.delete_outline), tooltip: 'Delete ${h.name}',
            onPressed: () => attempt(() async {
              await store.hide('habits', h.id);
              toast('Deleted ${h.name}', action: 'Undo', onAction: () => store.unhide('habits', h.id));
            }),
          ),
      ]),
    );
  }
}

const _habitIdeas = [
  ('Read', 2, 'pages'), ('Exercise', 20, 'minutes'), ('Drink water', 8, 'glasses'), ('Walk', 30, 'minutes'),
  ('Sleep by 11', 1, ''), ('No outside food', 1, ''), ('Meditate', 10, 'minutes'),
];

class HabitsPage extends ConsumerWidget {
  const HabitsPage({super.key});

  Future<void> _addBook(BuildContext context, Store store, Db db) async {
    final title = await askText(context, 'Add a book', label: 'Title');
    if (title == null || title.isEmpty || !context.mounted) return;
    final pages = await askText(context, 'How many pages?', label: 'Pages (optional)');
    if (pages == null) return;
    final n = int.tryParse(pages);
    await attempt(() async {
      await store.put('books', {'title': title, 'pages': n == null || n < 1 ? null : n});
      if (!db.habits.any((h) => h.unit == 'pages')) await store.put('habits', {'name': 'Read', 'target': 2, 'unit': 'pages'});
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), store = ref.read(storeProvider.notifier);
    final have = {for (final h in db.habits) h.name.toLowerCase()};
    final reading = db.books.where((b) => !b.finished).toList(), finished = db.books.where((b) => b.finished).toList();
    Future<void> own() async {
      final name = await askText(context, 'New habit');
      if (name == null || name.isEmpty || !context.mounted) return;
      final target = await askText(context, 'Daily target', label: 'A number, such as 1 or 20', initial: '1');
      final n = int.tryParse(target ?? '');
      if (target == null) return;
      if (n == null || n < 1) return toast('Enter a whole number, such as 1 or 20.');
      await attempt(() => store.put('habits', {'name': name, 'target': n}));
    }

    Widget book(Book b) => ListTile(
      leading: const Icon(Icons.menu_book_outlined), title: Text(b.title),
      subtitle: Text(b.finished ? 'Finished' : 'Page ${b.page}${b.pages == null ? '' : ' of ${b.pages}'}'),
      trailing: PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (a) => attempt(() => a == 'done'
            ? store.put('books', {...b.j, 'finished_on': b.finished ? null : isoDay(DateTime.now())})
            : store.hide('books', b.id)),
        itemBuilder: (_) => [
          PopupMenuItem(value: 'done', child: Text(b.finished ? 'Read again' : 'Mark finished')), const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
      onTap: () async {
        final v = await askText(context, 'Which page are you on?', label: 'Page', initial: '${b.page}');
        if (v == null) return;
        final page = int.tryParse(v);
        if (page == null || page < 0 || b.pages != null && page > b.pages!) return toast('Enter a page number${b.pages == null ? '' : ' up to ${b.pages}'}.');
        await attempt(() => store.readTo(b, page));
      },
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Reading and habits')),
      body: PageBody(children: [
        Section('Reading', trailing: IconButton(icon: const Icon(Icons.add), tooltip: 'Add a book', onPressed: () => _addBook(context, store, db)), children: [
          if (reading.isEmpty) ListTile(title: const Text('Add the book you are reading'), subtitle: const Text('Even 2 pages a day adds up.'), onTap: () => _addBook(context, store, db)),
          for (final b in reading) book(b),
        ]),
        if (db.habits.isNotEmpty) Section('Today', children: [for (final h in db.habits) HabitTile(h, menu: true)]),
        Text('Add a habit', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (name, target, unit) in _habitIdeas)
            if (!have.contains(name.toLowerCase()))
              ActionChip(
                avatar: const Icon(Icons.add, size: 18), label: Text(target == 1 ? name : '$name, $target $unit'),
                onPressed: () => attempt(() => store.put('habits', {'name': name, 'target': target, 'unit': unit})),
              ),
          ActionChip(avatar: const Icon(Icons.edit_outlined, size: 18), label: const Text('Something else'), onPressed: own),
        ]),
        const SizedBox(height: 20),
        if (finished.isNotEmpty) Section('Finished books', count: finished.length, children: [for (final b in finished) book(b)]),
      ]),
    );
  }
}

class ReviewPage extends ConsumerStatefulWidget {
  const ReviewPage({super.key});
  @override
  ConsumerState<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends ConsumerState<ReviewPage> {
  DateTime _monday = mondayOf(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), now = ref.watch(clockProvider), end = addDays(_monday, 7);
    bool within(DateTime? d, [int back = 0]) => d != null && !d.isBefore(addDays(_monday, -back)) && d.isBefore(addDays(end, -back));
    int spent(int back) => db.spending.where((p) => within(p.paidOn, back)).fold(0, (s, p) => s + p.amount);
    final done = db.tasks.where((t) => t.status == 'completed' && within(t.completedAt)).toList();
    final late = db.tasks.where((t) => t.overdue(now)).toList();
    final week = studyWeek(db, _monday), studied = week?.topics.where((t) => t['d'] == true).length ?? 0;
    final days = [for (var i = 0; i < 7; i++) if (!addDays(_monday, i).isAfter(now)) addDays(_monday, i)];
    final diff = spent(0) - spent(7);
    return Scaffold(
      appBar: AppBar(title: const Text('Week in review')),
      body: PageBody(children: [
        Row(children: [
          IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Previous week', onPressed: () => setState(() => _monday = addDays(_monday, -7))),
          Expanded(child: Text('${DateFormat('d MMM').format(_monday)} to ${DateFormat('d MMM').format(addDays(end, -1))}',
              textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
          IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Next week',
              onPressed: end.isAfter(now) ? null : () => setState(() => _monday = addDays(_monday, 7))),
        ]),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(spacing: 32, runSpacing: 16, children: [
              Figure('Tasks finished', '${done.length}'),
              Figure('Spent', db.shown(spent(0))),
              Figure('Study topics', week == null ? 'No plan' : '$studied of ${week.topics.length}'),
              Figure('Days cooked', '${{for (final m in db.meals) if (m.eating == 'cook' && within(m.on) && !m.on.isAfter(now)) m.on}.length}'),
              Figure('Diary days', '${db.diary.where((d) => within(parseDay(d.j['on_date']))).length}'),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(diff == 0 ? 'Spending matches the week before.' : 'You spent ${db.shown(diff.abs())} ${diff > 0 ? 'more' : 'less'} than the week before.'),
        ),
        if (db.habits.isNotEmpty)
          Section('Habits', children: [
            for (final h in db.habits) ListTile(title: Text(h.name), trailing: Text('${days.where((d) => db.habitDone(h, d)).length} of ${days.length} days')),
          ]),
        if (late.isNotEmpty) Section('Still open', count: late.length, children: [for (final t in late.take(10)) TaskTile(t)]),
        if (done.isNotEmpty) Section('Finished', count: done.length, children: [for (final t in done.take(20)) TaskTile(t)]),
      ]),
    );
  }
}

/// What today's routine still needs, shown on the Today tab.
class RoutineSection extends ConsumerWidget {
  const RoutineSection({super.key, required this.open});
  final void Function(String path) open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider)), store = ref.read(storeProvider.notifier);
    final week = studyWeek(db, mondayOf(today)), meals = unplannedDays(db, today);
    final diary = db.diary.any((d) => d.j['on_date'] == isoDay(today));
    return Section('Your day', children: [
      if (meals.isNotEmpty)
        ListTile(
          leading: const Icon(Icons.restaurant_menu), title: Text('Plan meals for ${meals.map((d) => dayLabel(d, today).toLowerCase()).join(', ')}'),
          onTap: () => open('/meals'),
        ),
      if (week == null) ListTile(leading: const Icon(Icons.school_outlined), title: const Text('Choose what to study this week'), onTap: () => open('/study')),
      if (week != null)
        for (final (i, t) in week.topics.indexed)
          if (t['w'] == today.weekday)
            ListTile(
              leading: Checkbox(value: t['d'] == true, onChanged: (_) => tickTopic(store, week, i)), title: Text('${t['t']}'),
              subtitle: Text(tracks[t['k']] ?? 'My topic'), onTap: () => open('/study'),
            ),
      for (final h in db.habits) HabitTile(h),
      ListTile(
        leading: Icon(diary ? Icons.check_circle_outline : Icons.auto_stories_outlined), title: Text(diary ? 'Diary written today' : 'Write your diary'),
        subtitle: const Text('Gratitude, mood and journal'), onTap: () => open('/diary'),
      ),
    ]);
  }
}
