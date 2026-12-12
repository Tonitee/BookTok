import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../posts_controller.dart';
import 'post_card.dart';

/// Feed do perfil: os posts mais recentes e um link para ver todos.
class PostsSection extends StatelessWidget {
  const PostsSection({super.key, this.preview = 3});

  final int preview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final controller = context.watch<PostsController?>();
    if (controller == null) return const SizedBox.shrink();
    final posts = controller.posts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Publicações',
                  style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                ),
              ),
              if (posts.isNotEmpty)
                Text('${posts.length}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
        if (posts.isEmpty)
          const _EmptyFeed()
        else ...[
          for (final post in posts.take(preview)) PostCard(key: ValueKey(post.id), post: post),
          if (posts.length > preview)
            Center(
              child: TextButton(
                key: const Key('posts-see-all'),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PostsFeedScreen())),
                child: Text('Ver todas as ${posts.length} publicações'),
              ),
            ),
        ],
      ],
    );
  }
}

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          Icon(Icons.format_quote_rounded, size: 30, color: scheme.onSurfaceVariant),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Segure o dedo sobre um trecho de um livro para selecionar e criar seu primeiro post.',
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Todas as publicações, da mais nova para a mais antiga.
class PostsFeedScreen extends StatelessWidget {
  const PostsFeedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final posts = context.watch<PostsController>().posts;
    final width = MediaQuery.sizeOf(context).width;
    final side = width > 640 ? (width - 640) / 2 : 0.0;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView.builder(
          padding: EdgeInsets.fromLTRB(side, 0, side, 24 + MediaQuery.paddingOf(context).bottom),
          itemCount: posts.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return ScreenHeader(
                title: 'Publicações',
                trailing: [
                  GlassIconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              );
            }
            final post = posts[i - 1];
            return PostCard(key: ValueKey(post.id), post: post);
          },
        ),
      ),
    );
  }
}
