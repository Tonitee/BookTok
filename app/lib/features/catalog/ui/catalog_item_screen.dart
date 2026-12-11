import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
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
    final muted = theme.colorScheme.onSurfaceVariant;
    final item = _item;
    final bottom = MediaQuery.paddingOf(context).bottom;
    // Uma linha discreta de fatos: ano · páginas · editora · categoria.
    final facts = [
      if (item.year != null) '${item.year}',
      if (item.pageCount != null) '${item.pageCount} páginas',
      if (item.issueCount != null) '${item.issueCount} edições',
      if (item.publisher != null) item.publisher!,
      if (item.categories.isNotEmpty) item.categories.first,
    ];
    final extra = <(String, String)>[
      if (item.isbn != null) ('ISBN', item.isbn!),
      if (item.language != null) ('Idioma', item.language!),
    ];

    return Scaffold(
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(26, MediaQuery.paddingOf(context).top + 36, 26, bottom + 110),
            children: [
              Center(
                child: SizedBox(
                  width: 180,
                  height: 270,
                  child: Hero(
                    tag: 'catalog-${item.id}',
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 40, offset: Offset(0, 22))],
                      ),
                      child: ClipRRect(
                        borderRadius: const BorderRadius.horizontal(left: Radius.circular(2), right: Radius.circular(5)),
                        child: CatalogCover(url: item.coverUrl ?? item.thumbnailUrl, title: item.title, kind: item.kind),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                item.title,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
              ),
              if (item.subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    item.subtitle!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(fontFamily: serifFamily, color: muted),
                  ),
                ),
              if (item.authors.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    item.authors.join(', '),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(color: muted),
                  ),
                ),
              if (facts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    facts.join(' · '),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted, letterSpacing: 0.2),
                  ),
                ),
              const SizedBox(height: 22),
              if (_loading)
                const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
              else
                Text(
                  item.description ?? 'Sem descrição.',
                  style: theme.textTheme.bodyLarge?.copyWith(fontFamily: serifFamily, height: 1.65, fontSize: 15),
                ),
              for (final (label, value) in extra)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '$label  ', style: TextStyle(color: muted)),
                        TextSpan(text: value),
                      ],
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
          // Embaixo, como no leitor: botão de voltar e a ilha com a fonte.
          Positioned(
            left: 16,
            right: 16,
            bottom: bottom + 20,
            child: Row(
              children: [
                GlassIconButton(
                  size: 56,
                  tooltip: 'Voltar',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GlassSurface(
                    child: SizedBox(
                      height: 56,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(item.source, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                            ),
                            if (item.externalUrl != null)
                              FilledButton.icon(
                                onPressed: () =>
                                    launchUrl(Uri.parse(item.externalUrl!), mode: LaunchMode.externalApplication),
                                icon: const Icon(Icons.open_in_new, size: 18),
                                label: const Text('Ver na fonte'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
