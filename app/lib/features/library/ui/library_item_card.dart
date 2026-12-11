import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../domain/book_format.dart';
import '../domain/library_item.dart';
import 'book_cover.dart';

class LibraryItemCard extends StatelessWidget {
  const LibraryItemCard({super.key, required this.item, required this.cover, required this.onTap, this.onLongPress});

  final LibraryItem item;
  final File? cover;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Fração lida (0 a 1), ou null se nunca foi aberto. Hoje vem de [LibraryItem.progress].
  double? get progress => item.progress?.fraction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = this.progress;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AspectRatio(aspectRatio: 2 / 3, child: BookCover(item: item, cover: cover)),
            ),
          ),
          const SizedBox(height: 12),
          // Espaço sempre reservado para as capas ficarem alinhadas na grade.
          SizedBox(
            height: 5,
            child: progress != null && progress > 0 ? FloatingProgressBar(value: progress) : null,
          ),
          const SizedBox(height: 10),
          Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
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
