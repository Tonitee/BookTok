import 'package:material_ui/material_ui.dart';

/// Cores das duas metas diárias: tempo (lilás) e páginas (bege de papel velho).
abstract final class GoalColors {
  static Color time(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF9D8CFF) : const Color(0xFF6750A4);

  static Color pages(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFFE6D2A8) : const Color(0xFFC9A96E);
}
