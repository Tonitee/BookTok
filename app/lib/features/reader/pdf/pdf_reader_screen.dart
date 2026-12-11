import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../library/library_controller.dart';
import '../../profile/ui/reading_time_tracker.dart';
import '../widgets/page_curl.dart';
import '../widgets/reader_overlay.dart';
import '../widgets/zoomable_page.dart';

class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key, required this.item, required this.filePath});

  final LibraryItem item;
  final String filePath;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

/// Uma página por vez, virando com a folha curvando (como os livros), com
/// pinça/toque duplo para zoom.
class _PdfReaderScreenState extends State<PdfReaderScreen> {
  late final LibraryController _library;
  late final AppLifecycleListener _lifecycle;
  final _curl = GlobalKey<PageCurlState>();
  final _focus = FocusNode();
  PdfDocument? _document;
  int _page = 1;
  int _pageCount = 0;
  List<PdfOutlineNode> _outline = const [];
  bool _chrome = true;
  bool _zoomed = false;
  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    _library = context.read<LibraryController>();
    // Sair do app (ou ele ser encerrado em segundo plano) não passa pelo
    // dispose: grava ao esconder.
    _lifecycle = AppLifecycleListener(onHide: _saveProgress);
    _page = (widget.item.progress?.position ?? 0) + 1;
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _saveProgress();
    _focus.dispose();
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

  void _onDocument(PdfDocument document) {
    if (identical(document, _document)) return;
    _document = document;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      setState(() {
        _pageCount = document.pages.length;
        _page = _page.clamp(1, _pageCount);
      });
      try {
        final outline = await document.loadOutline();
        if (mounted) setState(() => _outline = outline);
      } catch (_) {}
    });
  }

  void _goTo(int page) {
    if (page < 1 || page > _pageCount || page == _page) return;
    setState(() {
      _page = page;
      _zoomed = false;
    });
    ReaderPageNotification(page).dispatch(context);
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 800), _saveProgress);
  }

  bool _canTurn(bool forward) {
    final next = _page + (forward ? 1 : -1);
    return next >= 1 && next <= _pageCount;
  }

  void _turn(bool forward) => _curl.currentState?.turn(forward);

  void _onTapUp(TapUpDetails details, double width) {
    final x = details.localPosition.dx / width;
    if (x < 0.3 && !_zoomed) {
      _turn(false);
    } else if (x > 0.7 && !_zoomed) {
      _turn(true);
    } else {
      setState(() => _chrome = !_chrome);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
      case LogicalKeyboardKey.pageDown:
      case LogicalKeyboardKey.space:
        _turn(true);
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.pageUp:
        _turn(false);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final ready = _pageCount > 0;
    final background = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ReaderOverlay(
      visible: _chrome,
      title: widget.item.title,
      backgroundColor: background,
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
      child: PdfDocumentViewBuilder.file(
        widget.filePath,
        loadingBuilder: (context) => const Center(child: CircularProgressIndicator()),
        errorBuilder: (context, error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text('Não foi possível abrir o PDF.\n$error', textAlign: TextAlign.center),
          ),
        ),
        builder: (context, document) {
          if (document == null) return const Center(child: CircularProgressIndicator());
          _onDocument(document);
          return Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            child: _pages(document, background),
          );
        },
      ),
    );
  }

  Widget _pages(PdfDocument document, Color background) {
    final count = document.pages.length;
    final current = _page.clamp(1, count);
    Widget pageView(int n) => Padding(
      padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 8, 8, MediaQuery.paddingOf(context).bottom + 8),
      child: PdfPageView(key: ValueKey(n), document: document, pageNumber: n),
    );
    return LayoutBuilder(
      builder: (context, constraints) => PageCurl(
        key: _curl,
        enabled: !_zoomed,
        canTurn: _canTurn,
        onTurn: (forward) => _goTo(_page + (forward ? 1 : -1)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onTapUp(d, constraints.maxWidth),
          child: ColoredBox(
            color: background,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // As vizinhas ficam montadas (invisíveis) para já estarem
                // renderizadas quando a folha virar.
                for (final n in [current - 1, current + 1, current])
                  if (n >= 1 && n <= count)
                    Offstage(
                      key: ValueKey(n),
                      offstage: n != current,
                      child: ZoomablePage(
                        onZoomChanged: (z) {
                          if (n == _page && z != _zoomed) setState(() => _zoomed = z);
                        },
                        child: pageView(n),
                      ),
                    ),
              ],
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
