import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/backend_client.dart';
import '../data/catalog_api.dart';
import '../data/catalog_models.dart';
import 'catalog_cover.dart';

/// Detalhes de um item. Mostra o que veio na busca e completa com a consulta
/// de detalhes (descrição, autores).
class CatalogItemScreen extends StatefulWidget {
  const CatalogItemScreen({super.key, required this.initial});

  final CatalogItem initial;

  @override
  State<CatalogItemScreen> createState() => _CatalogItemScreenState();
}

class _CatalogItemScreenState extends State<CatalogItemScreen> {
  late CatalogItem _item = widget.initial;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final detail = await CatalogApi(context.read<BackendClient>()).item(widget.initial.id);
      if (mounted) setState(() => _item = _merge(widget.initial, detail));
    } on BackendException {
      // Fica com os dados da busca.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Os detalhes nem sempre trazem tudo que a busca trouxe (ex.: editora).
  static CatalogItem _merge(CatalogItem a, CatalogItem b) => CatalogItem(
        id: a.id,
        source: a.source,
        kind: a.kind,
        title: b.title.isNotEmpty ? b.title : a.title,
        subtitle: b.subtitle ?? a.subtitle,
        authors: b.authors.isNotEmpty ? b.authors : a.authors,
        year: b.year ?? a.year,
        publisher: b.publisher ?? a.publisher,
        description: b.description ?? a.description,
        pageCount: b.pageCount ?? a.pageCount,
        issueCount: b.issueCount ?? a.issueCount,
        categories: b.categories.isNotEmpty ? b.categories : a.categories,
        language: b.language ?? a.language,
        isbn: b.isbn ?? a.isbn,
        coverUrl: b.coverUrl ?? a.coverUrl,
        thumbnailUrl: b.thumbnailUrl ?? a.thumbnailUrl,
        externalUrl: b.externalUrl ?? a.externalUrl,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = _item;
    final facts = <(String, String)>[
      if (item.authors.isNotEmpty) (item.authors.length > 1 ? 'Autores' : 'Autor', item.authors.join(', ')),
      if (item.publisher != null) ('Editora', item.publisher!),
      if (item.year != null) ('Ano', '${item.year}'),
      if (item.pageCount != null) ('Páginas', '${item.pageCount}'),
      if (item.issueCount != null) ('Edições', '${item.issueCount}'),
      if (item.isbn != null) ('ISBN', item.isbn!),
      if (item.language != null) ('Idioma', item.language!),
      ('Fonte', item.source),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: SizedBox(
              width: 200,
              height: 300,
              child: Hero(
                tag: 'catalog-${item.id}',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CatalogCover(url: item.coverUrl ?? item.thumbnailUrl, title: item.title, kind: item.kind),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(item.title, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
          if (item.subtitle != null)
            Text(item.subtitle!, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  for (final (label, value) in facts)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 90, child: Text(label, style: theme.textTheme.labelLarge)),
                          Expanded(child: SelectableText(value)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (item.categories.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final c in item.categories) Chip(label: Text(c))],
            ),
          ],
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
          else if (item.description != null)
            Text(item.description!, style: theme.textTheme.bodyLarge)
          else
            Text('Sem descrição.', style: theme.textTheme.bodyMedium),
          if (item.externalUrl != null) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(item.externalUrl!), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new),
              label: Text('Ver em ${item.source}'),
            ),
          ],
        ],
      ),
    );
  }
}
