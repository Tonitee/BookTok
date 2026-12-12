import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../../../core/ui/goal_colors.dart';
import '../../../core/ui/goal_rings.dart';
import '../../posts/ui/post_parts.dart' show QuoteBlock, relativeTime;
import '../data/social_api.dart';
import '../data/social_models.dart';
import 'public_profile_screen.dart';

/// Foto redonda de alguém; sem foto, a inicial do nome numa cor fixa por pessoa.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.author, this.size = 40});

  final SocialAuthor author;
  final double size;

  static const _palette = [
    Color(0xFFC07A5A),
    Color(0xFF5A7AC0),
    Color(0xFF7A5AC0),
    Color(0xFF5AA07A),
    Color(0xFFB09040),
    Color(0xFFB0587A),
  ];

  @override
  Widget build(BuildContext context) {
    final api = context.read<SocialApi?>();
    final uri = api?.avatarUri(author);
    final color = _palette[author.id.hashCode.abs() % _palette.length];
    final initial = Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        author.name.characters.isEmpty ? '?' : author.name.characters.first.toUpperCase(),
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.42),
      ),
    );
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: uri == null
            ? initial
            : Image.network(
                uri.toString(),
                headers: api!.client.imageHeaders,
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                errorBuilder: (_, _, _) => initial,
              ),
      ),
    );
  }
}

/// 🔥 ofensiva + anel de leitura de hoje (tempo por fora, páginas por dentro).
class ReadingBadge extends StatelessWidget {
  const ReadingBadge({super.key, required this.reading, this.ringSize = 20});

  final ReadingToday reading;
  final double ringSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = '${reading.streak} ${reading.streak == 1 ? 'dia' : 'dias'} de ofensiva. '
        'Hoje: ${reading.minutes} de ${reading.goalMinutes} minutos'
        '${reading.goalPages > 0 ? ' e ${reading.pages} de ${reading.goalPages} páginas' : ''}.';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.local_fire_department_rounded,
            size: 15,
            color: reading.streak > 0 ? const Color(0xFFF97316) : scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          Text(
            '${reading.streak}',
            style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 6),
          SizedBox.square(
            dimension: ringSize,
            child: CustomPaint(
              painter: GoalRingsPainter(
                time: reading.timeFraction,
                pages: reading.pagesFraction,
                timeColor: GoalColors.time(context),
                pagesColor: GoalColors.pages(context),
                track: scheme.onSurface.withValues(alpha: 0.10),
                stroke: ringSize < 24 ? 2.6 : 3.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void openPublicProfile(BuildContext context, SocialAuthor author) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PublicProfileScreen(userId: author.id, initial: author)));
}

/// Cabeçalho de post ou comentário: foto e nome (abrem o perfil), ofensiva,
/// anel de hoje, quando foi escrito e o menu ⋯.
class AuthorHeader extends StatelessWidget {
  const AuthorHeader({
    super.key,
    required this.author,
    required this.createdAt,
    this.compact = false,
    this.onMenu,
    this.openProfile = true,
  });

  final SocialAuthor author;
  final DateTime createdAt;
  final bool compact;
  final VoidCallback? onMenu;
  final bool openProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tapProfile = openProfile ? () => openPublicProfile(context, author) : null;
    return Row(
      children: [
        GestureDetector(
          onTap: tapProfile,
          child: UserAvatar(author: author, size: compact ? 30 : 40),
        ),
        SizedBox(width: compact ? 10 : 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: GestureDetector(
                      onTap: tapProfile,
                      child: Text(
                        author.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (compact ? theme.textTheme.titleSmall : theme.textTheme.titleMedium)
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ReadingBadge(reading: author.reading, ringSize: compact ? 18 : 20),
                ],
              ),
              Text(
                relativeTime(createdAt),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (onMenu != null)
          IconButton(
            tooltip: 'Mais opções',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.more_horiz_rounded, color: scheme.onSurfaceVariant),
            onPressed: onMenu,
          ),
      ],
    );
  }
}

/// Capa pequena do livro de um post: a do catálogo quando há, senão uma capa
/// desenhada com o título.
class SocialCover extends StatelessWidget {
  const SocialCover({super.key, required this.book, this.width = 34});

