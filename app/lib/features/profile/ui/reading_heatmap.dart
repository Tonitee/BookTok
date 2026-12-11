import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../../../core/ui/goal_colors.dart';
import '../domain/reading_stats.dart';
import '../profile_controller.dart';
import 'period_format.dart';

/// Mapa dos dias lidos no último ano, como o de contribuições do GitHub:
/// uma coluna por semana (domingo em cima), cor mais forte quanto mais perto
/// da meta do dia; meta batida = cor cheia. Toque num dia para ver o resumo.
class ReadingHeatmap extends StatefulWidget {
  const ReadingHeatmap({super.key});

  static const weeks = 53;
  static const cell = 13.0;
  static const gap = 3.0;

  @override
  State<ReadingHeatmap> createState() => _ReadingHeatmapState();
}

class _ReadingHeatmapState extends State<ReadingHeatmap> {
  DateTime? _selected;

  /// Nível de 0 (nada) a 4 (meta batida).
  static int level(ProfileController profile, DateTime day) {
    final stats = profile.stats;
    final read = stats.onDay(day);
    if (read <= Duration.zero && stats.pagesOnDay(day) == 0) return 0;
    final goal = profile.goal;
    if (goal.isSet ? stats.goalMetOn(day, goal) : read >= const Duration(minutes: 30)) return 4;
    final fraction = goal.time > Duration.zero
        ? goal.timeProgress(read)
        : goal.pages > 0
        ? goal.pagesProgress(stats.pagesOnDay(day))
        : read.inMinutes / 30;
    if (fraction >= 0.67) return 3;
    if (fraction >= 0.34) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final today = dayOf(profile.clock());
    final firstWeek = weekStartOf(today).subtract(const Duration(days: 7 * (ReadingHeatmap.weeks - 1)));
    DateTime dayAt(int week, int weekday) =>
        DateTime(firstWeek.year, firstWeek.month, firstWeek.day + week * 7 + weekday);

    final levels = [
      for (var w = 0; w < ReadingHeatmap.weeks; w++)
        [
          for (var d = 0; d < 7; d++)
            if (dayAt(w, d).isAfter(today)) -1 else level(profile, dayAt(w, d)),
        ],
    ];
    final yearAgo = DateTime(today.year - 1, today.month, today.day);
    final daysRead = profile.stats.readingDays.where((d) => d.isAfter(yearAgo)).length;
    final metDays = [
      for (final row in levels)
        for (final l in row)
          if (l == 4) l,
    ].length;

    final color = GoalColors.time(context);
    final palette = [
      scheme.onSurface.withValues(alpha: 0.07),
      color.withValues(alpha: 0.30),
      color.withValues(alpha: 0.52),
      color.withValues(alpha: 0.76),
      color,
    ];
    const step = ReadingHeatmap.cell + ReadingHeatmap.gap;
    final gridWidth = ReadingHeatmap.weeks * step - ReadingHeatmap.gap;
    const labelsHeight = 16.0;
    final selected = _selected;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  'Dias de leitura',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                ),
              ),
              Flexible(
                child: Text(
                  '$daysRead ${daysRead == 1 ? 'dia' : 'dias'} no último ano',
                  key: const Key('heatmap-count'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // Abre mostrando as semanas mais recentes (à direita).
            reverse: true,
            child: GestureDetector(
              key: const Key('reading-heatmap'),
              onTapDown: (details) {
                final p = details.localPosition - const Offset(0, labelsHeight);
                final w = (p.dx / step).floor();
                final d = (p.dy / step).floor();
                if (w < 0 || w >= ReadingHeatmap.weeks || d < 0 || d > 6 || levels[w][d] < 0) return;
                final day = dayAt(w, d);
                setState(() => _selected = selected == day ? null : day);
              },
              child: CustomPaint(
                size: Size(gridWidth, labelsHeight + 7 * step - ReadingHeatmap.gap),
                painter: _HeatmapPainter(
                  levels: levels,
                  palette: palette,
                  monthOf: (w) => dayAt(w, 0).month,
                  labelStyle: theme.textTheme.labelSmall!.copyWith(color: muted, fontSize: 10),
                  labelsHeight: labelsHeight,
                  selected: selected == null ? null : _cellOf(selected, firstWeek),
                  selectedColor: scheme.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  selected != null ? _describe(profile, selected, today) : '$metDays com a meta batida',
                  key: const Key('heatmap-detail'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: selected != null ? scheme.onSurface : muted),
                ),
              ),
              Text('Menos', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
              for (final c in palette)
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(left: 3),
                  decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2.5)),
                ),
              const SizedBox(width: 4),
              Text('Mais', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
            ],
          ),
        ],
      ),
    );
  }

  static (int, int) _cellOf(DateTime day, DateTime firstWeek) {
    final offset = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(firstWeek.year, firstWeek.month, firstWeek.day));
    return (offset.inDays ~/ 7, offset.inDays % 7);
  }

  static String _describe(ProfileController profile, DateTime day, DateTime today) {
    final stats = profile.stats;
    final read = stats.onDay(day);
    final pages = stats.pagesOnDay(day);
    final parts = [
      capitalize(formatDay(day, today)),
      if (read <= Duration.zero && pages == 0) 'sem leitura',
      if (read > Duration.zero) formatDuration(read, seconds: true),
      if (pages > 0) '$pages ${pages == 1 ? 'página' : 'páginas'}',
      if (profile.goal.isSet && stats.goalMetOn(day, profile.goal)) 'meta batida',
    ];
    return parts.join(' · ');
  }
}

class _HeatmapPainter extends CustomPainter {
  _HeatmapPainter({
    required this.levels,
    required this.palette,
    required this.monthOf,
    required this.labelStyle,
    required this.labelsHeight,
    required this.selected,
    required this.selectedColor,
  });

  final List<List<int>> levels;
  final List<Color> palette;
  final int Function(int week) monthOf;
  final TextStyle labelStyle;
  final double labelsHeight;
  final (int, int)? selected;
  final Color selectedColor;

  @override
  void paint(Canvas canvas, Size size) {
    const step = ReadingHeatmap.cell + ReadingHeatmap.gap;
    const radius = Radius.circular(3);
    final paint = Paint();
    var lastLabelEnd = -100.0;
    for (var w = 0; w < levels.length; w++) {
      // Nome do mês na primeira semana em que ele aparece.
      if (w == 0 || monthOf(w) != monthOf(w - 1)) {
        final x = w * step;
        if (x > lastLabelEnd + 4) {
          final tp = TextPainter(
            text: TextSpan(text: shortMonthName(monthOf(w)), style: labelStyle),
            textDirection: TextDirection.ltr,
          )..layout();
          if (x + tp.width <= size.width) {
            tp.paint(canvas, Offset(x, 0));
            lastLabelEnd = x + tp.width;
          }
        }
      }
      for (var d = 0; d < 7; d++) {
        final l = levels[w][d];
        if (l < 0) continue;
        final rect = Rect.fromLTWH(w * step, labelsHeight + d * step, ReadingHeatmap.cell, ReadingHeatmap.cell);
        paint
          ..color = palette[l]
          ..style = PaintingStyle.fill;
        canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
        if (selected == (w, d)) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect.inflate(1), radius),
            Paint()
              ..color = selectedColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      old.levels != levels || old.selected != selected || old.palette.first != palette.first;
}
