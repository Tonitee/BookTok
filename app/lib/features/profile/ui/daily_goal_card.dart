import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../domain/reading_stats.dart';
import '../profile_controller.dart';

/// Meta diária na tela inicial: anel de progresso, tempo de hoje e sequência.
class DailyGoalCard extends StatelessWidget {
  const DailyGoalCard({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final goal = profile.dailyGoal;
    final today = profile.today;
    final met = profile.goalMetToday;
    final streak = profile.streak;

    final String headline;
    final String detail;
    if (goal <= Duration.zero) {
      headline = 'Leitura de hoje';
      detail = today > Duration.zero ? formatDuration(today) : 'Nenhuma leitura ainda';
    } else if (met) {
      headline = 'Meta de hoje cumprida! 🎉';
      detail = '${formatDuration(today)} lidos (meta: ${formatDuration(goal)})';
    } else {
      final left = goal - today;
      headline = 'Meta de hoje';
      detail =
          '${formatDuration(today)} de ${formatDuration(goal)} · faltam ${formatDuration(left + const Duration(seconds: 59))}';
    }

    return Card(
      key: const Key('daily-goal-card'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: met ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 44,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: goal <= Duration.zero ? 0 : profile.goalProgress,
                      strokeWidth: 5,
                      backgroundColor: scheme.surfaceContainerHighest,
                    ),
                    Icon(met ? Icons.check : Icons.menu_book, size: 20, color: scheme.primary),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(headline, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(detail, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (streak > 0) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Dias seguidos lendo',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.whatshot, color: Colors.deepOrange, size: 20),
                      Text('$streak', style: theme.textTheme.titleMedium),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