  final SocialBook book;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      color: book.comic ? const Color(0xFF1D2B44) : const Color(0xFF3B2A1E),
      padding: const EdgeInsets.all(2),
      alignment: Alignment.center,
      child: Text(
        book.title,
        maxLines: 3,
        overflow: TextOverflow.clip,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: serifFamily,
          fontWeight: FontWeight.w700,
          fontSize: (width / 6).clamp(6, 14),
          height: 1.1,
          color: const Color(0xFFE8D5B0),
        ),
      ),
    );
    final url = book.coverUrl;
    return Container(
      width: width,
      height: width * 1.5,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(2), right: Radius.circular(4)),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(1, 3))],
        color: scheme.surfaceContainerHighest,
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null
          ? placeholder
          : Image.network(url, fit: BoxFit.cover, cacheWidth: (width * 3).round(), errorBuilder: (_, _, _) => placeholder),
    );
  }
}

/// Livro do post numa pílula um tom acima do fundo.
class SocialBookChip extends StatelessWidget {
  const SocialBookChip({super.key, required this.book});

  final SocialBook book;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          SocialCover(book: book),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                ),
                if (book.author?.isNotEmpty == true)
                  Text(
                    book.author!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Corpo do post: comentário, livro, citação com onde está e o comentário sobre ela.
class SocialPostBody extends StatelessWidget {
  const SocialPostBody({super.key, required this.post, this.clamp = false});

  final SocialPost post;

  /// No feed, textos longos são cortados (o post inteiro abre ao tocar).
  final bool clamp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (post.text?.isNotEmpty == true) ...[
          const SizedBox(height: 12),
          Text(
            post.text!,
            maxLines: clamp ? 8 : null,
            overflow: clamp ? TextOverflow.ellipsis : null,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
          ),
        ],
        const SizedBox(height: 12),
        SocialBookChip(book: post.book),
        if (post.quote?.isNotEmpty == true) ...[
          const SizedBox(height: 14),
          QuoteBlock(quote: post.quote!, fontSize: 15, maxLines: clamp ? 8 : null),
          if (post.quoteLocation?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(left: 17, top: 6),
              child: Text(post.quoteLocation!, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ),
          if (post.quoteNote?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(left: 17, top: 10),
              child: Text(
                post.quoteNote!,
                maxLines: clamp ? 6 : null,
                overflow: clamp ? TextOverflow.ellipsis : null,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
        ],
      ],
    );
  }
}

/// Cartão do post no feed e no perfil público.
class SocialPostCard extends StatelessWidget {
  const SocialPostCard({super.key, required this.post, required this.onOpen, required this.onMenu, this.openProfile = true});

  final SocialPost post;
  final VoidCallback onOpen;
  final VoidCallback onMenu;
  final bool openProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Material(
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: scheme.onSurface.withValues(alpha: 0.07)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 6, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthorHeader(author: post.author, createdAt: post.createdAt, onMenu: onMenu, openProfile: openProfile),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: SocialPostBody(post: post, clamp: true),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(Icons.chat_bubble_outline_rounded, size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Text(
                      switch (post.commentCount) {
                        0 => 'Comentar',
                        1 => '1 comentário',
                        final n => '$n comentários',
                      },
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opção do menu ⋯ (folha de vidro).
class SocialMenuAction {
  const SocialMenuAction(this.icon, this.label, this.onTap, {this.destructive = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;
}

Future<void> showSocialMenu(BuildContext context, List<SocialMenuAction> actions) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(32),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  for (final a in actions)
                    ListTile(
                      leading: Icon(a.icon, color: a.destructive ? scheme.error : null),
                      title: Text(a.label, style: TextStyle(color: a.destructive ? scheme.error : null)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      onTap: () {
                        Navigator.pop(ctx);
                        a.onTap();
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Pergunta o motivo e envia a denúncia. Devolve true se enviou.
Future<bool> reportContent(BuildContext context, {required String target, required String id, required String what}) async {
  const reasons = ['Spam ou propaganda', 'Ofensivo ou discurso de ódio', 'Spoiler sem aviso', 'Outro motivo'];
  final reason = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text('Denunciar $what'),
      children: [
        for (final r in reasons) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, r), child: Text(r)),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
      ],
    ),
  );
  if (reason == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await context.read<SocialApi>().report(target, id, reason: reason);
    messenger.showSnackBar(const SnackBar(content: Text('Denúncia enviada. Obrigado por avisar.')));
    return true;
  } on BackendException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

Future<bool> confirmDelete(BuildContext context, String what) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Apagar $what?'),
        content: const Text('Isso não pode ser desfeito.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    ) ==
    true;
