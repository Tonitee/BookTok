import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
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
      appBar: AppBar(
        title: const Text('Catálogo'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(120),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              children: [
                SearchBar(
                  controller: _query,
                  hintText: 'Título, autor ou série',
                  leading: const Icon(Icons.search),
                  elevation: const WidgetStatePropertyAll(0),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  trailing: [
                    IconButton(
                      tooltip: 'Buscar',
                      onPressed: _loading ? null : _search,
                      icon: const Icon(Icons.arrow_forward),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<CatalogKind>(
                    segments: const [
                      ButtonSegment(value: CatalogKind.book, label: Text('Livros'), icon: Icon(Icons.menu_book_outlined)),
                      ButtonSegment(
                        value: CatalogKind.comic,
                        label: Text('Quadrinhos'),
                        icon: Icon(Icons.auto_stories_outlined),
                      ),
                    ],
                    selected: {_kind},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) {
                      setState(() => _kind = s.first);
                      _search();
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          for (final s in failing)
            MaterialBanner(
              content: Text(s.message ?? '${s.source} indisponível'),
              leading: const Icon(Icons.info_outline),
              actions: const [SizedBox.shrink()],
            ),
          Expanded(child: _results()),
        ],
      ),
    );
  }

  Widget _results() {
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
    return GridView.builder(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        childAspectRatio: 0.5,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
      ),
      itemCount: _items.length + (_loading ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _items.length) return const Center(child: CircularProgressIndicator());
        final item = _items[i];
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => CatalogItemScreen(initial: item)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Hero(
                  tag: 'catalog-${item.id}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CatalogCover(url: item.thumbnailUrl ?? item.coverUrl, title: item.title, kind: item.kind),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
              Text(
                [
                  if (item.authors.isNotEmpty) item.authors.first else ?item.publisher,
                  if (item.year != null) '${item.year}',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                item.source,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
        );
      },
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
