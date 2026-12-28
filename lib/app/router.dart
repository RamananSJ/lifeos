import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/models.dart';
import '../core/store.dart';
import '../features/auth.dart';
import '../features/budget.dart';
import '../features/calendar.dart';
import '../features/capture.dart';
import '../features/diary.dart';
import '../features/growth.dart';
import '../features/life.dart';
import '../features/meals.dart';
import '../features/money.dart';
import '../features/notes.dart';
import '../features/open_action.dart';
import '../features/outings.dart';
import '../features/people.dart';
import '../features/search.dart';
import '../features/settings.dart';
import '../features/subscriptions.dart';
import '../features/tasks.dart';
import '../features/today.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final changes = ValueNotifier(0);
  var recovering = false;
  ref.listen(authProvider, (_, next) {
    if (next.value?.event == AuthChangeEvent.passwordRecovery) recovering = true;
    if (next.value?.event == AuthChangeEvent.userUpdated) recovering = false;
    changes.value++;
  });

  GoRoute page(String path, Widget Function(GoRouterState) build) =>
      GoRoute(path: path, builder: (_, s) => KeyedSubtree(key: ValueKey(s.uri.toString()), child: build(s)));
  // The path gives the record id, or "new"; `extra` holds starting values.
  GoRoute editor(Kind kind, Widget Function(String? id, Json start) build) => page('/${kind.name}/:id', (s) {
    final id = s.pathParameters['id']!;
    return build(id == 'new' ? null : id, s.extra is Map ? Map<String, dynamic>.from(s.extra as Map) : {});
  });
  StatefulShellBranch tab(String path, Widget child) =>
      StatefulShellBranch(routes: [GoRoute(path: path, builder: (_, _) => child)]);

  final router = GoRouter(
    initialLocation: '/today',
    refreshListenable: changes,
    redirect: (_, s) {
      final signedIn = ref.read(userIdProvider) != null;
      if (recovering) return '/new-password';
      if (!signedIn) return s.matchedLocation == '/login' ? null : '/login?next=${Uri.encodeComponent(s.uri.toString())}';
      if (s.matchedLocation == '/login') {
        final next = s.uri.queryParameters['next'] ?? '/today';
        return next.startsWith('/') && !next.startsWith('/login') ? next : '/today';
      }
      return s.matchedLocation == '/new-password' || s.matchedLocation == '/' ? '/today' : null;
    },
    errorBuilder: (_, _) => const NotFound(),
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/new-password', builder: (_, _) => const NewPasswordPage()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(shell),
        branches: [
          tab('/today', const TodayPage()),
          tab('/tasks', const TasksPage()),
          tab('/money', const MoneyPage()),
          tab('/notes', const NotesPage()),
          tab('/life', const LifePage()),
        ],
      ),
      editor(Kind.task, (id, start) => TaskEditor(id: id, start: start)),
      editor(Kind.commitment, (id, start) => CommitmentEditor(id: id, start: start)),
      editor(Kind.payment, (id, start) => ExpenseEditor(id: id, start: start)),
      editor(Kind.note, (id, start) => NoteEditor(id: id, start: start)),
      editor(Kind.date, (id, start) => DateEditor(id: id, start: start)),
      editor(Kind.outing, (id, start) => OutingEditor(id: id, start: start)),
      page('/calendar', (_) => const CalendarPage()),
      page('/plan', (_) => const BudgetPage()),
      page('/subscriptions', (_) => const SubscriptionsPage()),
      page('/outings', (_) => const OutingsPage()),
      page('/meals', (_) => const MealsPage()),
      page('/study', (_) => const StudyPage()),
      page('/habits', (_) => const HabitsPage()),
      page('/review', (_) => const ReviewPage()),
      page('/diary', (s) => DiaryPage(section: s.uri.queryParameters['section'] ?? 'gratitude')),
      page('/person/:id', (s) => PersonPage(s.pathParameters['id']!)),
      page('/people', (_) => const PeoplePage()),
      page('/inbox', (_) => const InboxPage()),
      page('/search', (_) => const SearchPage()),
      page('/settings', (_) => const SettingsPage()),
      page('/settings/categories', (_) => const CategoriesPage()),
      page('/settings/reminders', (_) => const RemindersPage()),
      page('/settings/data', (_) => const DataPage()),
      page('/trash', (_) => const TrashPage()),
      page('/open/:kind/:id', (s) => OpenAction(
        kind: Kind.values.asNameMap()[s.pathParameters['kind']], id: s.pathParameters['id']!,
        action: s.uri.queryParameters['action'] ?? 'view',
      )),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
