import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/app_settings.dart';
import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../../library/library_controller.dart';
import '../../profile/profile_controller.dart';
import '../../profile/ui/profile_card.dart';
import '../../profile/ui/profile_screen.dart';
import '../../profile/ui/reading_heatmap.dart';
import '../data/social_api.dart';
import '../data/social_models.dart';
import '../remote_profile.dart';
import 'post_actions.dart';
import 'post_thread_screen.dart';
import 'social_parts.dart';

/// Perfil público de alguém: as mesmas seções do Perfil (cartão, mapa de dias,
/// publicações, leituras por período e conquistas), só para ver, mais
/// "Lendo agora".
class PublicProfileScreen extends StatefulWidget {
  const PublicProfileScreen({super.key, required this.userId, this.initial});

  final String userId;
  final SocialAuthor? initial;

  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen> {
  late final RemoteProfileController _remote = RemoteProfileController(
    settings: context.read<AppSettings>(),
    library: context.read<LibraryController>(),
  );
  List<SocialPost> _posts = const [];
  String? _next;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _remote.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final api = context.read<SocialApi>();
    setState(() => _error = null);
    try {
      final results = await Future.wait([api.profile(widget.userId), api.userPosts(widget.userId)]);
      if (!mounted) return;
      final profile = results[0] as PublicProfile;
      final page = results[1] as FeedPage;
      final avatar = api.avatarUri(profile.asAuthor);
      _remote.show(
        profile,
        avatar: avatar == null ? null : NetworkImage(avatar.toString(), headers: api.client.imageHeaders),
      );
      setState(() {
        _posts = page.posts;
        _next = page.nextBefore;
      });
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.statusCode == 404 ? 'Este perfil não existe mais.' : e.message);
    }
  }

  Future<void> _loadMore() async {
    final next = _next;
    if (next == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final page = await context.read<SocialApi>().userPosts(widget.userId, before: next);
      if (mounted) {
        setState(() {
          _posts = [..._posts, ...page.posts];
          _next = page.nextBefore;
        });
      }
    } on BackendException {
      // Tenta de novo no próximo rolar.
    } finally {
      _loadingMore = false;
    }
  }

  void _menu() {
    final profile = _remote.profile;
    if (profile == null || profile.mine) return;
    showSocialMenu(context, [
      SocialMenuAction(Icons.flag_outlined, 'Denunciar perfil', () async {
        if (!await ensureSignedIn(context) || !mounted) return;
        await reportContent(context, target: 'user', id: profile.id, what: 'perfil');
      }, destructive: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final sidePadding = width > 640 ? (width - 640) / 2 : 0.0;
    return ChangeNotifierProvider<ProfileController>.value(
      value: _remote,
      child: Builder(
        builder: (context) {
          final remote = context.watch<ProfileController>() as RemoteProfileController;
          final profile = remote.profile;
          return Scaffold(
            body: SafeArea(
              bottom: false,
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.extentAfter < 600) _loadMore();
                  return false;
                },
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(sidePadding, 0, sidePadding, MediaQuery.paddingOf(context).bottom + 32),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Row(
                          children: [
                            GlassIconButton(
                              icon: const Icon(Icons.arrow_back_rounded),
                              tooltip: 'Voltar',
                              onPressed: () => Navigator.maybePop(context),
                            ),
                            const Spacer(),
                            if (profile != null && !profile.mine)
                              GlassIconButton(
                                icon: const Icon(Icons.more_horiz_rounded),
                                tooltip: 'Mais opções',
                                onPressed: _menu,
                              ),
                          ],
                        ),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            children: [
                              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                              TextButton(onPressed: _load, child: const Text('Tentar de novo')),
                            ],
                          ),
                        )
                      else if (profile == null)
                        const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
                      else ...[
                        const ProfileCard(),
                        const ReadingHeatmap(),
                        if (profile.readingNow.isNotEmpty) _ReadingNow(books: profile.readingNow),
                        _PostsHeader(count: profile.postCount),
                        if (_posts.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 22),
                            child: Text('Nenhuma publicação ainda.', style: TextStyle(color: scheme.onSurfaceVariant)),
                          ),
                        for (final post in _posts)
                          SocialPostCard(
                            key: ValueKey(post.id),
                            post: post,
                            openProfile: false,
                            onOpen: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => PostThreadScreen(postId: post.id, initial: post)),
                            ),
                            onMenu: () => showPostMenu(
                              context,
                              post,
                              showProfile: false,
                              onGone: () => setState(() => _posts = _posts.where((p) => p.id != post.id).toList()),
                            ),
                          ),
                        const SizedBox(height: 22),
                        const ProfilePeriodStats(),
                        const ProfileAchievementsSection(),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Título de seção no estilo do Perfil (serifa, com a contagem à direita).
class _PostsHeader extends StatelessWidget {
  const _PostsHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Publicações',
              style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
            ),
          ),
          if (count > 0) Text('$count', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// A única seção nova em relação ao Perfil: capas do que a pessoa está lendo.
class _ReadingNow extends StatelessWidget {
  const _ReadingNow({required this.books});

  final List<SocialBook> books;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 12),
          child: Text(
            'Lendo agora',
            style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(
          height: 152,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: books.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (_, i) => SizedBox(
              width: 72,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SocialCover(book: books[i], width: 72),
                  const SizedBox(height: 6),
                  Text(
                    books[i].title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
