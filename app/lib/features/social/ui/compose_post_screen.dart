import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../../../core/ui/goal_colors.dart';
import '../../library/domain/book_format.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../../library/ui/book_cover.dart';
import '../../posts/domain/quote_post.dart';
import '../../posts/posts_controller.dart';
import '../data/social_models.dart';
import '../feed_controller.dart';
import 'pick_library_item_screen.dart';
import 'post_actions.dart';

/// Editor de post: um item da biblioteca, um comentário e, se quiser, uma
/// citação com um comentário sobre ela. Do leitor, já chega com o livro e o
/// trecho selecionado. Devolve o post publicado.
class ComposePostScreen extends StatefulWidget {
  const ComposePostScreen({super.key, this.item, this.quote, this.location});

  final LibraryItem? item;
  final String? quote;
  final QuoteLocation? location;

  @override
  State<ComposePostScreen> createState() => _ComposePostScreenState();
}

class _ComposePostScreenState extends State<ComposePostScreen> {
  static const maxText = 2000;
  static const maxQuote = 3000;

  late final _text = TextEditingController();
  late final _quote = TextEditingController(text: widget.quote == null ? '' : cleanQuote(widget.quote!));
  late final _quoteNote = TextEditingController();
  late final _location = TextEditingController(text: widget.location?.label ?? '');
  late LibraryItem? _item = widget.item;
  late bool _withQuote = widget.quote != null;
  final String _clientId = newPostId();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_text, _quote]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_text, _quote, _quoteNote, _location]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canPublish =>
      !_sending && _item != null && (_text.text.trim().isNotEmpty || (_withQuote && _quote.text.trim().isNotEmpty));

  Future<void> _pickItem() async {
    final item = await Navigator.of(context).push<LibraryItem>(
      MaterialPageRoute(builder: (_) => PickLibraryItemScreen(selectedId: _item?.id)),
    );
    if (item != null) setState(() => _item = item);
  }

  String? _clean(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  Future<void> _publish() async {
    final item = _item;
    if (item == null || !_canPublish) return;
    if (!await ensureSignedIn(context) || !mounted) return;
    setState(() => _sending = true);
    final quote = _withQuote ? _clean(_quote) : null;
    final draft = PostDraft(
      clientId: _clientId,
      bookTitle: item.title,
      bookAuthor: item.author,
      editionId: item.editionId,
      comic: item.kind == ContentKind.comic,
      text: _clean(_text),
      quote: quote,
      quoteNote: quote == null ? null : _clean(_quoteNote),
      quoteLocation: quote == null ? null : _clean(_location),
    );
    final messenger = ScaffoldMessenger.of(context);
    final posts = context.read<PostsController?>();
    try {
      final post = await context.read<FeedController>().publish(draft);
      // Citações também ficam no perfil do aparelho (compartilhar como imagem, trechos do livro).
      if (quote != null && posts != null) {
        final now = DateTime.now();
        final label = _clean(_location) ?? '';
        final from = widget.location;
        await posts.add(QuotePost(
          id: _clientId,
          itemId: item.id,
          bookTitle: item.title,
          bookAuthor: item.author,
          quote: cleanQuote(quote),
          comment: draft.quoteNote ?? draft.text,
          location: QuoteLocation(
            label: label,
            chapter: from?.chapter,
            page: from?.page,
            percent: from?.percent,
            textOffset: from?.textOffset,
          ),
          createdAt: now,
          remoteId: post.id,
          syncedAt: now,
        ));
      }
      if (mounted) Navigator.pop(context, post);
    } on BackendException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  Expanded(
                    child: Text(
                      'Novo post',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilledButton(
                    key: const Key('compose-publish'),
                    onPressed: _canPublish ? _publish : null,
                    child: _sending
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Publicar'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
                children: [
                  _BookSelector(item: _item, onTap: _pickItem),
                  const SizedBox(height: 18),
                  _Label('Comentário'),
                  _Field(
                    key: const Key('compose-text'),
                    controller: _text,
                    hint: _item == null ? 'Escolha um livro e conte o que está achando' : 'O que você está achando?',
                    minLines: 3,
                    maxLength: maxText,
                  ),
                  const SizedBox(height: 20),
                  if (!_withQuote)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: const Key('compose-add-quote'),
                        onPressed: () => setState(() => _withQuote = true),
                        icon: Icon(Icons.format_quote_rounded, color: GoalColors.pages(context)),
                        label: const Text('Adicionar citação'),
                      ),
                    )
                  else ...[
                    Row(
                      children: [
                        Icon(Icons.format_quote_rounded, color: GoalColors.pages(context)),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Citação', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                        TextButton(
                          onPressed: () => setState(() => _withQuote = false),
                          child: const Text('Remover'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: const BorderRadius.horizontal(right: Radius.circular(16)),
                        border: Border(left: BorderSide(color: GoalColors.pages(context), width: 3)),
                      ),
                      child: TextField(
                        key: const Key('compose-quote'),
                        controller: _quote,
                        minLines: 2,
                        maxLines: 8,
                        maxLength: maxQuote,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(fontFamily: serifFamily, fontStyle: FontStyle.italic, fontSize: 16, height: 1.5),
                        decoration: const InputDecoration(
                          hintText: 'Cole ou digite o trecho do livro',
                          counterText: '',
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.fromLTRB(14, 12, 14, 12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _Field(
                      key: const Key('compose-location'),
                      controller: _location,
                      hint: 'Onde está no livro, ex.: pág. 57 (opcional)',
                      maxLength: 100,
                      dense: true,
                    ),
                    const SizedBox(height: 16),
                    _Label('Seu comentário sobre a citação'),
                    _Field(
                      key: const Key('compose-quote-note'),
                      controller: _quoteNote,
                      hint: 'O que esse trecho te fez pensar? (opcional)',
                      minLines: 2,
                      maxLength: maxText,
                    ),
                    if (widget.quote == null) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Dica: no leitor, segure o dedo num trecho e toque em "Criar post" para trazer a citação pronta.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  );
}

class _Field extends StatelessWidget {
  const _Field({super.key, required this.controller, required this.hint, this.minLines = 1, this.maxLength, this.dense = false});

  final TextEditingController controller;
  final String hint;
  final int minLines;
  final int? maxLength;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      minLines: minLines,
      maxLines: dense ? 1 : 10,
      maxLength: maxLength,
      textCapitalization: TextCapitalization.sentences,
      style: dense ? const TextStyle(fontSize: 14) : null,
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        isDense: dense,
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
    );
  }
}

class _BookSelector extends StatelessWidget {
  const _BookSelector({required this.item, required this.onTap});

  final LibraryItem? item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final library = context.watch<LibraryController>();
    final item = this.item;
    final progress = item?.progress;
    return Material(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.onSurface.withValues(alpha: 0.07)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('compose-pick-book'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                height: 78,
                child: item == null
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Icon(Icons.add_rounded, color: scheme.onSurfaceVariant),
                      )
                    : BookCover(item: item, cover: library.coverFor(item)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: item == null
                    ? Text('Escolher da biblioteca', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Sobre', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            [
                              if (item.author?.isNotEmpty == true) item.author!,
                              if (progress != null) '${(progress.fraction * 100).round()}% lido',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
              ),
              Text(
                item == null ? '' : 'Trocar',
                style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
