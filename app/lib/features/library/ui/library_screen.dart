import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../profile/profile_controller.dart';
import '../../profile/ui/daily_goal_card.dart';
import '../../reader/reader_launcher.dart';
import '../domain/library_item.dart';
import '../library_controller.dart';
import 'item_details_sheet.dart';
import 'library_item_card.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key, this.onOpenProfile});

  /// Abre a aba de perfil (toque no cartão da meta diária).
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LibraryController>();
    final items = controller.visibleItems;
    final hasProfile = context.watch<ProfileController?>() != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Biblioteca'),
        actions: [
          PopupMenuButton<LibrarySort>(
            tooltip: 'Ordenar',
            icon: const Icon(Icons.sort),
            initialValue: controller.sort,
            onSelected: controller.setSort,
            itemBuilder: (_) => const [
              PopupMenuItem(value: LibrarySort.recent, child: Text('Adicionados recentemente')),
              PopupMenuItem(value: LibrarySort.lastRead, child: Text('Lidos recentemente')),
              PopupMenuItem(value: LibrarySort.title, child: Text('Título (A-Z)')),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(120),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              children: [
                SearchBar(
                  hintText: 'Buscar por título ou autor',
                  leading: const Icon(Icons.search),
                  onChanged: controller.setQuery,
                  elevation: const WidgetStatePropertyAll(0),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<LibraryFilter>(
                    segments: const [
                      ButtonSegment(value: LibraryFilter.all, label: Text('Todos')),
                      ButtonSegment(
                        value: LibraryFilter.books,
                        label: Text('Livros'),
                        icon: Icon(Icons.menu_book_outlined),
                      ),
                      ButtonSegment(
                        value: LibraryFilter.comics,
                        label: Text('Quadrinhos'),
                        icon: Icon(Icons.auto_stories_outlined),
                      ),
                    ],
                    selected: {controller.filter},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => controller.setFilter(s.first),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      // Sobe o botão acima do menu flutuante da tela principal.
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: FloatingActionButton.extended(
          onPressed: controller.importing ? null : () => _import(context),
          icon: controller.importing
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.add),
          label: Text(controller.importing ? 'Importando…' : 'Importar'),
        ),
      ),
      body: Column(
        children: [
          if (hasProfile) DailyGoalCard(onTap: onOpenProfile),
          Expanded(
            child: _SwipeBetweenFilters(
              filter: controller.filter,
              onChanged: controller.setFilter,
              child: _body(context, controller, items),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, LibraryController controller, List<LibraryItem> items) {
    return switch ((controller.loading, controller.totalCount, items.length)) {
        (true, _, _) => const Center(child: CircularProgressIndicator()),
        (_, 0, _) => const _EmptyLibrary(),
        (_, _, 0) => const Center(child: Text('Nada encontrado com esses filtros.')),
        _ => GridView.builder(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 96 + MediaQuery.paddingOf(context).bottom),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              childAspectRatio: 0.5,
              crossAxisSpacing: 20,
              mainAxisSpacing: 24,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) => LibraryItemCard(
              item: items[i],
              cover: controller.coverFor(items[i]),
              onTap: () => openReader(context, items[i]),
              onLongPress: () => showItemDetails(context, items[i]),
            ),
          ),
      };
  }

  Future<void> _import(BuildContext context) async {
    final controller = context.read<LibraryController>();
    final messenger = ScaffoldMessenger.of(context);
    final summary = await controller.pickAndImport();
    if (summary.isEmpty) return;

    final parts = <String>[
      if (summary.added > 0) '${summary.added} ${summary.added == 1 ? 'arquivo importado' : 'arquivos importados'}',
      if (summary.duplicates > 0) '${summary.duplicates} já ${summary.duplicates == 1 ? 'estava' : 'estavam'} na biblioteca',
      if (summary.failed.isNotEmpty) 'falha em: ${summary.failed.join(', ')}',
    ];
    messenger.showSnackBar(SnackBar(content: Text(parts.join(' · '))));
  }
}

/// Arrastar para o lado troca o filtro: Todos ⇄ Livros ⇄ Quadrinhos, com a
/// grade deslizando na direção do gesto.
class _SwipeBetweenFilters extends StatefulWidget {
  const _SwipeBetweenFilters({required this.filter, required this.onChanged, required this.child});

  final LibraryFilter filter;
  final ValueChanged<LibraryFilter> onChanged;
  final Widget child;

  @override
  State<_SwipeBetweenFilters> createState() => _SwipeBetweenFiltersState();
}

class _SwipeBetweenFiltersState extends State<_SwipeBetweenFilters> {
  static const _minVelocity = 250.0;
  static const _minDistance = 48.0;

  double _dragged = 0;

  /// 1 quando o filtro avançou (conteúdo entra pela direita), -1 quando voltou.
  int _direction = 1;

  @override
  void didUpdateWidget(_SwipeBetweenFilters old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter) {
      _direction = widget.filter.index > old.filter.index ? 1 : -1;
    }
  }

  void _onEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final forward = velocity < -_minVelocity || (velocity.abs() < _minVelocity && _dragged < -_minDistance);
    final back = velocity > _minVelocity || (velocity.abs() < _minVelocity && _dragged > _minDistance);
    _dragged = 0;
    const filters = LibraryFilter.values;
    final i = widget.filter.index;
    if (forward && i < filters.length - 1) widget.onChanged(filters[i + 1]);
    if (back && i > 0) widget.onChanged(filters[i - 1]);
  }

  @override
  Widget build(BuildContext context) {
    final current = ValueKey(widget.filter);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _dragged = 0,
      onHorizontalDragUpdate: (d) => _dragged += d.primaryDelta ?? 0,
      onHorizontalDragEnd: _onEnd,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            // A grade nova entra pelo lado do gesto; a antiga sai pelo outro.
            final incoming = child.key == current;
            final from = Offset((incoming ? 1.0 : -1.0) * _direction, 0);
            return SlideTransition(
              position: Tween(begin: from, end: Offset.zero).animate(animation),
              child: child,
            );
          },
          layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
          child: KeyedSubtree(key: current, child: widget.child),
        ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.local_library_outlined, size: 72, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Sua biblioteca está vazia', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Toque em "Importar" para adicionar livros (PDF, EPUB) e quadrinhos (CBZ, CBR). Toque num item para ler e segure para ver detalhes.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
