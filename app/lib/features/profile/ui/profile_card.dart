import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/cover_anchor.dart';
import '../../../core/ui/glass.dart';
import '../../../core/ui/goal_colors.dart';
import '../../../core/ui/goal_rings.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../../library/ui/book_cover.dart';
import '../../reader/reader_launcher.dart';
import '../domain/reading_stats.dart';
import '../profile_controller.dart';
import 'period_format.dart';

/// Cartão do topo do Perfil: foto, nome, resumo de hoje (metas, ofensiva,
/// total) e o último livro lido.
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final first = profile.stats.firstDay;
    final name = profile.name;

    return Container(
      key: const Key('profile-card'),
      margin: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.07)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const _Avatar(size: 72),
                const SizedBox(width: 16),
                Expanded(
                  child: InkWell(
                    key: const Key('profile-name'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: profile.isOwn ? () => _editName(context, profile) : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name.isEmpty ? 'Seu nome' : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontFamily: serifFamily,
                                  fontWeight: FontWeight.w700,
                                  color: name.isEmpty ? muted : scheme.onSurface,
                                ),
                              ),
                            ),
                            if (profile.isOwn) ...[
                              const SizedBox(width: 6),
                              Icon(Icons.edit_outlined, size: 16, color: muted),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          first == null
                              ? 'Comece a ler para montar seu perfil'
                              : 'Lendo desde ${monthName(first.month)} de ${first.year}',
                          style: theme.textTheme.bodySmall?.copyWith(color: muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const _Summary(),
            if (profile.lastRead case final last?) ...[
              const SizedBox(height: 14),
              Divider(height: 1, color: scheme.onSurface.withValues(alpha: 0.07)),
              const SizedBox(height: 10),
              _LastRead(last: last),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _editName(BuildContext context, ProfileController profile) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(initial: profile.name),
    );
    if (value != null) await profile.setName(value);
  }
}

/// Diálogo do nome. Dono do próprio controller, que só é descartado quando o
/// diálogo some de vez (depois da animação de saída).
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Seu nome'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: TextCapitalization.words,
      maxLength: 40,
      decoration: const InputDecoration(hintText: 'Como quer aparecer no perfil'),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: const Text('Salvar')),
    ],
  );
}

/// Foto redonda do perfil. Sem foto, mostra as iniciais. Toque para trocar.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final scheme = Theme.of(context).colorScheme;
    final photo = profile.avatar;
    final remote = profile.remoteAvatar;
    final initials = profile.name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    final timeColor = GoalColors.time(context);

    return Semantics(
      button: profile.isOwn,
      label: !profile.isOwn ? 'Foto de ${profile.name}' : photo == null ? 'Adicionar foto do perfil' : 'Trocar foto do perfil',
      child: GestureDetector(
        key: const Key('profile-avatar'),
        onTap: profile.isOwn ? () => _choose(context, profile) : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: timeColor.withValues(alpha: 0.7), width: 2),
              ),
              child: ClipOval(
                child: remote != null
                    ? Image(image: remote, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())
                    : photo != null
                    ? Image.file(photo, key: ValueKey(profile.avatarVersion), fit: BoxFit.cover)
                    : DecoratedBox(
                        decoration: BoxDecoration(color: timeColor.withValues(alpha: 0.18)),
                        child: Center(
                          child: initials.isEmpty
                              ? Icon(Icons.person, size: size * 0.45, color: timeColor)
                              : Text(
                                  initials,
                                  style: TextStyle(
                                    fontFamily: serifFamily,
                                    fontSize: size * 0.32,
                                    fontWeight: FontWeight.w700,
                                    color: timeColor,
                                  ),
                                ),
                        ),
                      ),
              ),
            ),
            if (profile.isOwn) Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.surfaceContainerHighest,
                  border: Border.all(color: scheme.surfaceContainer, width: 2),
                ),
                child: Icon(Icons.photo_camera_outlined, size: 13, color: scheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _choose(BuildContext context, ProfileController profile) async {
    if (profile.avatar != null) {
      final action = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Escolher outra foto'),
                onTap: () => Navigator.pop(context, 'pick'),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remover foto'),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
            ],
          ),
        ),
      );
      if (action == 'remove') return profile.removeAvatar();
      if (action != 'pick') return;
    }
    final picked = await FilePicker.pickFiles(dialogTitle: 'Foto do perfil', type: FileType.image);
    final path = picked.firstOrNull?.path;
    if (path != null) await profile.setAvatar(path);
  }
}

