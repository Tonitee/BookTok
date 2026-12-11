import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../data/catalog_api.dart';
import '../data/catalog_models.dart';
import 'catalog_cover.dart';
import 'catalog_item_screen.dart';

/// Busca de livros e quadrinhos nas APIs públicas, via backend.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  CatalogKind _kind = CatalogKind.book;
  final List<CatalogItem> _items = [];
  List<CatalogSourceStatus> _sources = const [];
  String? _error;
  bool _loading = false;
  bool _hasMore = false;
  int _page = 1;
  String _lastQuery = '';

  CatalogApi get _api => CatalogApi(context.read<BackendClient>());

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_hasMore && !_loading && _scroll.position.extentAfter < 400) _search(more: true);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _search({bool more = false}) async {
    final q = more ? _lastQuery : _query.text.trim();
    if (q.length < 2) return;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _items.clear();
        _page = 1;
        _lastQuery = q;
      }
    });
    try {
      final result = await _api.search(q, _kind, page: more ? _page + 1 : 1);
      if (!mounted) return;
      setState(() {
        if (more) _page++;
        final known = _items.map((i) => i.id).toSet();
        _items.addAll(result.items.where((i) => known.add(i.id)));
        _sources = result.sources;
        _hasMore = result.items.isNotEmpty;
      });
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final failing = _sources.where((s) => !s.ok).toList();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ScreenHeader(title: 'Catálogo'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: PillSearchField(
                controller: _query,
                hint: 'Título, autor ou série',
                onSubmitted: (_) => _search(),
                trailing: IconButton(
                  tooltip: 'Buscar',
                  onPressed: _loading ? null : _search,
                  icon: const Icon(Icons.arrow_forward),
                ),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: _results(failing)),
                  Positioned(
                    left: 20,
                    right: 20,
                    top: 12,
                    child: GlassSegmentedSelector<CatalogKind>(
                      segments: const [
                        GlassSegment(value: CatalogKind.book, label: 'Livros'),
                        GlassSegment(value: CatalogKind.comic, label: 'Quadrinhos'),
                      ],
                      selected: _kind,
                      onChanged: (kind) {
                        setState(() => _kind = kind);
                        _search();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Fonte fora do ar: uma linha discreta acima dos resultados.
  Widget _sourceNotice(CatalogSourceStatus s) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
      child: Row(
        children: [
          Container(width: 6, height: 6, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFD9902F))),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.message ?? '${s.source} indisponível',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _results(List<CatalogSourceStatus> failing) {
    if (_error != null) {
      return _Info(icon: Icons.cloud_off, text: '$_error\n\nConfira o endereço do servidor em Configurações.');
    }
    if (_items.isEmpty && _loading) return const Center(child: CircularProgressIndicator());
    if (_items.isEmpty) {
      return _Info(
        icon: Icons.travel_explore,
        text: _lastQuery.isEmpty
            ? 'Busque livros e quadrinhos na Open Library, Google Books e Comic Vine.'
            : 'Nada encontrado para "$_lastQuery".',
      );
    }
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: GlassSurface.selectorBand + 4)),
        for (final s in failing) SliverToBoxAdapter(child: _sourceNotice(s)),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 110 + MediaQuery.paddingOf(context).bottom),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              childAspectRatio: 0.48,
              crossAxisSpacing: 22,
              mainAxisSpacing: 26,
            ),
            itemCount: _items.length + (_loading ? 1 : 0),
            itemBuilder: (context, i) {
              if (i >= _items.length) return const Center(child: CircularProgressIndicator());
              final item = _items[i];
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => CatalogItemScreen(initial: item)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: Hero(
                            tag: 'catalog-${item.id}',
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 8))],
                              ),
                              child: ClipRRect(
                                borderRadius: const BorderRadius.horizontal(left: Radius.circular(2), right: Radius.circular(5)),
                                child: CatalogCover(url: item.thumbnailUrl ?? item.coverUrl, title: item.title, kind: item.kind),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700, height: 1.25),
                    ),
                    Text(
                      [
                        if (item.authors.isNotEmpty) item.authors.first else ?item.publisher,
                        if (item.year != null) '${item.year}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    Text(item.source, style: theme.textTheme.labelSmall?.copyWith(color: muted.withValues(alpha: 0.8))),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 64, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16),
              Text(text, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
}
