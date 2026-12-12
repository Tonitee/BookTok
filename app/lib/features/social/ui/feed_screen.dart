import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../feed_controller.dart';
import 'compose_post_screen.dart';
import 'post_actions.dart';
import 'post_thread_screen.dart';
import 'social_parts.dart';

/// Aba Feed: posts de todo mundo, do mais novo para o mais antigo, e o botão
/// flutuante para criar um post.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final feed = context.read<FeedController?>();
      if (feed != null && !feed.loaded) feed.refresh();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (_scroll.position.extentAfter < 600) context.read<FeedController?>()?.loadMore();
  }

  Future<void> _compose() async {
    if (!await ensureSignedIn(context) || !mounted) return;
    final post = await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ComposePostScreen()));
    if (post != null && _scroll.hasClients) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Sem o controlador (testes de outras telas que montam o app inteiro), não há feed.
    final feed = context.watch<FeedController?>();
    if (feed == null) return const SizedBox.shrink();
    final bottom = MediaQuery.paddingOf(context).bottom;
    final posts = feed.posts;
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              onRefresh: feed.refresh,
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  const SliverToBoxAdapter(
                    child: Padding(padding: EdgeInsets.only(bottom: 16), child: ScreenHeader(title: 'Feed')),
                  ),
                  if (posts.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _EmptyState(loading: feed.loading || !feed.loaded && feed.error == null, error: feed.error),
                    )
                  else
                    SliverList.builder(
                      itemCount: posts.length,
                      itemBuilder: (context, i) {
                        final post = posts[i];
                        return SocialPostCard(
                          key: ValueKey(post.id),
                          post: post,
                          onOpen: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => PostThreadScreen(postId: post.id, initial: post)),
                          ),
                          onMenu: () => showPostMenu(context, post),
                        );
                      },
                    ),
                  if (posts.isNotEmpty && feed.hasMore)
                    const SliverToBoxAdapter(
                      child: Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
                    ),
                  // Espaço para o menu e o botão flutuantes.
                  SliverToBoxAdapter(child: SizedBox(height: bottom + 96)),
                ],
              ),
            ),
          ),
          Positioned(
            right: 20,
            bottom: bottom + 16,
            child: GlassSurface(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const Key('feed-compose'),
                  customBorder: const StadiumBorder(),
                  onTap: _compose,
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(18, 16, 22, 16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.edit_outlined, size: 22),
                        SizedBox(width: 8),
                        Text('Criar post', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.loading, this.error});

  final bool loading;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (loading) return const Center(child: CircularProgressIndicator());
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 120),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(error != null ? Icons.cloud_off_rounded : Icons.forum_outlined, size: 44, color: scheme.onSurfaceVariant),
          const SizedBox(height: 14),
          Text(
            error ?? 'Ninguém postou ainda. Que tal ser o primeiro?',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
          ),
          if (error != null) ...[
            const SizedBox(height: 14),
            TextButton(onPressed: context.read<FeedController>().refresh, child: const Text('Tentar de novo')),
          ],
        ],
      ),
    );
  }
}
