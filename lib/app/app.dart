import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'router.dart';
import 'theme.dart';

class LifeOsApp extends ConsumerStatefulWidget {
  const LifeOsApp({super.key});
  @override
  ConsumerState<LifeOsApp> createState() => _LifeOsAppState();
}

class _LifeOsAppState extends ConsumerState<LifeOsApp> {
  @override
  void initState() {
    super.initState();
    // A tapped notification asks an already open app to show its record.
    Platform.onRoute((route) => ref.read(routerProvider).go(route));
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(storeProvider.select((s) => s.value?.profile['theme']));
    return MaterialApp.router(
      title: 'LifeOS',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (theme) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => _DataGate(child: child!),
    );
  }
}

/// Holds back every screen until the data has loaded, so screens can rely on it.
class _DataGate extends ConsumerWidget {
  const _DataGate({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storeProvider);
    if (store.isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (store.hasError) {
      return Scaffold(
        body: Center(
          child: Empty(Icons.cloud_off_outlined, 'LifeOS could not load your data', friendlyError(store.error!),
              action: 'Try again', onAction: () => ref.invalidate(storeProvider)),
        ),
      );
    }
    return child;
  }
}

/// Shown when the app was built without its Supabase settings.
class SetupNeededApp extends StatelessWidget {
  const SetupNeededApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: buildTheme(Brightness.light),
    home: const Scaffold(
      body: Center(
        child: Empty(Icons.settings_outlined, 'LifeOS is not connected yet',
            'Add your Supabase settings to env.json and run with --dart-define-from-file=env.json. See docs/SETUP.md.'),
      ),
    ),
  );
}
