import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/ui/cover_anchor.dart';
import '../../core/ui/goal_colors.dart';
import '../../core/ui/goal_rings.dart';
import '../library/domain/library_item.dart';
import '../library/library_controller.dart';
import '../library/ui/book_cover.dart';
import '../library/ui/item_details_sheet.dart';
import '../profile/domain/reading_stats.dart';
import '../profile/profile_controller.dart';
import '../reader/reader_launcher.dart';

/// Fundo neutro do Início (sem tingir com a cor do tema).
Color homeBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0E0E10) : const Color(0xFFF4F3F6);

/// Tela de início: a semana com a ofensiva e as duas metas diárias (tempo e
/// páginas) em cima e, embaixo, o carrossel do que foi lido na semana.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onOpenLibrary});

  /// Vai para a aba da biblioteca (quando ainda não há leitura na semana).
  final VoidCallback? onOpenLibrary;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController?>();
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: homeBackground(context),
      body: SafeArea(
        bottom: false,
        child: profile == null || profile.loading
            ? const Center(child: CircularProgressIndicator())
            // Sem rolagem: a semana em cima e o carrossel ocupa o que sobra até o menu.
            : Padding(
                padding: EdgeInsets.only(top: 20, bottom: MediaQuery.paddingOf(context).bottom + 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      child: Text(
                        'Início',
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontFamily: 'NotoSerif',
                          fontWeight: FontWeight.w700,
                          fontSize: 34,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const WeekGoalCard(),
                    Expanded(child: WeekReadsCarousel(onOpenLibrary: onOpenLibrary)),
                  ],
                ),
              ),
      ),
    );
  }
}

const _weekdayLetters = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];
const _weekdayNames = ['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado'];

