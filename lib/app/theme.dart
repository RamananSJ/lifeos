import 'package:material_ui/material_ui.dart';

const _seed = Color(0xFF2F5D62);
const categoryColors = [
  Color(0xFF2F7F86), Color(0xFFB4632F), Color(0xFF5B6BB5), Color(0xFF7D7A2B),
  Color(0xFFA34F73), Color(0xFF3E8A57), Color(0xFF8059A8), Color(0xFF66737D),
];
Color categoryColor(int i) => categoryColors[i % categoryColors.length];

/// Colours with a fixed meaning. They always appear beside a label or icon.
extension Meaning on ColorScheme {
  bool get _dark => brightness == Brightness.dark;
  Color get due => _dark ? const Color(0xFFE9B872) : const Color(0xFF93590B);
  Color get good => _dark ? const Color(0xFF8CCB9B) : const Color(0xFF2B7144);
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness).copyWith(
    surface: dark ? const Color(0xFF121617) : const Color(0xFFF7F8FA),
  );
  final card = dark ? const Color(0xFF1B2122) : Colors.white;
  final line = scheme.outlineVariant.withValues(alpha: dark ? 0.4 : 0.6);
  final base = ThemeData(colorScheme: scheme, brightness: brightness);
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.3),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(backgroundColor: scheme.surface, scrolledUnderElevation: 0, centerTitle: false),
    cardTheme: CardThemeData(
      color: card, elevation: 0, margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: line)),
    ),
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: card,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: line)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
