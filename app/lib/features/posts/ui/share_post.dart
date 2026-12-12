import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/ui/glass.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../../library/ui/book_cover.dart';
import '../../profile/profile_controller.dart';
import '../domain/quote_post.dart';
import '../../../app/app_info.dart';

/// Abre a prévia da imagem do post, com o botão de compartilhar.
Future<void> openPostShare(BuildContext context, QuotePost post) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PostShareScreen(post: post)));

/// Cores do cartão compartilhado.
enum ShareCardStyle {
  light('Claro', Color(0xFFF7F3EC), Color(0xFF1E1B18), Color(0xFF6F675E), Color(0xFFC9A96E)),
  sepia('Sépia', Color(0xFFF1E6CF), Color(0xFF4A3828), Color(0xFF7C6650), Color(0xFFB08A4E)),
  dark('Escuro', Color(0xFF15131A), Color(0xFFF1ECE4), Color(0xFFA69F96), Color(0xFFE6D2A8));

  const ShareCardStyle(this.label, this.background, this.text, this.muted, this.accent);

  final String label;
  final Color background;
  final Color text;
  final Color muted;
  final Color accent;
}

/// Tamanho lógico do cartão; com [ShareCard.pixelRatio] dá 1080 × 1350 (4:5, feed do Instagram).
const shareCardSize = Size(360, 450);

/// O cartão da imagem: trecho grande em serifa, comentário opcional e o livro.
class ShareCard extends StatelessWidget {
  const ShareCard({
    super.key,
    required this.post,
    required this.style,
    this.item,
    this.cover,
    this.author,
    this.showComment = true,
  });

  static const pixelRatio = 3.0;

  final QuotePost post;
  final ShareCardStyle style;
  final LibraryItem? item;
  final File? cover;

  /// Nome de quem postou (assina o comentário).
  final String? author;
  final bool showComment;

  static String _shorten(String quote, int max) {
    if (quote.length <= max) return quote;
    final cut = quote.substring(0, max);
    final space = cut.lastIndexOf(' ');
    return '${(space > max * 0.7 ? cut.substring(0, space) : cut).trimRight()}…';
  }

  @override
  Widget build(BuildContext context) {
    final comment = showComment ? post.comment : null;
    final budget = comment == null ? 520 : 380;
    final quote = _shorten(post.quote, budget);
    final fontSize = switch (quote.length) {
      < 90 => 24.0,
      < 180 => 20.0,
      < 300 => 17.0,
      _ => 15.0,
    };
    final detail = [
      if (post.bookAuthor != null && post.bookAuthor!.isNotEmpty) post.bookAuthor!,
      if (post.location.label.isNotEmpty) post.location.label,
    ].join(' · ');

    return SizedBox.fromSize(
      size: shareCardSize,
      child: ColoredBox(
        color: style.background,
        child: DefaultTextStyle(
          style: TextStyle(color: style.text, fontFamily: serifFamily, decoration: TextDecoration.none),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(30, 26, 30, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        '“',
                        style: TextStyle(fontSize: 64, height: 1, color: style.accent, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        appName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: style.muted.withValues(alpha: 0.8),
                        ),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // Quantas linhas do trecho cabem, deixando espaço para o comentário.
                      var commentSpace = 0.0;
                      if (comment != null) {
                        final base = DefaultTextStyle.of(context).style;
                        double measure(String text, TextStyle style, int maxLines) {
                          final painter = TextPainter(
                            text: TextSpan(text: text, style: base.merge(style)),
                            maxLines: maxLines,
                            ellipsis: '…',
                            textDirection: TextDirection.ltr,
                            textScaler: MediaQuery.textScalerOf(context),
                          )..layout(maxWidth: constraints.maxWidth);
                          final h = painter.height;
                          painter.dispose();
                          return h;
                        }

                        commentSpace =
                            16 + measure(_shorten(comment, 160), const TextStyle(fontSize: 13, height: 1.4), 3);
                        if (author != null && author!.isNotEmpty) {
                          commentSpace += 4 + measure('— $author', const TextStyle(fontSize: 12), 1);
                        }
                      }
                      final lines = ((constraints.maxHeight - commentSpace) / (fontSize * 1.45)).floor().clamp(1, 14);
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              quote,
                              maxLines: lines,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: fontSize, height: 1.45, fontStyle: FontStyle.italic),
                            ),
                            if (comment != null) ...[
                              const SizedBox(height: 16),
                              Text(
                                _shorten(comment, 160),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, height: 1.4, color: style.muted),
                              ),
                              if (author != null && author!.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '— $author',
                                    maxLines: 1,
                                    style: TextStyle(fontSize: 12, color: style.muted, fontWeight: FontWeight.w700),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Container(width: 36, height: 2, color: style.accent),
                const SizedBox(height: 14),
                Row(
                  children: [
                    SizedBox(
                      width: 36,
                      height: 54,
                      child: item != null
                          ? BookCover(item: item!, cover: cover)
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                color: style.accent.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            post.bookTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.2),
                          ),
                          if (detail.isNotEmpty)
                            Text(
                              detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: style.muted),
                            ),
                        ],
                      ),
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

/// Prévia da imagem do post: escolhe as cores, se mostra o comentário, e
/// compartilha a imagem (1080 × 1350) pelo menu do sistema.
class PostShareScreen extends StatefulWidget {
  const PostShareScreen({super.key, required this.post});

  final QuotePost post;

  @override
  State<PostShareScreen> createState() => _PostShareScreenState();
}

class _PostShareScreenState extends State<PostShareScreen> {
  final _boundary = GlobalKey();
  ShareCardStyle _style = ShareCardStyle.light;
  bool _showComment = true;
  bool _busy = false;

  Future<File?> _render() async {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return null;
    final image = await box.toImage(pixelRatio: ShareCard.pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'booktok-post-${widget.post.id.substring(0, 8)}.png'));
    await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return file;
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    final origin = context.findRenderObject() is RenderBox
        ? (context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero) & const Size(1, 1)
        : null;
    try {
      final file = await _render();
      if (file == null) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: '“${ShareCard._shorten(widget.post.quote, 200)}” — ${widget.post.bookTitle}',
          sharePositionOrigin: origin,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não foi possível compartilhar: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController?>();
    final profile = context.watch<ProfileController?>();
    LibraryItem? item;
    for (final i in library?.items ?? const <LibraryItem>[]) {
      if (i.id == widget.post.itemId) item = i;
    }
    final hasComment = widget.post.comment != null;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Compartilhar',
              trailing: [
                GlassIconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Fechar',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                child: Center(
                  child: FittedBox(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 8))],
                      ),
                      child: RepaintBoundary(
                        key: _boundary,
                        child: ShareCard(
                          post: widget.post,
                          style: _style,
                          item: item,
                          cover: item == null ? null : library!.coverFor(item),
                          author: profile?.name.trim(),
                          showComment: _showComment,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: GlassSegmentedSelector<ShareCardStyle>(
                segments: [for (final s in ShareCardStyle.values) GlassSegment(value: s, label: s.label)],
                selected: _style,
                onChanged: (s) => setState(() => _style = s),
              ),
            ),
            if (hasComment)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: const Text('Incluir meu comentário'),
                value: _showComment,
                onChanged: (v) => setState(() => _showComment = v),
              )
            else
              const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: FilledButton.icon(
                key: const Key('share-image'),
                onPressed: _busy ? null : _share,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                icon: _busy
                    ? SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onPrimary),
                      )
                    : const Icon(Icons.ios_share_rounded, size: 20),
                label: const Text('Compartilhar imagem'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
