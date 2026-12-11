import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/ui/cover_anchor.dart';
import '../../../core/ui/glass.dart';

import '../domain/book_format.dart';
import '../domain/library_item.dart';
import 'book_cover.dart';

/// Retângulo, em coordenadas globais, do widget dono de [key].
Rect? globalRectOf(GlobalKey key) {
  final box = key.currentContext?.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

class LibraryItemCard extends StatefulWidget {
  const LibraryItemCard({super.key, required this.item, required this.cover, required this.onTap, this.onLongPress});

  final LibraryItem item;
  final File? cover;
  /// Toque no item; recebe onde a capa está na tela (para a animação de abrir).
  final ValueChanged<Rect?> onTap;
  final VoidCallback? onLongPress;

  @override
  State<LibraryItemCard> createState() => _LibraryItemCardState();
}

class _LibraryItemCardState extends State<LibraryItemCard> {
  final _coverKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.item;
    // Fração lida (0 a 1), ou null se nunca foi aberto.
    final progress = item.progress?.fraction;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onTap(globalRectOf(_coverKey)),
      onLongPress: widget.onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AspectRatio(
                key: _coverKey,
                aspectRatio: 2 / 3,
                child: CoverAnchor(itemId: item.id, child: BookCover(item: item, cover: widget.cover)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Espaço sempre reservado para as capas ficarem alinhadas na grade.
          SizedBox(
            height: 3,
            child: progress != null && progress > 0 ? FloatingProgressBar(value: progress) : null,
          ),
          const SizedBox(height: 10),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700, height: 1.25),
          ),
          Text(
            item.author ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Capa extraída do arquivo, ou um placeholder colorido com o título.
class CoverImage extends StatelessWidget {
  const CoverImage({super.key, required this.item, required this.cover});

  final LibraryItem item;
  final File? cover;

  @override
  Widget build(BuildContext context) {
    final file = cover;
    if (file != null) {
      return Image.file(
        file,
        fit: BoxFit.cover,
        cacheWidth: 400,
        errorBuilder: (_, _, _) => _Placeholder(item: item),
      );
    }
    return _Placeholder(item: item);
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isComic = item.kind == ContentKind.comic;
    return Container(
      color: isComic ? scheme.tertiaryContainer : scheme.primaryContainer,
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isComic ? Icons.auto_stories : Icons.menu_book,
            size: 40,
            color: isComic ? scheme.onTertiaryContainer : scheme.onPrimaryContainer,
          ),
          const SizedBox(height: 12),
          Text(
            item.title,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: isComic ? scheme.onTertiaryContainer : scheme.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

class FormatBadge extends StatelessWidget {
  const FormatBadge({super.key, required this.format});

  final BookFormat format;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: scheme.surface.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(6)),
      child: Text(format.label, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.bold)),
    );
  }
}
