import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../../account/account_controller.dart';
import '../data/social_api.dart';
import '../data/social_models.dart';
import '../feed_controller.dart';
import 'post_actions.dart';
import 'social_parts.dart';

/// Post aberto com os comentários em thread (respostas recuadas, com linha guia)
/// e a barra de vidro para comentar ou responder.
class PostThreadScreen extends StatefulWidget {
  const PostThreadScreen({super.key, required this.postId, this.initial});

  final String postId;

  /// O post como veio do feed, para mostrar algo enquanto carrega.
  final SocialPost? initial;

  @override
  State<PostThreadScreen> createState() => _PostThreadScreenState();
}

class _PostThreadScreenState extends State<PostThreadScreen> {
  /// A partir desta profundidade, respostas começam recolhidas ("Ver N respostas").
  static const collapseDepth = 2;

  /// Recuo máximo: respostas mais fundas que isso ficam alinhadas na última coluna.
  static const maxIndent = 4;

  late SocialPost? _post = widget.initial;
  List<SocialComment> _comments = const [];
  bool _loading = true;
  String? _error;
  SocialComment? _replyTo;
  final Set<String> _expanded = {};
  final _input = TextEditingController();
  final _focus = FocusNode();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final thread = await context.read<SocialApi>().thread(widget.postId);
      if (!mounted) return;
      context.read<FeedController>().updatePost(thread.post);
      setState(() {
        _post = thread.post;
        _comments = thread.comments;
      });
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.statusCode == 404 ? 'Este post foi apagado.' : e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _reply(SocialComment c) {
    setState(() => _replyTo = c);
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    if (!await ensureSignedIn(context) || !mounted) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final parent = _replyTo;
      final comment = await context.read<SocialApi>().comment(widget.postId, text, parentId: parent?.id);
      if (!mounted) return;
      setState(() {
        _comments = [..._comments, comment];
        _replyTo = null;
        if (parent != null) _expanded.add(parent.id);
        _post = _post?.copyWith(commentCount: (_post?.commentCount ?? 0) + 1);
      });
      if (_post != null) context.read<FeedController>().updatePost(_post!);
      _input.clear();
      _focus.unfocus();
    } on BackendException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _commentMenu(SocialComment c) {
    final author = c.author;
    if (author == null) return;
    showSocialMenu(context, [
      if (!c.mine) SocialMenuAction(Icons.person_outline_rounded, 'Ver perfil de ${author.name}', () => openPublicProfile(context, author)),
      SocialMenuAction(Icons.reply_rounded, 'Responder', () => _reply(c)),
      if (c.mine)
        SocialMenuAction(Icons.delete_outline_rounded, 'Apagar comentário', () async {
          if (!await confirmDelete(context, 'este comentário') || !mounted) return;
          final messenger = ScaffoldMessenger.of(context);
          try {
            await context.read<SocialApi>().deleteComment(c.id);
            await _load();
          } on BackendException catch (e) {
            messenger.showSnackBar(SnackBar(content: Text(e.message)));
          }
        }, destructive: true)
      else
        SocialMenuAction(Icons.flag_outlined, 'Denunciar comentário', () async {
          if (!await ensureSignedIn(context) || !mounted) return;
          await reportContent(context, target: 'comment', id: c.id, what: 'comentário');
        }, destructive: true),
    ]);
  }

