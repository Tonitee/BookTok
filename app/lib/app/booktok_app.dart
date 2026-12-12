import 'package:material_ui/material_ui.dart';

import 'home_shell.dart';
import 'app_info.dart';

/// Fundo neutro do app (sem tingir com a cor do tema), igual em todas as telas.
const neutralDark = Color(0xFF0E0E10);
const neutralLight = Color(0xFFF4F3F6);

ThemeData _theme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: BookTokApp._seed, brightness: brightness).copyWith(
    surface: dark ? neutralDark : neutralLight,
    // Cartões e campos: um tom acima do fundo, ainda neutro.
    surfaceContainerLowest: dark ? const Color(0xFF141416) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF18181B) : const Color(0xFFFBFAFC),
    surfaceContainer: dark ? const Color(0xFF1B1B1E) : Colors.white,
    surfaceContainerHigh: dark ? const Color(0xFF1F1F23) : const Color(0xFFE9E7EE),
    surfaceContainerHighest: dark ? const Color(0xFF26262B) : const Color(0xFFE2E0E8),
  );
  return ThemeData(colorScheme: scheme, useMaterial3: true, scaffoldBackgroundColor: scheme.surface);
}

class BookTokApp extends StatelessWidget {
  const BookTokApp({super.key});

  static const _seed = Color(0xFF6D4C9F);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: const HomeShell(),
    );
  }
}
