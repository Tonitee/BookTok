import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../../library/domain/book_format.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../../library/ui/book_cover.dart';

/// Escolhe qualquer item da biblioteca para o post (busca + Todos/Livros/Quadrinhos).
class PickLibraryItemScreen extends StatefulWidget {
  const PickLibraryItemScreen({super.key, this.selectedId});

  final String? selectedId;

  @override
  State<PickLibraryItemScreen> createState() => _PickLibraryItemScreenState();
}

class _PickLibraryItemScreenState extends State<PickLibraryItemScreen> {
  String _query = '';
  ContentKind? _kind;

  static String _norm(String s) => s.toLowerCase().trim();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final library = context.watch<LibraryController>();
    final q = _norm(_query);
    final items = [
      for (final i in library.items)
        if ((_kind == null || i.kind == _kind) &&
            (q.isEmpty || _norm(i.title).contains(q) || _norm(i.author ?? '').contains(q)))
          i,
    ]..sort((a, b) => (b.progress?.updatedAt ?? b.addedAt).compareTo(a.progress?.updatedAt ?? a.addedAt));
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip: 'Voltar',
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Escolher da biblioteca',
                      style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
              child: PillSearchField(hint: 'Buscar por título ou autor', onChanged: (v) => setState(() => _query = v)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
              child: GlassSegmentedSelector<ContentKind?>(
                segments: const [
                  GlassSegment(value: null, label: 'Todos'),
                  GlassSegment(value: ContentKind.book, label: 'Livros'),
                  GlassSegment(value: ContentKind.comic, label: 'Quadrinhos'),
                ],
                selected: _kind,
                onChanged: (k) => setState(() => _kind = k),
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          library.items.isEmpty
                              ? 'Sua biblioteca está vazia. Importe um livro ou quadrinho primeiro.'
                              : 'Nada encontrado.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: scheme.onSurface.withValues(alpha: 0.07)),
                      itemBuilder: (context, i) => _ItemRow(
                        item: items[i],
                        selected: items[i].id == widget.selectedId,
                        onTap: () => Navigator.pop(context, items[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.selected, required this.onTap});

  final LibraryItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final library = context.read<LibraryController>();
    final progress = item.progress;
    final status = progress == null
        ? 'Não iniciado'
        : progress.finished || progress.fraction >= 0.99
        ? 'Lido'
        : '${(progress.fraction * 100).round()}% lido';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            SizedBox(width: 44, height: 66, child: BookCover(item: item, cover: library.coverFor(item))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    [if (item.author?.isNotEmpty == true) item.author!, status].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_rounded, color: scheme.primary),
          ],
        ),
      ),
    );
  }
}
