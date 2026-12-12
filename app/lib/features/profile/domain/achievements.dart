import 'package:material_ui/material_ui.dart';

import '../../library/domain/book_format.dart';
import 'reading_stats.dart';
import '../../../app/app_info.dart';

/// Dados de que as conquistas precisam além das sessões.
class AchievementContext {
  const AchievementContext({
    required this.stats,
    required this.dailyGoal,
    required this.finishedBooks,
    required this.finishedComics,
  });

  final ReadingStats stats;
  final DailyGoal dailyGoal;
  final int finishedBooks;
  final int finishedComics;
}

/// Uma conquista: [progress] devolve o valor atual, comparado com [target].
class Achievement {
  const Achievement({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.target,
    required this.progress,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;
  final int target;
  final int Function(AchievementContext c) progress;
}

/// Estado de uma conquista para um usuário.
class AchievementStatus {
  const AchievementStatus(this.achievement, this.current);

  final Achievement achievement;
  final int current;

  bool get unlocked => current >= achievement.target;
  double get fraction => (current / achievement.target).clamp(0, 1).toDouble();
}

final achievements = <Achievement>[
  Achievement(
    id: 'first_session',
    title: 'Primeira página',
    description: 'Leia pela primeira vez no $appName.',
    icon: Icons.auto_stories,
    target: 1,
    progress: (c) => c.stats.sessions.isEmpty ? 0 : 1,
  ),
  Achievement(
    id: 'hours_1',
    title: 'Primeira hora',
    description: 'Some 1 hora de leitura.',
    icon: Icons.timer_outlined,
    target: 60,
    progress: (c) => c.stats.total.inMinutes,
  ),
  Achievement(
    id: 'hours_10',
    title: 'Leitor dedicado',
    description: 'Some 10 horas de leitura.',
    icon: Icons.schedule,
    target: 600,
    progress: (c) => c.stats.total.inMinutes,
  ),
  Achievement(
    id: 'hours_100',
    title: 'Rato de biblioteca',
    description: 'Some 100 horas de leitura.',
    icon: Icons.local_library,
    target: 6000,
    progress: (c) => c.stats.total.inMinutes,
  ),
  Achievement(
    id: 'marathon',
    title: 'Maratona',
    description: 'Leia 1 hora seguida.',
    icon: Icons.directions_run,
    target: 60,
    progress: (c) => c.stats.longestSession.inMinutes,
  ),
  Achievement(
    id: 'streak_3',
    title: 'Pegando o ritmo',
    description: 'Bata a meta 3 dias seguidos.',
    icon: Icons.whatshot,
    target: 3,
    progress: (c) => c.stats.longestStreak(c.dailyGoal),
  ),
  Achievement(
    id: 'streak_7',
    title: 'Semana inteira',
    description: 'Bata a meta 7 dias seguidos.',
    icon: Icons.whatshot,
    target: 7,
    progress: (c) => c.stats.longestStreak(c.dailyGoal),
  ),
  Achievement(
    id: 'streak_30',
    title: 'Hábito formado',
    description: 'Bata a meta 30 dias seguidos.',
    icon: Icons.whatshot,
    target: 30,
    progress: (c) => c.stats.longestStreak(c.dailyGoal),
  ),
  Achievement(
    id: 'goal_1',
    title: 'Meta batida',
    description: 'Cumpra a meta diária pela primeira vez.',
    icon: Icons.flag,
    target: 1,
    progress: (c) => c.stats.daysMeetingGoal(c.dailyGoal),
  ),
  Achievement(
    id: 'goal_10',
    title: 'Disciplina',
    description: 'Cumpra a meta diária em 10 dias.',
    icon: Icons.flag,
    target: 10,
    progress: (c) => c.stats.daysMeetingGoal(c.dailyGoal),
  ),
  Achievement(
    id: 'finish_book',
    title: 'Fim!',
    description: 'Termine um livro.',
    icon: Icons.book,
    target: 1,
    progress: (c) => c.finishedBooks,
  ),
  Achievement(
    id: 'finish_books_10',
    title: 'Estante cheia',
    description: 'Termine 10 livros.',
    icon: Icons.book,
    target: 10,
    progress: (c) => c.finishedBooks,
  ),
  Achievement(
    id: 'finish_comic',
    title: 'Última página',
    description: 'Termine um quadrinho.',
    icon: Icons.menu_book,
    target: 1,
    progress: (c) => c.finishedComics,
  ),
  Achievement(
    id: 'variety',
    title: 'De tudo um pouco',
    description: 'Leia livros e quadrinhos.',
    icon: Icons.collections_bookmark,
    target: 2,
    progress: (c) =>
        (c.stats.distinctItems(ContentKind.book) > 0 ? 1 : 0) + (c.stats.distinctItems(ContentKind.comic) > 0 ? 1 : 0),
  ),
  Achievement(
    id: 'night_owl',
    title: 'Coruja',
    description: 'Leia entre meia-noite e 5 da manhã.',
    icon: Icons.bedtime,
    target: 1,
    progress: (c) => c.stats.readDuringHours(0, 5) ? 1 : 0,
  ),
  Achievement(
    id: 'early_bird',
    title: 'Madrugador',
    description: 'Leia entre 5 e 7 da manhã.',
    icon: Icons.wb_sunny,
    target: 1,
    progress: (c) => c.stats.readDuringHours(5, 7) ? 1 : 0,
  ),
];

List<AchievementStatus> evaluateAchievements(AchievementContext context) => [
  for (final a in achievements) AchievementStatus(a, a.progress(context)),
];
