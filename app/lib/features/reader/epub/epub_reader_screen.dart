import 'dart:async';

import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/app_settings.dart';
import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../library/library_controller.dart';
import 'epub_document.dart';

class EpubReaderScreen extends StatefulWidget {
  const EpubReaderScreen({super.key, required this.item, required this.filePath});

  final LibraryItem item;
  final String filePath;

  @override
  State<EpubReaderScreen> createState() => _EpubReaderScreenState();
}

class _EpubReaderScreenState extends State<EpubReaderScreen> {
  final _scroll = ScrollController();
  final _htmlKey = GlobalKey<HtmlWidgetState>();
  late final LibraryController _library;

  EpubDocument? _doc;
  Object? _error;
  int _chapter = 0;
  bool _chrome = true;
  Timer? _saveDebounce;

  /// Posição a restaurar depois que o capítulo terminar de renderizar.
  double? _pendingOffset;
  String? _pendingAnchor;

  @override
  void initState() {
    super.initState();
    _library = context.read<LibraryController>();
    _scroll.addListener(_onScroll);
    _open();
  }

  Future<void> _open() async {
    try {
      final doc = await EpubDocument.open(widget.filePath);
      final progress = widget.item.progress;
      setState(() {
        _doc = doc;
        if (progress != null && progress.total == doc.chapterCount) {
          _chapter = progress.position.clamp(0, doc.chapterCount - 1);
          _pendingOffset = progress.offset;
        }
      });
      _restorePosition();
    } catch (e) {
      setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _saveProgress();
    _scroll.dispose();
    super.dispose();
  }

  double get _offsetFraction {
    if (!_scroll.hasClients) return 0;
    final max = _scroll.position.maxScrollExtent;
    return max <= 0 ? 1 : (_scroll.offset / max).clamp(0, 1);
  }

  void _onScroll() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(seconds: 1), _saveProgress);
  }

  void _saveProgress() {
    final doc = _doc;
    if (doc == null) return;
    _library.saveProgress(
      widget.item,
      ReadingProgress(position: _chapter, total: doc.chapterCount, offset: _offsetFraction, updatedAt: DateTime.now()),
    );
  }

  /// O HTML pode ser montado de forma assíncrona, então tenta por alguns
  /// quadros até o conteúdo ter altura.
  Future<void> _restorePosition() async {
    for (var i = 0; i < 20 && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!_scroll.hasClients) continue;
      final anchor = _pendingAnchor;
      if (anchor != null) {
        final found = await _htmlKey.currentState?.scrollToAnchor(anchor) ?? false;
        if (found) {
          _pendingAnchor = null;
          return;
        }
        continue;
      }
      final offset = _pendingOffset;
      if (offset == null) return;
      final max = _scroll.position.maxScrollExtent;
      if (max > 0 || i > 5) {
        _scroll.jumpTo(max * offset);
        _pendingOffset = null;
        return;
      }
    }
    _pendingAnchor = null;
    _pendingOffset = null;
  }

  void _goToChapter(int index, {double offset = 0, String? anchor}) {
    final doc = _doc!;
    if (index < 0 || index >= doc.chapterCount) return;
    setState(() {
      _chapter = index;
      _pendingOffset = offset;
      _pendingAnchor = anchor;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _restorePosition();
    _saveProgress();
  }

  void _goToHref(String href) {
    final doc = _doc!;
    final index = doc.chapterIndexOf(href);
    if (index == null) return;
    final anchor = href.contains('#') ? href.substring(href.indexOf('#') + 1) : null;
    _goToChapter(index, anchor: anchor);
  }

  bool _onTapUrl(String url) {
    if (url.contains('://') || url.startsWith('mailto:')) return false;
    _goToHref(_doc!.resolveLink(_chapter, url));
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final colors = _ReaderColors.of(settings.readerTheme);
    final doc = _doc;

    return Theme(
      data: Theme.of(context).copyWith(scaffoldBackgroundColor: colors.background),
      child: Scaffold(
        appBar: _chrome
            ? AppBar(
                backgroundColor: colors.bar,
                foregroundColor: colors.text,
                title: Text(widget.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                actions: [
                  if (doc != null && doc.toc.isNotEmpty)
                    IconButton(tooltip: 'Sumário', icon: const Icon(Icons.toc), onPressed: () => _showToc(doc)),
                  IconButton(tooltip: 'Aparência', icon: const Icon(Icons.text_fields), onPressed: _showAppearance),
                ],
              )
            : null,
        body: switch ((doc, _error)) {
          (_, final Object e) => Center(child: Text('Não foi possível abrir o EPUB.\n$e', textAlign: TextAlign.center)),
          (null, _) => const Center(child: CircularProgressIndicator()),
          (final EpubDocument d, _) => GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _chrome = !_chrome),
            child: SafeArea(
              child: Scrollbar(
                controller: _scroll,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          HtmlWidget(
                            d.chapterHtml(_chapter),
                            key: _htmlKey,
                            textStyle: TextStyle(fontSize: 18 * settings.fontScale, height: 1.6, color: colors.text),
                            onTapUrl: _onTapUrl,
                          ),
                          const SizedBox(height: 32),
                          if (_chapter < d.chapterCount - 1)
                            Center(
                              child: OutlinedButton.icon(
                                onPressed: () => _goToChapter(_chapter + 1),
                                icon: const Icon(Icons.navigate_next),
                                label: const Text('Próximo capítulo'),
                              ),
                            )
                          else
                            Center(
                              child: Text('Fim', style: TextStyle(color: colors.text)),
                            ),
                          const SizedBox(height: 48),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        },
        bottomNavigationBar: _chrome && doc != null ? _bottomBar(doc, colors) : null,
      ),
    );
  }

  Widget _bottomBar(EpubDocument doc, _ReaderColors colors) {
    return BottomAppBar(
      color: colors.bar,
      child: IconTheme.merge(
        data: IconThemeData(color: colors.text),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.text),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Capítulo anterior',
                onPressed: _chapter > 0 ? () => _goToChapter(_chapter - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: doc.chapterCount > 1
                    ? Slider(
                        value: _chapter.toDouble(),
                        max: (doc.chapterCount - 1).toDouble(),
                        divisions: doc.chapterCount - 1,
                        label: 'Capítulo ${_chapter + 1}',
                        onChanged: (v) => _goToChapter(v.round()),
                      )
                    : const SizedBox.shrink(),
              ),
              Text('${_chapter + 1}/${doc.chapterCount}'),
              IconButton(
                tooltip: 'Próximo capítulo',
                onPressed: _chapter < doc.chapterCount - 1 ? () => _goToChapter(_chapter + 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showToc(EpubDocument doc) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (ctx, scroll) => ListView.builder(
          controller: scroll,
          itemCount: doc.toc.length,
          itemBuilder: (ctx, i) {
            final entry = doc.toc[i];
            final current = doc.chapterIndexOf(entry.href) == _chapter;
            return ListTile(
              contentPadding: EdgeInsets.only(left: 16.0 + entry.depth * 16, right: 16),
              title: Text(entry.title),
              selected: current,
              onTap: () {
                Navigator.pop(ctx);
                _goToHref(entry.href);
              },
            );
          },
        ),
      ),
    );
  }

  void _showAppearance() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) =>
          ChangeNotifierProvider.value(value: context.read<AppSettings>(), child: const _AppearanceSheet()),
    );
  }
}

class _AppearanceSheet extends StatelessWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Text('Tamanho do texto'),
                const Spacer(),
                IconButton(
                  onPressed: () => settings.setFontScale(settings.fontScale - 0.1),
                  icon: const Icon(Icons.text_decrease),
                ),
                Text('${(settings.fontScale * 100).round()}%'),
                IconButton(
                  onPressed: () => settings.setFontScale(settings.fontScale + 0.1),
                  icon: const Icon(Icons.text_increase),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<ReaderTheme>(
              segments: const [
                ButtonSegment(value: ReaderTheme.light, label: Text('Claro')),
                ButtonSegment(value: ReaderTheme.sepia, label: Text('Sépia')),
                ButtonSegment(value: ReaderTheme.dark, label: Text('Escuro')),
              ],
              selected: {settings.readerTheme},
              onSelectionChanged: (s) => settings.setReaderTheme(s.first),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReaderColors {
  const _ReaderColors(this.background, this.bar, this.text);
  final Color background;
  final Color bar;
  final Color text;

  static _ReaderColors of(ReaderTheme theme) => switch (theme) {
    ReaderTheme.light => const _ReaderColors(Color(0xFFFFFFFF), Color(0xFFF3F0F7), Color(0xFF1C1B1F)),
    ReaderTheme.sepia => const _ReaderColors(Color(0xFFF4ECD8), Color(0xFFEADFC6), Color(0xFF5B4636)),
    ReaderTheme.dark => const _ReaderColors(Color(0xFF121212), Color(0xFF1E1E1E), Color(0xFFE0E0E0)),
  };
}