  /// Achata a árvore na ordem de leitura, respeitando o que está recolhido.
  List<Widget> _commentWidgets(List<CommentNode> nodes, int depth) {
    final out = <Widget>[];
    for (final node in nodes) {
      out.add(_CommentTile(
        key: ValueKey(node.comment.id),
        comment: node.comment,
        depth: depth.clamp(0, maxIndent),
        onReply: () => _reply(node.comment),
        onMenu: () => _commentMenu(node.comment),
      ));
      if (node.replies.isEmpty) continue;
      final collapsed = depth + 1 >= collapseDepth && !_expanded.contains(node.comment.id);
      if (collapsed) {
        out.add(_ShowReplies(
          depth: (depth + 1).clamp(0, maxIndent),
          count: node.descendants,
          onTap: () => setState(() => _expanded.add(node.comment.id)),
        ));
      } else {
        out.addAll(_commentWidgets(node.replies, depth + 1));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final post = _post;
    final tree = buildCommentTree(_comments);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.only(bottom: 110 + bottomInset),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(
                      children: [
                        GlassIconButton(
                          icon: const Icon(Icons.arrow_back_rounded),
                          tooltip: 'Voltar',
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        const SizedBox(width: 14),
                        Text('Post', style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  if (post != null)
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 0, 8, 16),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.onSurface.withValues(alpha: 0.08)))),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AuthorHeader(
                            author: post.author,
                            createdAt: post.createdAt,
                            onMenu: () => showPostMenu(context, post, onGone: () => Navigator.maybePop(context)),
                          ),
                          Padding(padding: const EdgeInsets.only(right: 10), child: SocialPostBody(post: post)),
                        ],
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                          TextButton(onPressed: _load, child: const Text('Tentar de novo')),
                        ],
                      ),
                    )
                  else if (_loading && _comments.isEmpty)
                    const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 2),
                      child: Text(
                        switch (post?.commentCount ?? 0) {
                          0 => 'Nenhum comentário ainda',
                          1 => '1 comentário',
                          final n => '$n comentários',
                        },
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    ..._commentWidgets(tree, 0),
                  ],
                ],
              ),
            ),
          ),
          if (_error == null || post != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: bottomInset + MediaQuery.paddingOf(context).bottom + 16,
              child: _CommentBar(
                controller: _input,
                focus: _focus,
                replyTo: _replyTo,
                sending: _sending,
                onCancelReply: () => setState(() => _replyTo = null),
                onSend: _send,
              ),
            ),
        ],
      ),
    );
  }
}

/// Linhas guia verticais à esquerda, uma por nível de resposta.
class _Rails extends StatelessWidget {
  const _Rails({required this.depth, required this.child});

  static const step = 26.0;
  static const left = 18.0;

  final int depth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.10);
    return Stack(
      children: [
        for (var d = 0; d < depth; d++)
          Positioned(left: left + 14 + d * step, top: 0, bottom: 0, child: Container(width: 2, color: color)),
        Padding(padding: EdgeInsets.only(left: left + depth * step), child: child),
      ],
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({super.key, required this.comment, required this.depth, required this.onReply, required this.onMenu});

  final SocialComment comment;
  final int depth;
  final VoidCallback onReply;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final author = comment.author;
    return _Rails(
      depth: depth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 10, 6, 4),
        child: author == null
            ? Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 0, 8),
                child: Text(
                  'Comentário apagado',
                  style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AuthorHeader(author: author, createdAt: comment.createdAt, compact: true, onMenu: onMenu),
                  Padding(
                    padding: const EdgeInsets.only(left: 40, right: 12, top: 2),
                    child: Text(comment.text ?? '', style: theme.textTheme.bodyMedium?.copyWith(height: 1.45)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 30),
                    child: TextButton.icon(
                      onPressed: onReply,
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.onSurfaceVariant,
                        visualDensity: VisualDensity.compact,
                        textStyle: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      icon: const Icon(Icons.reply_rounded, size: 16),
                      label: const Text('Responder'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ShowReplies extends StatelessWidget {
  const _ShowReplies({required this.depth, required this.count, required this.onTap});

  final int depth;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Rails(
      depth: depth,
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: onTap,
          child: Text(count == 1 ? 'Ver 1 resposta' : 'Ver $count respostas'),
        ),
      ),
    );
  }
}

class _CommentBar extends StatelessWidget {
  const _CommentBar({
    required this.controller,
    required this.focus,
    required this.replyTo,
    required this.sending,
    required this.onCancelReply,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final SocialComment? replyTo;
  final bool sending;
  final VoidCallback onCancelReply;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final user = context.watch<AccountController>().user;
    final me = SocialAuthor(id: user?.id ?? '', name: user?.name ?? '?');
    final canSend = controller.text.trim().isNotEmpty && !sending;
    return GlassSurface(
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (replyTo != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 2, 0, 0),
                child: Row(
                  children: [
                    Icon(Icons.reply_rounded, size: 16, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Respondendo a ${replyTo!.author?.name ?? 'comentário'}',
                        style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cancelar resposta',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      onPressed: onCancelReply,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(padding: const EdgeInsets.only(bottom: 4), child: UserAvatar(author: me, size: 36)),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('thread-input'),
                    controller: controller,
                    focusNode: focus,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 1000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: replyTo == null ? 'Comentar...' : 'Escreva sua resposta...',
                      counterText: '',
                      border: InputBorder.none,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  key: const Key('thread-send'),
                  tooltip: 'Enviar',
                  onPressed: canSend ? onSend : null,
                  icon: sending
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_rounded, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