/// Os 7 dias da semana (domingo a sábado), cada um com dois anéis: o de fora
/// é a meta de tempo e o de dentro a de páginas. Em cima, a ofensiva; embaixo,
/// quanto já foi lido no dia escolhido (hoje, ou o dia tocado).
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
    final streak = profile.streak;
    final muted = scheme.onSurfaceVariant;

    return Column(
      key: const Key('week-goal-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(
            children: [
              Expanded(
                child: Text('Esta semana', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              Tooltip(
                message: 'Dias seguidos batendo a meta de tempo e de páginas',
                child: Row(
                  key: const Key('week-streak'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.local_fire_department, size: 18, color: streak > 0 ? Colors.deepOrange : muted),
                    const SizedBox(width: 4),
                    Text('$streak', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      streak == 1 ? ' dia de ofensiva' : ' dias de ofensiva',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: _DayRing(
                    key: Key('week-day-$i'),
                    letter: _weekdayLetters[i],
                    day: days[i].day,
                    timeProgress: profile.goalProgressOn(days[i]),
                    pagesProgress: profile.pagesProgressOn(days[i]),
                    showPages: profile.dailyGoalPages > 0,
                    isToday: i == todayIndex,
                    isFuture: i > todayIndex,
                    selected: i == selected,
                    onTap: i > todayIndex ? null : () => setState(() => _selected = i == todayIndex ? null : i),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _DayGoals(
          key: const Key('week-day-detail'),
          label: selected == todayIndex ? null : _weekdayNames[selected],
          read: profile.stats.onDay(days[selected]),
          pages: profile.stats.pagesOnDay(days[selected]),
          goal: profile.goal,
        ),
      ],
    );
  }
}

class _DayRing extends StatelessWidget {
  const _DayRing({
    super.key,
    required this.letter,
    required this.day,
    required this.timeProgress,
    required this.pagesProgress,
    required this.showPages,
    required this.isToday,
    required this.isFuture,
    required this.selected,
    required this.onTap,
  });

  final String letter;
  final int day;
  final double timeProgress;
  final double pagesProgress;
  final bool showPages;
  final bool isToday;
  final bool isFuture;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final size = isToday ? 52.0 : 44.0;
    final strong = selected || isToday;
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: '$letter $day, ${(timeProgress * 100).round()}% do tempo, ${(pagesProgress * 100).round()}% das páginas',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            SizedBox(
              height: 52,
              child: Center(
                child: SizedBox.square(
                  dimension: size,
                  child: CustomPaint(
                    painter: isFuture
                        ? null
                        : GoalRingsPainter(
                            time: timeProgress,
                            pages: showPages ? pagesProgress : null,
                            timeColor: GoalColors.time(context),
                            pagesColor: GoalColors.pages(context),
                            track: scheme.onSurface.withValues(alpha: 0.10),
                            stroke: isToday ? 4 : 3.2,
                          ),
                    child: Center(
                      child: Text(
                        '$day',
                        style: TextStyle(
                          fontFamily: 'NotoSerif',
                          fontSize: isToday ? 17 : 14,
                          fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
                          color: isFuture ? scheme.outline : scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              letter,
              style: theme.textTheme.labelMedium?.copyWith(
                color: strong ? scheme.onSurface : scheme.onSurfaceVariant,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            // Pontinho embaixo do dia escolhido (quando não é hoje).
            AnimatedOpacity(
              duration: const Duration(milliseconds: 150),
              opacity: selected && !isToday ? 1 : 0,
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "● 24/30 min   ● 10/25 páginas" do dia escolhido.
class _DayGoals extends StatelessWidget {
  const _DayGoals({super.key, required this.label, required this.read, required this.pages, required this.goal});

  /// Nome do dia, quando não é hoje.
  final String? label;
  final Duration read;
  final int pages;
  final DailyGoal goal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final big = TextStyle(fontFamily: 'NotoSerif', fontSize: 24, color: theme.colorScheme.onSurface);
    final small = theme.textTheme.bodyLarge?.copyWith(color: muted);

    Widget part(Color color, String value, String rest) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
        const SizedBox(width: 6),
        Text.rich(TextSpan(children: [TextSpan(text: value, style: big), TextSpan(text: rest, style: small)])),
      ],
    );

    final minutes = read.inMinutes;
    return Column(
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(label!, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 28,
          runSpacing: 4,
          children: [
            part(
              GoalColors.time(context),
              '$minutes',
              goal.time > Duration.zero ? '/${goal.time.inMinutes} min' : ' min',
            ),
            part(
              GoalColors.pages(context),
              '$pages',
              goal.pages > 0 ? '/${goal.pages} páginas' : (pages == 1 ? ' página' : ' páginas'),
            ),
          ],
        ),
      ],
    );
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
        const SizedBox(height: 24),
        if (reads.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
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

/// Carrossel de capas: a atual grande no centro e as outras encolhendo em
/// perspectiva atrás dela, dos dois lados, com pontinhos e o título da atual embaixo.
class _CoverFlow extends StatefulWidget {
  const _CoverFlow({super.key, required this.reads, required this.library, required this.now});

  final List<_WeekRead> reads;
  final LibraryController library;
  final DateTime now;

  @override
  State<_CoverFlow> createState() => _CoverFlowState();
}

class _CoverFlowState extends State<_CoverFlow> with WidgetsBindingObserver {
  final _controller = PageController(viewportFraction: 0.5);

  /// Área das capas, para achar na tela onde está a capa tocada.
  final _flowKey = GlobalKey();
  int _current = 0;
  bool _ticking = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A aba volta a ficar visível: se o carrossel parou no meio do caminho
    // (a animação foi pausada com a aba escondida), encaixa numa capa.
    final ticking = TickerMode.valuesOf(context).enabled;
    if (ticking && !_ticking) _settleSoon();
    _ticking = ticking;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _settleSoon();
  }

  @override
  void didUpdateWidget(_CoverFlow old) {
    super.didUpdateWidget(old);
    // A ordem muda quando se lê outro item: volta para o mais recente.
    if (old.reads.isNotEmpty &&
        widget.reads.isNotEmpty &&
        old.reads.first.item.id != widget.reads.first.item.id &&
        _controller.hasClients) {
      _current = 0;
      _controller.jumpToPage(0);
    }
    _settleSoon();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  double get _page {
    if (_controller.hasClients && _controller.position.haveDimensions) return _controller.page ?? 0;
    return _current.toDouble();
  }

  /// A capa em foco: a que está mais perto do centro agora. O título, os
  /// pontinhos e o toque usam a mesma posição que desenha as capas, então
  /// nunca discordam de qual capa está reta no meio.
  int get _focus => widget.reads.isEmpty ? 0 : _page.round().clamp(0, widget.reads.length - 1);

  /// Se o carrossel ficou parado entre duas capas (sem ninguém arrastando nem
  /// animando), leva até a capa mais perto, para nunca ficar uma capa torta no
  /// meio ou uma reta fora do lugar.
  void _settleSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      if (!position.haveDimensions || position.isScrollingNotifier.value) return;
      final page = _controller.page ?? 0;
      final target = page.round().clamp(0, (widget.reads.length - 1).clamp(0, 1 << 30));
      if ((page - target).abs() < 0.001) return;
      _controller.animateToPage(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
    });
  }

  @override
  Widget build(BuildContext context) {
    final reads = widget.reads;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => _build(context, reads, theme, scheme, reads[_focus]),
    );
  }

  Widget _build(BuildContext context, List<_WeekRead> reads, ThemeData theme, ColorScheme scheme, _WeekRead current) {
    final focus = _focus;
    return LayoutBuilder(
      builder: (context, outer) {
        // Capas + pontinhos + texto ficam juntos, centralizados na altura que sobra.
        final flowHeight = (outer.maxWidth * 0.62 + 28).clamp(0.0, (outer.maxHeight - 96).clamp(0.0, double.infinity));
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: flowHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  // A capa cresce até caber na altura que sobrou na tela.
                  final coverH = (width * 0.4 * 1.5).clamp(0.0, constraints.maxHeight - 28);
                  final coverW = coverH / 1.5;
                  // A capa atual fica no centro; as outras se empilham dos dois lados.
                  final baseLeft = (width - coverW) / 2;
                  return SizedBox(
                    key: _flowKey,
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
                                ..removeWhere((i) => (i - page).abs() > 3.5)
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
                              onPageChanged: (i) => _current = i,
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
                        color: i == focus ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.28),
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
                    style: theme.textTheme.titleLarge?.copyWith(fontFamily: 'NotoSerif', fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${((current.item.progress?.fraction ?? 0) * 100).round()}%',
                    key: const Key('week-reads-detail'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Posição de uma capa a [d] páginas da atual: a atual no centro, as
  /// próximas à direita e as anteriores à esquerda, espelhadas. A borda de fora
  /// fica à mostra e a de dentro some atrás da capa da frente.
  ({double left, double scale, double angle, double opacity, bool rightSide}) _layout(
    double d,
    double baseLeft,
    double coverW,
  ) {
    final dist = d.abs();
    final near = dist.clamp(0.0, 1.0);
    final shift = coverW * (0.62 * near + 0.5 * (dist - near));
    final scale = (1 - 0.07 * dist).clamp(0.75, 1.0);
    final opacity = (3.5 - dist).clamp(0.0, 1.0);
    final rightSide = d > 0;
    return (
      left: rightSide ? baseLeft + shift : baseLeft - shift,
      scale: scale,
      angle: (rightSide ? 0.75 : -0.75) * near,
      opacity: opacity,
      rightSide: rightSide,
    );
  }

  Widget _positioned(double d, _WeekRead r, double baseLeft, double coverW, double coverH) {
    final l = _layout(d, baseLeft, coverW);
    return Positioned(
      key: ValueKey(r.item.id),
      left: l.left,
      top: 8 + coverH * (1 - l.scale) / 2,
      width: coverW,
      height: coverH,
      child: Opacity(
        opacity: l.opacity,
        child: Transform(
          alignment: l.rightSide ? Alignment.centerRight : Alignment.centerLeft,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(l.angle)
            ..scaleByDouble(l.scale, l.scale, 1, 1),
          child: CoverAnchor(
            itemId: r.item.id,
            child: BookCover(item: r.item, cover: widget.library.coverFor(r.item)),
          ),
        ),
      ),
    );
  }

  /// Toque na capa atual abre o leitor; numa das outras, traz ela para o centro.
  void _tap(Offset pos, double baseLeft, double coverW, double coverH, {required bool open}) {
    final page = _page;
    final focus = _focus;
    final candidates = [for (var i = 0; i < widget.reads.length; i++) i]
      ..sort((a, b) => (a - page).abs().compareTo((b - page).abs()));
    for (final i in candidates) {
      final l = _layout(i - page, baseLeft, coverW);
      if (l.opacity <= 0) continue;
      final w = coverW * l.scale * (i == focus ? 1 : 0.6);
      final rect = Rect.fromLTWH(l.rightSide ? l.left + coverW - w : l.left, 8, w, coverH);
      if (!rect.contains(pos)) continue;
      if (i == focus) {
        final item = widget.reads[i].item;
        final box = _flowKey.currentContext?.findRenderObject() as RenderBox?;
        final cover = Rect.fromLTWH(baseLeft, 8, coverW, coverH);
        final from = box == null ? null : box.localToGlobal(cover.topLeft) & cover.size;
        open ? openReader(context, item, from: from) : showItemDetails(context, item);
      } else {
        _controller.animateToPage(i, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      }
      return;
    }
  }
}
