import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../../../core/ui/goal_colors.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../../library/ui/book_cover.dart';

/// O trecho em serifa, com uma barra de papel velho à esquerda.
class QuoteBlock extends StatelessWidget {
  const QuoteBlock({super.key, required this.quote, this.maxLines, this.fontSize = 17});

  final String quote;
  final int? maxLines;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 3,
            decoration: BoxDecoration(color: GoalColors.pages(context), borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              '“$quote”',
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: serifFamily,
                fontSize: fontSize,
                height: 1.5,
                fontStyle: FontStyle.italic,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Linha com a capa pequena, o título, o autor e onde no livro está o trecho.
class PostBookLine extends StatelessWidget {
  const PostBookLine({super.key, required this.itemId, required this.title, this.author, this.location, this.onTap});

  final String itemId;
  final String title;
  final String? author;
  final String? location;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final library = context.watch<LibraryController?>();
    LibraryItem? item;
    for (final i in library?.items ?? const <LibraryItem>[]) {
      if (i.id == itemId) item = i;
    }
    final detail = [
      if (author != null && author!.isNotEmpty) author!,
      if (location != null && location!.isNotEmpty) location!,
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              height: 45,
              child: item != null
                  ? BookCover(item: item, cover: library!.coverFor(item))
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Icon(Icons.menu_book_outlined, size: 16, color: scheme.onSurfaceVariant),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "agora", "há 5 min", "há 3 h", "ontem", "há 4 dias", "12 de nov.".
String relativeTime(DateTime date, {DateTime? now}) {
  now ??= DateTime.now();
  final diff = now.difference(date);
  if (diff.inMinutes < 1) return 'agora';
  if (diff.inMinutes < 60) return 'há ${diff.inMinutes} min';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  final days = today.difference(day).inDays;
  if (days == 0) return 'há ${diff.inHours} h';
  if (days == 1) return 'ontem';
  if (days < 7) return 'há $days dias';
  const months = ['jan.', 'fev.', 'mar.', 'abr.', 'mai.', 'jun.', 'jul.', 'ago.', 'set.', 'out.', 'nov.', 'dez.'];
  final base = '${date.day} de ${months[date.month - 1]}';
  return date.year == now.year ? base : '$base ${date.year}';
}
