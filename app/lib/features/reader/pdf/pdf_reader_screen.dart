import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../library/library_controller.dart';
import '../widgets/reader_overlay.dart';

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
  late final AppLifecycleListener _lifecycle;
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
    // Sair do app (ou ele ser encerrado em segundo plano) não passa pelo
    // dispose: grava ao esconder.
    _lifecycle = AppLifecycleListener(onHide: _saveProgress);
    _initialPage = (widget.item.progress?.position ?? 0) + 1;
    _page = _initialPage;
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _saveProgress();
    _lifecycle.dispose();
    super.dispose();
  }

  void _saveProgress() {
    if (_pageCount == 0) return;
    _library.saveProgress(
      widget.item,
      ReadingProgress(
        position: _page - 1,
        total: _pageCount,
        percent: _page / _pageCount,
        updatedAt: DateTime.now(),
      ),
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
    final ready = _pageCount > 0;
    return ReaderOverlay(
      visible: _chrome,
      title: widget.item.title,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      progress: ready
          ? ReaderPageLine(value: _page - 1, count: _pageCount, onSeek: (v) => _goTo(v + 1))
          : null,
      actions: [
        if (_outline.isNotEmpty) IconButton(tooltip: 'Sumário', icon: const Icon(Icons.toc), onPressed: _showOutline),
        IconButton(
          tooltip: 'Ir para a página',
          icon: const Icon(Icons.numbers),
          onPressed: ready ? _askPage : null,
        ),
      ],
      child: PdfViewer.file(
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
