import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../../library/domain/library_item.dart';
import '../domain/quote_post.dart';
import '../posts_controller.dart';
import 'post_parts.dart';
import '../../social/data/social_models.dart';
import '../../social/ui/compose_post_screen.dart';

/// Publica um trecho selecionado no leitor: abre o editor do feed já com o
/// livro e a citação. Devolve o post guardado no aparelho (para compartilhar
/// como imagem), ou `null` se o usuário desistiu.
Future<QuotePost?> showCreatePostSheet(
  BuildContext context, {
  required LibraryItem item,
  required String quote,
  required QuoteLocation location,
}) async {
  final posts = context.read<PostsController>();
  final published = await Navigator.of(context).push<SocialPost>(
    MaterialPageRoute(builder: (_) => ComposePostScreen(item: item, quote: quote, location: location)),
  );
  if (published == null) return null;
  for (final p in posts.posts) {
    if (p.remoteId == published.id) return p;
  }
  return null;
}

/// Painel antigo de post só no aparelho (mantido para os testes de compartilhamento).
class CreatePostSheet extends StatefulWidget {
  const CreatePostSheet({super.key, required this.item, required this.quote, required this.location});

  final LibraryItem item;
  final String quote;
  final QuoteLocation location;

  @override
  State<CreatePostSheet> createState() => _CreatePostSheetState();
}

class _CreatePostSheetState extends State<CreatePostSheet> {
  final _comment = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    setState(() => _saving = true);
    final post = QuotePost.create(
      itemId: widget.item.id,
      bookTitle: widget.item.title,
      bookAuthor: widget.item.author,
      quote: widget.quote,
      comment: _comment.text,
      location: widget.location,
    );
    await context.read<PostsController>().add(post);
    if (mounted) Navigator.pop(context, post);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(28),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: media.size.height * 0.85, maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Novo post',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontFamily: serifFamily,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Fechar',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: SingleChildScrollView(child: QuoteBlock(quote: widget.quote)),
                    ),
                    const SizedBox(height: 14),
                    PostBookLine(
                      itemId: widget.item.id,
                      title: widget.item.title,
                      author: widget.item.author,
                      location: widget.location.label,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const Key('post-comment'),
                      controller: _comment,
                      minLines: 2,
                      maxLines: 5,
                      maxLength: 1000,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'O que esse trecho te fez pensar? (opcional)',
                        counterText: '',
                        filled: true,
                        fillColor: scheme.onSurface.withValues(alpha: 0.05),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      key: const Key('post-publish'),
                      onPressed: _saving ? null : _publish,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text('Publicar no perfil'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
