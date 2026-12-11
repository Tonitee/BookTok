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
          // Sem rolagem: a semana em cima e o carrossel ocupa o que sobra até o menu.
          : Padding(
              padding: EdgeInsets.only(top: 8, bottom: MediaQuery.paddingOf(context).bottom + 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const WeekGoalCard(),
                  const SizedBox(height: 20),
                  Expanded(child: WeekReadsCarousel(onOpenLibrary: onOpenLibrary)),
                ],
              ),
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
          Expanded(
            child: _CoverFlow(key: const Key('week-reads'), reads: reads, library: library, now: profile.clock()),
          ),
      ],
    );
  }
}

typedef _WeekRead = ({LibraryItem item, ItemReadingTime read});

/// Carrossel de capas: a atual grande no centro e as próximas encolhendo em
/// perspectiva atrás dela, com pontinhos e o título da atual embaixo.
class _CoverFlow extends StatefulWidget {
  const _CoverFlow({super.key, required this.reads, required this.library, required this.now});

  final List<_WeekRead> reads;
  final LibraryController library;
  final DateTime now;

  @override
  State<_CoverFlow> createState() => _CoverFlowState();
}

class _CoverFlowState extends State<_CoverFlow> {
  final _controller = PageController(viewportFraction: 0.5);
  int _current = 0;

  @override
  void didUpdateWidget(_CoverFlow old) {
    super.didUpdateWidget(old);
    // A ordem muda quando se lê outro item: volta para o mais recente.
    if (old.reads.isNotEmpty &&
        widget.reads.isNotEmpty &&
        old.reads.first.item.id != widget.reads.first.item.id &&
        _controller.hasClients) {
      _controller.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _page {
    if (_controller.hasClients && _controller.position.haveDimensions) return _controller.page ?? 0;
    return _current.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final reads = widget.reads;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = reads[_current.clamp(0, reads.length - 1)];

    return LayoutBuilder(
      builder: (context, outer) {
        // Capas + pontinhos + texto ficam juntos, centralizados na altura que sobra.
        final flowHeight = (outer.maxWidth * 0.75 + 28).clamp(0.0, (outer.maxHeight - 96).clamp(0.0, double.infinity));
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: flowHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  // A capa cresce até caber na altura que sobrou na tela.
                  final coverH = (width * 0.5 * 1.5).clamp(0.0, constraints.maxHeight - 28);
                  final coverW = coverH / 1.5;
                  final baseLeft = (width - coverW) / 2 - coverW * 0.12;
                  return SizedBox(
                    height: constraints.maxHeight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => _tap(d.localPosition, baseLeft, coverW, coverH, open: true),
                      onLongPressStart: (d) => _tap(d.localPosition, baseLeft, coverW, coverH, open: false),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          AnimatedBuilder(
                            animation: _controller,
                            builder: (context, _) {
                              final page = _page;
                              // Desenha das mais distantes para a mais próxima, que fica por cima.
                              final order = [for (var i = 0; i < reads.length; i++) i]
                                ..removeWhere((i) => (i - page) < -1 || (i - page) > 3.5)
                                ..sort((a, b) => (b - page).abs().compareTo((a - page).abs()));
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  for (final i in order) _positioned(i - page, reads[i], baseLeft, coverW, coverH),
                                ],
                              );
                            },
                          ),
                          // Só para o gesto de arrastar e o encaixe em cada capa.
                          Positioned.fill(
                            child: PageView.builder(
                              controller: _controller,
                              itemCount: reads.length,
                              onPageChanged: (i) => setState(() => _current = i),
                              itemBuilder: (_, _) => const SizedBox.expand(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (reads.length > 1) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < reads.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _current ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.3),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                children: [
                  Text(
                    current.item.title,
                    key: const Key('week-reads-title'),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatDuration(current.read.time)} esta semana · ${_when(current.read.lastRead)}',
                    key: const Key('week-reads-detail'),
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (current.item.progress?.fraction case final p? when p > 0) ...[
                    const SizedBox(height: 10),
                    SizedBox(width: 140, height: 5, child: FloatingProgressBar(value: p)),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Posição de uma capa a [d] páginas da atual (negativo = já passou).
  ({double left, double scale, double angle, double opacity}) _layout(double d, double baseLeft, double coverW) {
    if (d <= 0) {
      // Sai pela esquerda, sumindo.
      return (left: baseLeft + d * coverW * 1.1, scale: 1, angle: 0, opacity: (1 + d).clamp(0.0, 1.0));
    }
    final near = d.clamp(0.0, 1.0);
    // A borda de fora (direita) fica à mostra; a de dentro some atrás da capa da frente.
    final right = baseLeft + coverW * (1 + 0.42 * near + 0.28 * (d - near));
    final left = right - coverW;
    final scale = (1 - 0.07 * d).clamp(0.75, 1.0);
    final opacity = (3.5 - d).clamp(0.0, 1.0);
    return (left: left, scale: scale, angle: 0.75 * near, opacity: opacity);
  }

  Widget _positioned(double d, _WeekRead r, double baseLeft, double coverW, double coverH) {
    final l = _layout(d, baseLeft, coverW);
    return Positioned(
      left: l.left,
      top: 8 + coverH * (1 - l.scale) / 2,
      width: coverW,
      height: coverH,
      child: Opacity(
        opacity: l.opacity,
        child: Transform(
          alignment: Alignment.centerRight,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(l.angle)
            ..scaleByDouble(l.scale, l.scale, 1, 1),
          child: BookCover(item: r.item, cover: widget.library.coverFor(r.item)),
        ),
      ),
    );
  }

  /// Toque na capa atual abre o leitor; numa das próximas, traz ela para o centro.
  void _tap(Offset pos, double baseLeft, double coverW, double coverH, {required bool open}) {
    final page = _page;
    final candidates = [for (var i = 0; i < widget.reads.length; i++) i]
      ..sort((a, b) => (a - page).abs().compareTo((b - page).abs()));
    for (final i in candidates) {
      final l = _layout(i - page, baseLeft, coverW);
      if (l.opacity <= 0) continue;
      final w = coverW * l.scale * (i - page > 0 ? 0.6 : 1);
      final rect = Rect.fromLTWH(l.left + coverW - w, 8, w, coverH);
      if (!rect.contains(pos)) continue;
      if (i == _current) {
        final item = widget.reads[i].item;
        open ? openReader(context, item) : showItemDetails(context, item);
      } else {
        _controller.animateToPage(i, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      }
      return;
    }
  }

  String _when(DateTime lastRead) {
    final diff = dayOf(widget.now).difference(dayOf(lastRead)).inDays;
    return switch (diff) {
      0 => 'lido hoje',
      1 => 'lido ontem',
      _ => 'lido ${_weekdayNames[lastRead.weekday % 7].toLowerCase()}',
    };
  }
}
