import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../library/library_controller.dart';

class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key, required this.item, required this.filePath});

  final LibraryItem item;
  final String filePath;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  final _controller = PdfViewerController();
  late final LibraryController _library;
  late final int _initialPage;
  int _page = 1;
  int _pageCount = 0;
  List<PdfOutlineNode> _outline = const [];
  bool _chrome = true;
  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    _library = context.read<LibraryController>();
    _initialPage = (widget.item.progress?.position ?? 0) + 1;
    _page = _initialPage;
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _saveProgress();
    super.dispose();
  }

  void _saveProgress() {
    if (_pageCount == 0) return;
    _library.saveProgress(
      widget.item,
      ReadingProgress(position: _page - 1, total: _pageCount, updatedAt: DateTime.now()),
    );
  }

  void _onPageChanged(int? page) {
    if (page == null || page == _page) return;
    setState(() => _page = page);
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 800), _saveProgress);
  }

  Future<void> _onReady(PdfDocument document, PdfViewerController controller) async {
    setState(() => _pageCount = document.pages.length);
    try {
      final outline = await document.loadOutline();
      if (mounted) setState(() => _outline = outline);
    } catch (_) {}
  }

  void _goTo(int page) {
    if (page < 1 || page > _pageCount) return;
    _controller.goToPage(pageNumber: page);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _chrome
          ? AppBar(
              title: Text(widget.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (_outline.isNotEmpty)
                  IconButton(tooltip: 'Sumário', icon: const Icon(Icons.toc), onPressed: _showOutline),
                IconButton(
                  tooltip: 'Ir para a página',
                  icon: const Icon(Icons.numbers),
                  onPressed: _pageCount == 0 ? null : _askPage,
                ),
              ],
            )
          : null,
      body: PdfViewer.file(
        widget.filePath,
        controller: _controller,
        initialPageNumber: _initialPage,
        params: PdfViewerParams(
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          onViewerReady: _onReady,
          onPageChanged: _onPageChanged,
          onGeneralTap: (context, controller, details) {
            if (details.type == PdfViewerGeneralTapType.tap) {
              setState(() => _chrome = !_chrome);
              return true;
            }
            return false;
          },
          errorBannerBuilder: (context, error, stackTrace, documentRef) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text('Não foi possível abrir o PDF.\n$error', textAlign: TextAlign.center),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _chrome && _pageCount > 0
          ? BottomAppBar(
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Página anterior',
                    onPressed: _page > 1 ? () => _goTo(_page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: _pageCount > 1
                        ? Slider(
                            value: _page.clamp(1, _pageCount).toDouble(),
                            min: 1,
                            max: _pageCount.toDouble(),
                            label: '$_page',
                            onChanged: (v) => setState(() => _page = v.round()),
                            onChangeEnd: (v) => _goTo(v.round()),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Text('$_page/$_pageCount'),
                  IconButton(
                    tooltip: 'Próxima página',
                    onPressed: _page < _pageCount ? () => _goTo(_page + 1) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            )
          : null,
    );
  }

  Future<void> _askPage() async {
    final text = TextEditingController(text: '$_page');
    final page = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ir para a página'),
        content: TextField(
          controller: text,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(helperText: '1 a $_pageCount'),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(text.text)), child: const Text('Ir')),
        ],
      ),
    );
    text.dispose();
    if (page != null) _goTo(page);
  }

  void _showOutline() {
    final entries = <(PdfOutlineNode, int)>[];
    void walk(List<PdfOutlineNode> nodes, int depth) {
      for (final n in nodes) {
        entries.add((n, depth));
        walk(n.children, depth + 1);
      }
    }

    walk(_outline, 0);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (ctx, scroll) => ListView.builder(
          controller: scroll,
          itemCount: entries.length,
          itemBuilder: (ctx, i) {
            final (node, depth) = entries[i];
            final page = node.dest?.pageNumber;
            return ListTile(
              contentPadding: EdgeInsets.only(left: 16.0 + depth * 16, right: 16),
              title: Text(node.title),
              trailing: page == null ? null : Text('$page'),
              onTap: page == null
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      _goTo(page);
                    },
            );
          },
        ),
      ),
    );
  }
}
