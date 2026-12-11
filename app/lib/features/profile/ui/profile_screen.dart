import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../../../core/ui/goal_colors.dart';
import '../../../core/ui/goal_rings.dart';
import '../../library/domain/book_format.dart';
import '../domain/achievements.dart';
import '../domain/reading_stats.dart';
import '../../settings/settings_section.dart';
import '../profile_controller.dart';
import 'period_format.dart';

enum StatsPeriod { day, month, year }

/// Perfil: as metas de hoje, leituras por dia/mês/ano, conquistas e, mais
/// embaixo, metas diárias, lembretes e as configurações do app.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final width = MediaQuery.sizeOf(context).width;
    final sidePadding = width > 640 ? (width - 640) / 2 : 0.0;
    return Scaffold(
      body: profile.loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              bottom: false,
              child: ListView(
                // Em telas largas (tablet/desktop) mantém a largura de celular.
                padding: EdgeInsets.fromLTRB(sidePadding, 0, sidePadding, 110 + MediaQuery.paddingOf(context).bottom),
                children: const [
                  ScreenHeader(title: 'Perfil'),
                  _TodayHero(),
                  SizedBox(height: 22),
                  _PeriodStats(),
                  _AchievementsSection(),
                  _SectionTitle('Metas diárias'),
                  _SectionCard(child: _GoalSection()),
                  _SectionTitle('Lembretes'),
                  _SectionCard(child: _RemindersSection()),
                  _SectionTitle('Configurações'),
                  _SectionCard(child: SettingsSection()),
                ],
              ),
            ),
    );
  }
}

/// Rótulo pequeno em caixa alta acima dos cartões de ajustes.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, letterSpacing: 1),
      ),
    );
  }
}

/// Cartão neutro, um tom acima do fundo.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.07)),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// Hoje: os dois anéis (tempo e páginas), quanto falta e a ofensiva.
class _TodayHero extends StatelessWidget {
  const _TodayHero();

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final stats = profile.stats;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final goal = profile.goal;
    final big = TextStyle(fontFamily: serifFamily, fontSize: 24, color: scheme.onSurface);

