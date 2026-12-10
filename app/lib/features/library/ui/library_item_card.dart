import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../domain/book_format.dart';
import '../domain/library_item.dart';

class LibraryItemCard extends StatelessWidget {
  const LibraryItemCard({super.key, required this.item, required this.cover, required this.onTap, this.onLongPress});

  final LibraryItem item;
  final File? cover;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CoverImage(item: item, cover: cover),
                ),
                Positioned(top: 6, right: 6, child: FormatBadge(format: item.format)),
                if (item.progress != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
                      child: LinearProgressIndicator(value: item.progress!.fraction, minHeight: 4),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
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
