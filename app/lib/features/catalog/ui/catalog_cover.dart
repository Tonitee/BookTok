import 'package:material_ui/material_ui.dart';

import '../data/catalog_models.dart';

/// Capa remota com placeholder enquanto carrega ou se falhar.
class CatalogCover extends StatelessWidget {
  const CatalogCover({super.key, required this.url, required this.title, required this.kind});

  final String? url;
  final String title;
  final CatalogKind kind;

  @override
  Widget build(BuildContext context) {
    final placeholder = _placeholder(context);
    if (url == null) return placeholder;
    return Image.network(
      url!,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (context, child, progress) => progress == null ? child : placeholder,
    );
  }

  Widget _placeholder(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final comic = kind == CatalogKind.comic;
    return Container(
      color: comic ? scheme.tertiaryContainer : scheme.primaryContainer,
      padding: const EdgeInsets.all(12),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(comic ? Icons.auto_stories : Icons.menu_book, size: 36),
          const SizedBox(height: 8),
          Text(title, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
