import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/shell.dart';
import '../core/catalogue.dart';
import '../core/format.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'growth.dart';
import 'meals.dart';

/// The home for everything beyond tasks, money and notes.
class LifePage extends ConsumerWidget {
  const LifePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider)), week = studyWeek(db, mondayOf(today));
    final waiting = unplannedDays(db, today).length, habits = db.habits.where((h) => db.habitDone(h, today)).length;
    Widget link(IconData icon, String title, String subtitle, String path) => ListTile(
      leading: Icon(icon), title: Text(title), subtitle: Text(subtitle), trailing: const Icon(Icons.chevron_right), onTap: () => context.push(path),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Life'), actions: commonActions(context, ref)),
      body: PageBody(children: [
        Section('Home', children: [
          link(Icons.restaurant_menu, 'Meals and groceries',
              waiting == 0 ? '${cookedDays(db, today)} of $cookTarget cooking days this month' : '$waiting of the next 3 days to plan', '/meals'),
          link(Icons.groups_outlined, 'Outings', 'Who came, who paid and who owes what', '/outings'),
          link(Icons.subscriptions_outlined, 'Subscriptions', '${db.subscriptions.where((s) => s.active).length} on', '/subscriptions'),
        ]),
        Section('Growth', children: [
          link(Icons.school_outlined, 'Study', week == null ? "Choose this week's topics" : '${week.topics.where((t) => t['d'] == true).length} of ${week.topics.length} topics finished', '/study'),
          link(Icons.menu_book_outlined, 'Reading and habits', db.habits.isEmpty ? 'Start with 2 pages a day' : '$habits of ${db.habits.length} done today', '/habits'),
          link(Icons.insights_outlined, 'Week in review', 'Tasks, spending, study and habits', '/review'),
        ]),
        Section('Yourself', children: [
          link(Icons.auto_stories_outlined, 'Diary', 'Gratitude, mood and journal, encrypted', '/diary'),
          link(Icons.people_outline, 'People', '${db.people.length} saved', '/people'),
          link(Icons.calendar_month_outlined, 'Calendar', 'Tasks, payments and dates', '/calendar'),
        ]),
      ]),
    );
  }
}