    Widget line(Color color, String value, String rest) => Row(
      children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
        const SizedBox(width: 6),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: value, style: big),
              TextSpan(text: rest, style: theme.textTheme.bodyLarge?.copyWith(color: muted)),
            ],
          ),
        ),
      ],
    );

    final books = profile.finishedCount(ContentKind.book);
    final comics = profile.finishedCount(ContentKind.comic);
    final finished = [
      if (books > 0) '$books ${books == 1 ? 'livro' : 'livros'}',
      if (comics > 0) '$comics ${comics == 1 ? 'quadrinho' : 'quadrinhos'}',
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox.square(
                key: const Key('today-rings'),
                dimension: 104,
                child: CustomPaint(
                  painter: GoalRingsPainter(
                    time: profile.goalProgress,
                    pages: goal.pages > 0 ? profile.pagesProgress : null,
                    timeColor: GoalColors.time(context),
                    pagesColor: GoalColors.pages(context),
                    track: scheme.onSurface.withValues(alpha: 0.10),
                    stroke: 9,
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Hoje', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                    const SizedBox(height: 2),
                    line(
                      GoalColors.time(context),
                      '${profile.today.inMinutes}',
                      goal.time > Duration.zero ? '/${goal.time.inMinutes} min' : ' min',
                    ),
                    line(
                      GoalColors.pages(context),
                      '${profile.pagesToday}',
                      goal.pages > 0 ? '/${goal.pages} páginas' : ' páginas',
                    ),
                    const SizedBox(height: 6),
                    Row(
                      key: const Key('profile-streak'),
                      children: [
                        Icon(Icons.local_fire_department, size: 16, color: profile.streak > 0 ? Colors.deepOrange : muted),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${profile.streak}',
                                  style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurface),
                                ),
                                TextSpan(
                                  text: '${profile.streak == 1 ? ' dia' : ' dias'} de ofensiva · recorde ${stats.longestStreak(goal)}',
                                ),
                              ],
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(color: muted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            [
              '${formatDuration(stats.total)} lidos no total',
              if (finished.isNotEmpty) '${finished.join(' e ')} terminados',
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

/// Leituras agrupadas por dia, mês ou ano, com navegação entre períodos.
class _PeriodStats extends StatefulWidget {
  const _PeriodStats();

  @override
  State<_PeriodStats> createState() => _PeriodStatsState();
}

class _PeriodStatsState extends State<_PeriodStats> {
  StatsPeriod _period = StatsPeriod.day;
  DateTime? _anchor;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final theme = Theme.of(context);
    final now = profile.clock();
    final anchor = _anchor ?? dayOf(now);
    final stats = profile.stats;

    final (from, to) = switch (_period) {
      StatsPeriod.day => (anchor, DateTime(anchor.year, anchor.month, anchor.day + 1)),
      StatsPeriod.month => (DateTime(anchor.year, anchor.month), DateTime(anchor.year, anchor.month + 1)),
      StatsPeriod.year => (DateTime(anchor.year), DateTime(anchor.year + 1)),
    };
    final isCurrent = !now.isBefore(from) && now.isBefore(to);
    final label = switch (_period) {
      StatsPeriod.day => isCurrent ? 'Hoje' : capitalize(formatDay(anchor, now)),
      StatsPeriod.month => formatMonth(anchor.year, anchor.month),
      StatsPeriod.year => '${anchor.year}',
    };
    final total = stats.between(from, to);
    final items = stats.byItem(from, to);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GlassSegmentedSelector<StatsPeriod>(
            segments: const [
              GlassSegment(value: StatsPeriod.day, label: 'Dia'),
              GlassSegment(value: StatsPeriod.month, label: 'Mês'),
              GlassSegment(value: StatsPeriod.year, label: 'Ano'),
            ],
            selected: _period,
            onChanged: (p) => setState(() => _period = p),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Anterior',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => _anchor = _shift(anchor, -1)),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    Text(
                      formatDuration(total, seconds: true),
                      key: const Key('period-total'),
                      style: theme.textTheme.headlineSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${stats.pagesBetween(from, to)} páginas',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Próximo',
                icon: const Icon(Icons.chevron_right),
                onPressed: isCurrent ? null : () => setState(() => _anchor = _shift(anchor, 1)),
              ),
            ],
          ),
        ),
        if (_period == StatsPeriod.month)
          _BarChart(
            values: stats.daysOfMonth(anchor.year, anchor.month),
            goal: profile.dailyGoal,
            labelFor: (i) => (i == 0 || (i + 1) % 5 == 0) ? '${i + 1}' : '',
            onTap: (i) => setState(() {
              _period = StatsPeriod.day;
              _anchor = DateTime(anchor.year, anchor.month, i + 1);
            }),
          ),
        if (_period == StatsPeriod.year)
          _BarChart(
            values: stats.monthsOfYear(anchor.year),
            labelFor: (i) => shortMonthName(i + 1),
            onTap: (i) => setState(() {
              _period = StatsPeriod.month;
              _anchor = DateTime(anchor.year, i + 1);
            }),
          ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Nenhuma leitura neste período.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          )
        else
          for (final item in items)
            ListTile(
              dense: true,
              leading: Icon(item.kind == ContentKind.comic ? Icons.auto_stories : Icons.menu_book),
              title: Text(
                item.title.isEmpty ? 'Sem título' : item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: serifFamily, fontWeight: FontWeight.w700),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: LinearProgressIndicator(
                  value: item.time.inSeconds / items.first.time.inSeconds,
                  color: GoalColors.time(context),
                  backgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              trailing: Text(formatDuration(item.time, seconds: true)),
            ),
      ],
    );
  }

  DateTime _shift(DateTime anchor, int delta) => switch (_period) {
    StatsPeriod.day => DateTime(anchor.year, anchor.month, anchor.day + delta),
    StatsPeriod.month => DateTime(anchor.year, anchor.month + delta),
    StatsPeriod.year => DateTime(anchor.year + delta),
  };
}

/// Gráfico de barras simples. Barras que batem a [goal] ficam destacadas.
class _BarChart extends StatelessWidget {
  const _BarChart({required this.values, required this.labelFor, this.goal, this.onTap});

  final List<Duration> values;
  final String Function(int index) labelFor;
  final Duration? goal;
  final void Function(int index)? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final max = values.fold(goal ?? Duration.zero, (a, b) => b > a ? b : a);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: SizedBox(
        height: 140,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Tooltip(
                  message: formatDuration(values[i]),
                  child: InkWell(
                    onTap: onTap == null ? null : () => onTap!(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: max <= Duration.zero ? 0 : values[i].inSeconds / max.inSeconds,
                              widthFactor: 0.7,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: goal != null && goal! > Duration.zero && values[i] >= goal!
                                      ? GoalColors.time(context)
                                      : GoalColors.time(context).withValues(alpha: 0.45),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          height: 16,
                          child: FittedBox(child: Text(labelFor(i), style: theme.textTheme.labelSmall)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GoalSection extends StatelessWidget {
  const _GoalSection();

  static const minuteOptions = [0, 5, 10, 15, 20, 30, 45, 60, 90, 120];
  static const pageOptions = [0, 5, 10, 15, 20, 30, 50, 75, 100];

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final minutes = profile.settings.dailyGoalMinutes;
    final pages = profile.dailyGoalPages;
    final daysMet = profile.stats.daysMeetingGoal(profile.goal);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GoalTile(
          icon: Icons.schedule,
          color: GoalColors.time(context),
          title: minutes == 0 ? 'Sem meta de tempo' : '$minutes min por dia',
          subtitle: 'Hoje: ${formatDuration(profile.today)}',
          progress: minutes == 0 ? null : profile.goalProgress,
          onTap: () => _pick(context, 'Meta diária de tempo', minuteOptions, minutes, (m) => m == 0 ? 'Sem meta' : '$m min',
              profile.setDailyGoal),
        ),
        _GoalTile(
          icon: Icons.menu_book_outlined,
          color: GoalColors.pages(context),
          title: pages == 0 ? 'Sem meta de páginas' : '$pages páginas por dia',
          subtitle: 'Hoje: ${profile.pagesToday} ${profile.pagesToday == 1 ? 'página' : 'páginas'}',
          progress: pages == 0 ? null : profile.pagesProgress,
          onTap: () => _pick(context, 'Meta diária de páginas', pageOptions, pages,
              (p) => p == 0 ? 'Sem meta' : '$p páginas', profile.setDailyGoalPages),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            profile.goal.isSet
                ? 'A ofensiva conta os dias em que as duas metas foram cumpridas. Cumprida em $daysMet ${daysMet == 1 ? 'dia' : 'dias'}.'
                : 'Defina uma meta para acompanhar na tela inicial.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context, String title, List<int> options, int current, String Function(int) label,
      Future<void> Function(int) save) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final o in options)
            ListTile(
              title: Text(label(o)),
              trailing: o == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, o),
            ),
        ],
      ),
    );
    if (chosen != null) await save(chosen);
  }
}