/// Resumo em ícones pequenos: metas de hoje, ofensiva e total lido.
class _Summary extends StatelessWidget {
  const _Summary();

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<ProfileController>();
    final scheme = Theme.of(context).colorScheme;
    final goal = profile.goal;
    final track = scheme.onSurface.withValues(alpha: 0.10);
    final streak = profile.streak;

    Widget ring(double value, Color color) => SizedBox.square(
      dimension: 22,
      child: CustomPaint(
        painter: GoalRingsPainter(
          time: value,
          pages: null,
          timeColor: color,
          pagesColor: color,
          track: track,
          stroke: 3.5,
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Stat(
          key: const Key('today-rings'),
          icon: ring(profile.goalProgress, GoalColors.time(context)),
          value: goal.time > Duration.zero
              ? '${profile.today.inMinutes}/${goal.time.inMinutes}'
              : '${profile.today.inMinutes}',
          label: 'min hoje',
        ),
        _Stat(
          icon: ring(profile.pagesProgress, GoalColors.pages(context)),
          value: goal.pages > 0 ? '${profile.pagesToday}/${goal.pages}' : '${profile.pagesToday}',
          label: 'páginas hoje',
        ),
        _Stat(
          key: const Key('profile-streak'),
          icon: Icon(
            Icons.local_fire_department,
            size: 22,
            color: streak > 0 ? Colors.deepOrange : scheme.onSurfaceVariant,
          ),
          value: '$streak',
          label: 'recorde ${profile.stats.longestStreak(goal)}',
        ),
        _Stat(
          icon: Icon(Icons.schedule, size: 22, color: scheme.onSurfaceVariant),
          value: formatDuration(profile.stats.total),
          label: 'no total',
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({super.key, required this.icon, required this.value, required this.label});

  final Widget icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          SizedBox(height: 24, child: Center(child: icon)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: serifFamily,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Último livro lido, com capa pequena. Toque para continuar lendo.
class _LastRead extends StatelessWidget {
  const _LastRead({required this.last});

  final ({LibraryItem item, DateTime when}) last;

  @override
  Widget build(BuildContext context) {
    final library = context.read<LibraryController>();
    final profile = context.read<ProfileController>();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final item = last.item;
    final percent = ((item.progress?.fraction ?? 0) * 100).round();
    final coverKey = GlobalKey();

    return InkWell(
      key: const Key('profile-last-read'),
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        final box = coverKey.currentContext?.findRenderObject() as RenderBox?;
        final rect = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
        openReader(context, item, from: rect);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              key: coverKey,
              width: 38,
              height: 57,
              child: CoverAnchor(itemId: item.id, child: BookCover(item: item, cover: library.coverFor(item))),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ÚLTIMO LIDO', style: theme.textTheme.labelSmall?.copyWith(color: muted, letterSpacing: 1)),
                  const SizedBox(height: 2),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '$percent% · ${_when(last.when, profile.clock())}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            Icon(Icons.play_circle_outline, color: GoalColors.time(context)),
          ],
        ),
      ),
    );
  }

  static String _when(DateTime when, DateTime now) {
    final days = dayOf(now).difference(dayOf(when)).inDays;
    final time = '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    if (days == 0) return 'hoje às $time';
    if (days == 1) return 'ontem às $time';
    return formatDay(when, now);
  }
}
