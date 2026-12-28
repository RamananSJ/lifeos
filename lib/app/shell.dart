import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/store.dart';
import '../features/capture.dart';
import '../shared/widgets.dart';

const _tabs = [
  (Icons.wb_sunny_outlined, Icons.wb_sunny, 'Today'),
  (Icons.check_circle_outline, Icons.check_circle, 'Tasks'),
  (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Money'),
  (Icons.sticky_note_2_outlined, Icons.sticky_note_2, 'Notes'),
  (Icons.spa_outlined, Icons.spa, 'Life'),
];

/// Bottom tabs on phones, a side rail on wide screens, and quick capture on both.
class AppShell extends StatelessWidget {
  const AppShell(this.shell, {super.key});
  final StatefulNavigationShell shell;

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 760) {
      return Scaffold(
        body: shell,
        floatingActionButton: FloatingActionButton(
          onPressed: () => showCapture(context), tooltip: 'Quick add', child: const Icon(Icons.add),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex, onDestinationSelected: _go,
          destinations: [
            for (final (icon, selected, label) in _tabs)
              NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
          ],
        ),
      );
    }
    final wide = width >= 1080;
    return Scaffold(
      body: Row(children: [
        NavigationRail(
          extended: wide, minExtendedWidth: 208,
          labelType: wide ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          selectedIndex: shell.currentIndex, onDestinationSelected: _go,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: wide
                ? FloatingActionButton.extended(
                    elevation: 0, onPressed: () => showCapture(context), icon: const Icon(Icons.add), label: const Text('Quick add'))
                : FloatingActionButton(
                    elevation: 0, onPressed: () => showCapture(context), tooltip: 'Quick add', child: const Icon(Icons.add)),
          ),
          destinations: [
            for (final (icon, selected, label) in _tabs)
              NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
          ],
        ),
        const VerticalDivider(),
        Expanded(child: shell),
      ]),
    );
  }
}

/// Search, inbox and the menu, shared by every tab.
List<Widget> commonActions(BuildContext context, WidgetRef ref) {
  final inbox = ref.watch(dbProvider.select((d) => d.inbox.length));
  return [
    IconButton(icon: const Icon(Icons.search), tooltip: 'Search', onPressed: () => context.push('/search')),
    IconButton(icon: const Icon(Icons.calendar_month_outlined), tooltip: 'Calendar', onPressed: () => context.push('/calendar')),
    IconButton(
      tooltip: 'Inbox', onPressed: () => context.push('/inbox'),
      icon: Badge(isLabelVisible: inbox > 0, label: Text('$inbox'), child: const Icon(Icons.inbox_outlined)),
    ),
    PopupMenuButton<String>(
      tooltip: 'More', onSelected: (path) => context.push(path),
      itemBuilder: (_) => const [
        PopupMenuItem(value: '/people', child: Text('People')),
        PopupMenuItem(value: '/trash', child: Text('Trash')),
        PopupMenuItem(value: '/settings', child: Text('Settings')),
      ],
    ),
    const SizedBox(width: 4),
  ];
}

class NotFound extends StatelessWidget {
  const NotFound({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: Empty(Icons.search_off, 'This item is not here', 'It may have been deleted. Items in the trash can be restored for 30 days.',
          action: 'Go to Today', onAction: () => context.go('/today')),
    ),
  );
}
