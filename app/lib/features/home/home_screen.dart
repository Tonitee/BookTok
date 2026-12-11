import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../library/domain/library_item.dart';
import '../library/library_controller.dart';
import '../library/ui/book_cover.dart';
import '../library/ui/item_details_sheet.dart';
import '../profile/domain/reading_stats.dart';
import '../profile/profile_controller.dart';
import '../reader/reader_launcher.dart';
import '../settings/settings_screen.dart';

/// Tela de início: a semana com a meta diária de cada dia em cima e, mais
/// abaixo, o carrossel do que foi lido na semana (mais recente primeiro).
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onOpenLibrary});

  /// Vai para a aba da biblioteca (quando ainda não há leitura na semana).
  final VoidCallback? onOpenLibrary;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController?>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Início'),
        actions: [
          IconButton(
            tooltip: 'Configurações',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: profile == null || profile.loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.only(top: 8, bottom: 96 + MediaQuery.paddingOf(context).bottom),
              children: [
                const WeekGoalCard(),
                const SizedBox(height: 28),
                WeekReadsCarousel(onOpenLibrary: onOpenLibrary),
              ],
            ),
    );
  }
}

const _weekdayLetters = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];
const _weekdayNames = ['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado'];

/// Os 7 dias da semana (domingo a sábado), cada um com um anel do progresso
/// da meta diária. Tocar num dia mostra o tempo lido nele.
class WeekGoalCard extends StatefulWidget {
  const WeekGoalCard({super.key});

  @override
  State<WeekGoalCard> createState() => _WeekGoalCardState();
}

class _WeekGoalCardState extends State<WeekGoalCard> {
  /// Índice do dia escolhido (0 = domingo); null = hoje.
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = profile.clock();
    final start = profile.weekStart;
    final todayIndex = dayOf(now).difference(start).inDays.clamp(0, 6);
    final selected = _selected ?? todayIndex;
    final days = [for (var d = 0; d < 7; d++) DateTime(start.year, start.month, start.day + d)];
    final weekTotal = profile.stats.daysOfWeek(start).fold(Duration.zero, (a, b) => a + b);
    final streak = profile.streak;

    return Card(
      key: const Key('week-goal-card'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Esta semana', style: theme.textTheme.titleMedium),
                      Text(
                        weekTotal > Duration.zero ? '${formatDuration(weekTotal)} de leitura' : 'Nenhuma leitura ainda',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (streak > 0)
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
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: _DayRing(
                      key: Key('week-day-$i'),
                      letter: _weekdayLetters[i],
                      day: days[i].day,
                      progress: profile.goalProgressOn(days[i]),
                      isToday: i == todayIndex,
                      isFuture: i > todayIndex,
                      selected: i == selected,
                      onTap: i > todayIndex ? null : () => setState(() => _selected = i),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _DayDetail(
              label: selected == todayIndex ? 'Hoje' : _weekdayNames[selected],
              read: profile.stats.onDay(days[selected]),
              goal: profile.dailyGoal,
              isToday: selected == todayIndex,
            ),
          ],
        ),
      ),
    );
  }
}

class _DayRing extends StatelessWidget {
  const _DayRing({
    super.key,
    required this.letter,
    required this.day,
    required this.progress,
    required this.isToday,
    required this.isFuture,
    required this.selected,
    required this.onTap,
  });

  final String letter;
  final int day;
  final double progress;
  final bool isToday;
  final bool isFuture;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final met = progress >= 1;
    final labelColor = isToday ? scheme.primary : (isFuture ? scheme.outline : scheme.onSurfaceVariant);