class _GoalTile extends StatelessWidget {
  const _GoalTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final double? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.14)),
            child: Icon(icon, color: color, size: 20),
          ),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.edit_outlined),
          onTap: onTap,
        ),
        if (progress != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              color: color,
              backgroundColor: color.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}

class _AchievementsSection extends StatelessWidget {
  const _AchievementsSection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statuses = context.watch<ProfileController>().achievementStatuses;
    final unlocked = statuses.where((s) => s.unlocked).length;
    // Desbloqueadas primeiro.
    final ordered = [...statuses.where((s) => s.unlocked), ...statuses.where((s) => !s.unlocked)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Conquistas',
                  style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '$unlocked de ${statuses.length}',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 100,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: ordered.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => _AchievementTile(ordered[i]),
          ),
        ),
      ],
    );
  }
}

class _AchievementTile extends StatelessWidget {
  const _AchievementTile(this.status);

  final AchievementStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final a = status.achievement;
    return SizedBox(
      width: 78,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _details(context),
        child: Opacity(
          opacity: status.unlocked ? 1 : 0.45,
          child: Column(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.surfaceContainer,
                  border: Border.all(color: scheme.onSurface.withValues(alpha: 0.08)),
                ),
                child: Icon(
                  status.unlocked ? a.icon : Icons.lock_outline,
                  size: 26,
                  color: status.unlocked ? Colors.amber.shade600 : scheme.outline,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                a.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _details(BuildContext context) {
    final a = status.achievement;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(a.icon, color: status.unlocked ? Colors.amber.shade700 : null),
        title: Text(a.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(a.description, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (status.unlocked)
              const Text('Desbloqueada ✓')
            else ...[
              LinearProgressIndicator(value: status.fraction),
              const SizedBox(height: 8),
              Text('${status.current.clamp(0, a.target)} de ${a.target}'),
            ],
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
      ),
    );
  }
}

class _RemindersSection extends StatelessWidget {
  const _RemindersSection();

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final settings = profile.settings;
    if (!profile.reminders.supported) {
      return const ListTile(
        leading: Icon(Icons.notifications_off_outlined),
        title: Text('Lembretes disponíveis no Android e iOS'),
      );
    }
    final minutes = settings.reminderMinutes;
    final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    final enabled = settings.remindersEnabled;
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: const Text('Lembrete diário'),
          subtitle: const Text('Uma notificação para não esquecer de ler'),
          value: enabled,
          onChanged: (v) async {
            final messenger = ScaffoldMessenger.of(context);
            final ok = await profile.setRemindersEnabled(v);
            if (!ok) {
              messenger.showSnackBar(
                const SnackBar(content: Text('Permita as notificações do BookTok nas configurações do aparelho.')),
              );
            }
          },
        ),
        ListTile(
          enabled: enabled,
          leading: const Icon(Icons.schedule),
          title: const Text('Horário'),
          trailing: Text(time.format(context)),
          onTap: () async {
            final picked = await showTimePicker(context: context, initialTime: time);
            if (picked != null) await profile.setReminderTime(picked.hour, picked.minute);
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.flag_outlined),
          title: const Text('Pular se a meta já foi cumprida'),
          value: settings.reminderSkipIfGoalMet,
          onChanged: enabled ? profile.setReminderSkipIfGoalMet : null,
        ),
        ListTile(
          enabled: enabled,
          leading: const Icon(Icons.send_outlined),
          title: const Text('Enviar um lembrete de teste'),
          onTap: profile.testReminder,
        ),
      ],
    );
  }
}