    return Semantics(
      button: onTap != null,
      selected: selected,
      label: '$letter $day, ${(progress * 100).round()}% da meta',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Text(
                letter,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: labelColor,
                  fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox.square(
                dimension: 38,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Dia escolhido ganha um halo por fora do anel.
                    if (selected)
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.primary.withValues(alpha: 0.35), width: 2),
                        ),
                      ),
                    if (met)
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
                      )
                    else
                      SizedBox.square(
                        dimension: 30,
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 3.5,
                          strokeCap: StrokeCap.round,
                          backgroundColor: isFuture
                              ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
                              : scheme.surfaceContainerHighest,
                        ),
                      ),
                    Text(
                      '$day',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: met ? scheme.onPrimary : (isFuture ? scheme.outline : scheme.onSurface),
                        fontWeight: isToday || met ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayDetail extends StatelessWidget {
  const _DayDetail({required this.label, required this.read, required this.goal, required this.isToday});

  final String label;
  final Duration read;
  final Duration goal;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String text;
    if (goal <= Duration.zero) {
      text = read > Duration.zero ? '$label: ${formatDuration(read)} lidos' : '$label: nenhuma leitura';
    } else if (read >= goal) {
      text = '$label: meta cumprida! ${formatDuration(read)} de ${formatDuration(goal)} 🎉';
    } else if (isToday) {
      final left = goal - read + const Duration(seconds: 59);
      text = '$label: ${formatDuration(read)} de ${formatDuration(goal)} · faltam ${formatDuration(left)}';
    } else {
      text = '$label: ${formatDuration(read)} de ${formatDuration(goal)}';
    }
    return Text(text, key: const Key('week-day-detail'), style: theme.textTheme.bodyMedium);
  }
}

/// Carrossel do que foi lido nesta semana, do mais recente para o mais antigo.
class WeekReadsCarousel extends StatelessWidget {
  const WeekReadsCarousel({super.key, this.onOpenLibrary});

  final VoidCallback? onOpenLibrary;

  static const coverWidth = 124.0;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final library = context.watch<LibraryController>();
    final theme = Theme.of(context);
    final byId = {for (final item in library.items) item.id: item};
    // Itens removidos da biblioteca não podem ser abertos, então ficam de fora.
    final reads = [
      for (final r in profile.readThisWeek)
        if (byId[r.itemId] case final item?) (item: item, read: r),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text('Lidos nesta semana', style: theme.textTheme.titleMedium),
        ),
        const SizedBox(height: 12),
        if (reads.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Os livros e quadrinhos que você ler esta semana aparecem aqui.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (onOpenLibrary != null) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: onOpenLibrary,
                    icon: const Icon(Icons.local_library_outlined),
                    label: const Text('Abrir a biblioteca'),
                  ),
                ],
              ],
            ),
          )
        else
          SizedBox(
            height: coverWidth * 1.5 + 92,
            child: ListView.separated(
              key: const Key('week-reads'),
              scrollDirection: Axis.horizontal,
              // Espaço extra embaixo/à direita para a sombra das capas não ser cortada.
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              clipBehavior: Clip.none,
              itemCount: reads.length,
              separatorBuilder: (_, _) => const SizedBox(width: 20),
              itemBuilder: (context, i) =>
                  _WeekReadCard(item: reads[i].item, read: reads[i].read, cover: library, now: profile.clock()),
            ),
          ),
      ],
    );
  }
}

class _WeekReadCard extends StatelessWidget {
  const _WeekReadCard({required this.item, required this.read, required this.cover, required this.now});

  final LibraryItem item;
  final ItemReadingTime read;
  final LibraryController cover;
  final DateTime now;

  String get _when {
    final diff = dayOf(now).difference(dayOf(read.lastRead)).inDays;
    return switch (diff) {
      0 => 'hoje',
      1 => 'ontem',
      _ => _weekdayNames[read.lastRead.weekday % 7].toLowerCase(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = item.progress?.fraction;
    const width = WeekReadsCarousel.coverWidth;
    return SizedBox(
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openReader(context, item),
        onLongPress: () => showItemDetails(context, item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: width,
              height: width * 1.5,
              child: BookCover(item: item, cover: cover.coverFor(item)),
            ),
            const SizedBox(height: 12),
            SizedBox(height: 5, child: progress != null && progress > 0 ? FloatingProgressBar(value: progress) : null),
            const SizedBox(height: 8),
            Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            Text(
              '${formatDuration(read.time)} · $_when',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
