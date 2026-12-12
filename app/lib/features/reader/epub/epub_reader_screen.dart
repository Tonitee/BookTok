import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/app_settings.dart';
import '../../../core/ui/glass.dart';
import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../profile/ui/reading_time_tracker.dart';
import '../../library/library_controller.dart';
import '../../posts/domain/quote_post.dart';
import '../../posts/ui/create_post_sheet.dart';
import '../../posts/ui/share_post.dart';
import '../widgets/page_curl.dart';
import '../widgets/quote_selection.dart';
import '../widgets/selectable_text_layout.dart';
import '../widgets/reader_overlay.dart';
import '../widgets/reader_zones.dart';
import 'epub_document.dart';
import 'pagination.dart';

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
  final _contentKey = GlobalKey();
  final _focus = FocusNode();
  final _curl = GlobalKey<PageCurlState>();
  final _pageKey = GlobalKey();
  late final LibraryController _library;

  EpubDocument? _doc;
  Object? _error;
  int _chapter = 0;
  bool _chrome = true;
  Timer? _saveDebounce;

  // Paginação do capítulo atual: início (em pixels) de cada página.
  List<double> _starts = const [0];
  double _contentHeight = 0;
  double _pageHeight = 0;
  int _page = 0;
  bool _measureScheduled = false;

  /// Onde o leitor está no capítulo. É a fonte da verdade: toda vez que o
  /// capítulo é medido de novo (o HTML terminou de montar, uma imagem
  /// carregou, a fonte mudou, a tela girou) a página é recalculada a partir
  /// daqui, em vez de a partir de pixels que já não valem.
  _Position _position = const _Position();
  String? _pendingAnchor;

  /// Só grava depois que o usuário navegou; abrir e fechar não pode apagar
  /// a posição salva.
  bool _moved = false;
  late final AppLifecycleListener _lifecycle;

  String? _html;
  int _htmlChapter = -1;

  /// Trecho selecionado com o toque longo (para criar um post).
  QuoteSelection? _selection;

  /// Faixa visível da página, nas coordenadas da página (para a seleção).
  Rect _visibleRect = Rect.zero;

  @override
  void initState() {
    super.initState();
    _library = context.read<LibraryController>();
    // Sair do app (ou ele ser encerrado em segundo plano) não passa pelo
    // dispose: grava ao esconder.
    _lifecycle = AppLifecycleListener(onHide: _saveProgress);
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
          _position = _Position(text: progress.textOffset, fraction: progress.offset);
        }
      });
    } catch (e) {
      setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _saveProgress();
    _lifecycle.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _saveProgress() {
    final doc = _doc;
    if (doc == null || !_moved) return;
    var position = _position;
    if (position.last) position = _positionOfPage(_page) ?? const _Position();
    // Fim da página atual: chegar à última página do livro conta como 100%.
    final end = _contentHeight <= 0
        ? 1.0
        : (_page + 1 < _starts.length ? _starts[_page + 1] / _contentHeight : 1.0).clamp(0.0, 1.0);
    _library.saveProgress(
      widget.item,
      ReadingProgress(
        position: _chapter,
        total: doc.chapterCount,
        offset: position.fraction,
        textOffset: position.text,
        percent: doc.bookFraction(_chapter, end),
        updatedAt: DateTime.now(),
      ),
    );
  }

  /// Posição do topo da [page] na medição atual.
  _Position? _positionOfPage(int page) {
    final box = _contentKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || _starts.isEmpty) return null;
    final y = _starts[page.clamp(0, _starts.length - 1)];
    final height = box.size.height;
    return _Position(text: textOffsetAt(box, y), fraction: height <= 0 ? 0 : (y / height).clamp(0.0, 1.0));
  }

  /// O usuário foi para outro lugar: essa passa a ser a posição.
  void _markMoved() {
    _position = _positionOfPage(_page) ?? _position;
    _moved = true;
    ReaderPageNotification('$_chapter:$_page').dispatch(context);
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 800), _saveProgress);
  }

  /// HTML do capítulo atual, montado uma vez por capítulo (as imagens vêm
  /// embutidas em base64, refazer a cada build custa caro).
  String _chapterHtml(EpubDocument doc) {
    if (_htmlChapter != _chapter || _html == null) {
      _html = doc.chapterHtml(_chapter);
      _htmlChapter = _chapter;
    }
    return _html!;
  }

  // ---------- Paginação ----------

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (mounted) _measure();
    });
  }

  /// Mede o capítulo renderizado e recalcula as páginas, mantendo o leitor
  /// no mesmo trecho (ou indo para a posição pendente).
  void _measure() {
    final box = _contentKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || _pageHeight <= 0) return;
    final height = box.size.height;
    final starts = pageStarts(collectSpans(box), height, _pageHeight);

    final position = _position;
    int page;
    if (height <= 0) {
      page = 0;
    } else if (position.last) {
      page = starts.length - 1;
    } else {
      final y = position.text == null ? null : yForTextOffset(box, position.text!);
      page = pageAt(starts, y ?? position.fraction * height);
    }

    final changed = !listEquals(starts, _starts) || page != _page || height != _contentHeight;
    _contentHeight = height;
    if (changed) setState(() => _starts = starts);
    _showPage(page);

    final anchor = _pendingAnchor;
    if (anchor != null && height > 0) {
      _pendingAnchor = null;
      _goToAnchor(anchor);
    }
    if (height > 0 && !(_chapterReady?.isCompleted ?? true)) _chapterReady!.complete();
  }

  Future<void> _goToAnchor(String anchor) async {
    final found = await _htmlKey.currentState?.scrollToAnchor(anchor) ?? false;
    if (!mounted) return;
    if (!found || !_scroll.hasClients) {
      // O HTML pode ainda estar montando: tenta de novo na próxima medição.
      _pendingAnchor ??= anchor;
      return;
    }
    _showPage(pageAt(_starts, _scroll.offset));
    _markMoved();
  }

  void _showPage(int page) {
    page = page.clamp(0, _starts.length - 1);
    if (page != _page) {
      setState(() {
        _page = page;
        _selection = null;
      });
    }
    if (_scroll.hasClients && _scroll.offset != _starts[page]) _scroll.jumpTo(_starts[page]);
  }

  void _goToPage(int page) {
    _showPage(page);
    _markMoved();
  }

  void _next() {
    final doc = _doc;
    if (doc == null) return;
    if (_page < _starts.length - 1) {
      _goToPage(_page + 1);
    } else if (_chapter < doc.chapterCount - 1) {
      _goToChapter(_chapter + 1);
    }
  }

  void _previous() {
    if (_doc == null) return;
    if (_page > 0) {
      _goToPage(_page - 1);
    } else if (_chapter > 0) {
      _goToChapter(_chapter - 1, last: true);
    }
  }

  void _goToChapter(int index, {String? anchor, bool last = false}) {
    final doc = _doc!;
    if (index < 0 || index >= doc.chapterCount) return;
    setState(() {
      _selection = null;
      _chapter = index;
      _page = 0;
      _starts = const [0];
      _position = last ? const _Position(last: true) : const _Position(text: 0);
      _pendingAnchor = anchor;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _moved = true;
    _scheduleSave();
  }

  void _goToHref(String href) {
    final doc = _doc!;
    final index = doc.chapterIndexOf(href);
    if (index == null) return;
    final anchor = href.contains('#') ? href.substring(href.indexOf('#') + 1) : null;
    if (index == _chapter && anchor != null) {
      _goToAnchor(anchor);
    } else {
      _goToChapter(index, anchor: anchor);
    }
  }

  bool _onTapUrl(String url) {
    if (url.contains('://') || url.startsWith('mailto:')) return false;
    _goToHref(_doc!.resolveLink(_chapter, url));
    return true;
  }

  bool _canTurn(bool forward) {
    final doc = _doc;
    if (doc == null) return false;
    return forward
        ? _page < _starts.length - 1 || _chapter < doc.chapterCount - 1
        : _page > 0 || _chapter > 0;
  }

  /// Completa quando o capítulo novo estiver medido e na página certa.
  Completer<void>? _chapterReady;

  /// Troca a página sem animação (o PageCurl anima por cima). Se mudar de
  /// capítulo, espera ele ser montado e medido.
  Future<void> _turnNow(bool forward) {
    final chapter = _chapter;
    forward ? _next() : _previous();
    if (_chapter == chapter) return Future.value();
    final ready = _chapterReady = Completer<void>();
    return ready.future.timeout(const Duration(milliseconds: 1500), onTimeout: () {});
  }

  /// Vira com a animação da folha.
  void _turn(bool forward) => _curl.currentState?.turn(forward);

  /// Só os cantos viram a página; tocar no resto mostra/esconde os controles.
  void _onTapUp(TapUpDetails details, double width) {
    if (_selection != null) return setState(() => _selection = null);
    switch (ReaderZones.of(details.localPosition.dx, width)) {
      case ReaderZone.previous:
        _turn(false);
      case ReaderZone.next:
        _turn(true);
      case ReaderZone.center:
        setState(() => _chrome = !_chrome);
    }
  }

  // ---------- Seleção de trechos ----------

  void _onLongPressStart(LongPressStartDetails d) {
    final host = _pageKey.currentContext?.findRenderObject();
    final content = _contentKey.currentContext?.findRenderObject();
    if (host is! RenderBox || content is! RenderBox) return;
    final layout = ParagraphTextLayout.of(host: host, content: content, visible: _visibleRect);
    final selection = QuoteSelection.start(layout, host.globalToLocal(d.globalPosition));
    if (selection == null) return;
    HapticFeedback.selectionClick();
    setState(() => _selection = selection);
  }

  void _onLongPressMove(LongPressMoveUpdateDetails d) {
    final sel = _selection;
    final host = _pageKey.currentContext?.findRenderObject();
    if (sel == null || !sel.dragging || host is! RenderBox) return;
    setState(() => _selection = sel.extendTo(host.globalToLocal(d.globalPosition)));
  }

  void _onLongPressEnd(LongPressEndDetails d) {
    final sel = _selection;
    if (sel != null && sel.dragging) setState(() => _selection = sel.settled());
  }

  Future<void> _createPost(String quote) async {
    final doc = _doc;
    final sel = _selection;
    if (doc == null || sel == null) return;
    // Como na barra da biblioteca: quanto do livro foi lido até o fim desta página.
    final end = _contentHeight <= 0
        ? 1.0
        : (_page + 1 < _starts.length ? _starts[_page + 1] / _contentHeight : 1.0).clamp(0.0, 1.0);
    final percent = doc.bookFraction(_chapter, end);
    final location = QuoteLocation(
      label: 'Capítulo ${_chapter + 1} · ${(percent * 100).round()}%',
      chapter: _chapter,
      percent: percent,
      textOffset: sel.range.start,
    );
    setState(() => _selection = null);
    final post = await showCreatePostSheet(context, item: widget.item, quote: quote, location: location);
    if (post != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Post publicado no seu perfil'),
          action: SnackBarAction(label: 'Compartilhar', onPressed: () => openPostShare(context, post)),
        ),
      );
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
    final settings = context.watch<AppSettings>();
    final colors = _ReaderColors.of(settings.readerTheme);
    final doc = _doc;

    return Theme(
      data: Theme.of(context).copyWith(scaffoldBackgroundColor: colors.background),
      child: ReaderOverlay(
        visible: _chrome,
        title: widget.item.title,
        backgroundColor: colors.background,
        style: ReaderOverlayStyle(background: colors.bar.withValues(alpha: 0.6), foreground: colors.text),
        progress: doc == null
            ? null
            : ReaderPageLine(value: _page, count: _starts.length, semanticLabel: 'Página do capítulo', onSeek: _goToPage),
        actions: [
          if (doc != null && doc.toc.isNotEmpty)
            IconButton(tooltip: 'Sumário', icon: const Icon(Icons.toc), onPressed: () => _showToc(doc)),
          IconButton(tooltip: 'Aparência', icon: const Icon(Icons.text_fields), onPressed: _showAppearance),
        ],
        child: switch ((doc, _error)) {
          (_, final Object e) => Center(child: Text('Não foi possível abrir o EPUB.\n$e', textAlign: TextAlign.center)),
          (null, _) => const Center(child: CircularProgressIndicator()),
          (final EpubDocument d, _) => Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            child: _pages(d, settings, colors),
          ),
        },
      ),
    );
  }

  Widget _pages(EpubDocument doc, AppSettings settings, _ReaderColors colors) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final insets = MediaQuery.paddingOf(context);
        final top = insets.top + 32;
        final bottom = insets.bottom + 40;
        final pageHeight = constraints.maxHeight - top - bottom;
        if (pageHeight != _pageHeight) _pageHeight = pageHeight;
        _scheduleMeasure();

        final start = _starts[_page.clamp(0, _starts.length - 1)];
        final visible = _page + 1 < _starts.length ? _starts[_page + 1] - start : pageHeight;
        final muted = colors.text.withValues(alpha: 0.5);

        _visibleRect = Rect.fromLTWH(0, top, constraints.maxWidth, visible.clamp(0, pageHeight > 0 ? pageHeight : 0));
        final selection = _selection;

        final page = GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (d) => _onTapUp(d, constraints.maxWidth),
          // Segurar o dedo sobre o texto seleciona um trecho para virar post.
          onLongPressStart: _onLongPressStart,
          onLongPressMoveUpdate: _onLongPressMove,
          onLongPressEnd: _onLongPressEnd,
          child: Stack(
            key: _pageKey,
            children: [
              Positioned(
                top: top,
                left: 0,
                right: 0,
                height: pageHeight > 0 ? pageHeight : 0,
                child: ClipRect(
                  clipper: _TopClipper(visible),
                  child: NotificationListener<SizeChangedLayoutNotification>(
                    onNotification: (_) {
                      _scheduleMeasure();
                      return true;
                    },
                    child: SingleChildScrollView(
                      controller: _scroll,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizeChangedLayoutNotifier(
                                child: KeyedSubtree(
                                  key: _contentKey,
                                  child: HtmlWidget(
                                    _chapterHtml(doc),
                                    key: _htmlKey,
                                    textStyle: TextStyle(
                                      fontSize: 18 * settings.fontScale,
                                      height: 1.6,
                                      color: colors.text,
                                    ),
                                    onTapUrl: _onTapUrl,
                                  ),
                                ),
                              ),
                              // Folga para a última página poder ir ao topo.
                              SizedBox(height: pageHeight > 0 ? pageHeight : 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: insets.bottom + 12,
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: muted, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Capítulo ${_chapter + 1} de ${doc.chapterCount}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('${_page + 1} de ${_starts.length}'),
                    ],
                  ),
                ),
              ),
              if (selection != null)
                Positioned.fill(
                  child: QuoteSelectionLayer(
                    selection: selection,
                    color: _selectionColor,
                    onChanged: (s) => setState(() => _selection = s),
                    onDismiss: () => setState(() => _selection = null),
                    onCreatePost: _createPost,
                  ),
                ),
            ],
          ),
        );
        return PageCurl(
          key: _curl,
          enabled: selection == null,
          verticalSwipe: true,
          canTurn: _canTurn,
          onTurn: _turnNow,
          paperColor: colors.background,
          child: ColoredBox(color: colors.background, child: page),
        );
      },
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
      // Painel de vidro flutuando acima da ilha do leitor; o texto continua visível.
      backgroundColor: Colors.transparent,
      barrierColor: Colors.transparent,
      elevation: 0,
      builder: (ctx) =>
          ChangeNotifierProvider.value(value: context.read<AppSettings>(), child: const _AppearanceSheet()),
    );
  }
}

/// Realce dos trechos selecionados (lilás, como a meta de tempo).
const _selectionColor = Color(0xFF8E7CF0);

class _AppearanceSheet extends StatelessWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final label = theme.textTheme.bodySmall?.copyWith(color: muted);
    return SafeArea(
      child: Padding(
        // Fica logo acima da ilha de controles do leitor.
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
        child: GlassSurface(
          borderRadius: BorderRadius.circular(28),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tema', style: label),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final (i, t) in ReaderTheme.values.indexed) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: _ThemeSwatch(theme: t, selected: settings.readerTheme == t)),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Text('Tamanho do texto · ${(settings.fontScale * 100).round()}%', style: label),
                Row(
                  children: [
                    Text('A', style: TextStyle(fontFamily: serifFamily, fontSize: 13, color: scheme.onSurface)),
                    Expanded(
                      child: Slider(
                        value: settings.fontScale.clamp(0.7, 2.0),
                        min: 0.7,
                        max: 2.0,
                        divisions: 13,
                        onChanged: settings.setFontScale,
                      ),
                    ),
                    Text('A', style: TextStyle(fontFamily: serifFamily, fontSize: 22, color: scheme.onSurface)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Amostra de um tema do leitor: a cor da página com o nome em serifa.
class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({required this.theme, required this.selected});

  final ReaderTheme theme;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = _ReaderColors.of(theme);
    final scheme = Theme.of(context).colorScheme;
    final name = switch (theme) {
      ReaderTheme.light => 'Claro',
      ReaderTheme.sepia => 'Sépia',
      ReaderTheme.dark => 'Escuro',
    };
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: () => context.read<AppSettings>().setReaderTheme(theme),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? scheme.primary : scheme.onSurface.withValues(alpha: 0.12),
              width: selected ? 2 : 1,
            ),
          ),
          child: Text(
            name,
            style: TextStyle(
              fontFamily: serifFamily,
              fontSize: 14,
              color: colors.text,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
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

/// Mostra só a parte de cima, até [height]: esconde a linha que já é da
/// próxima página.
class _TopClipper extends CustomClipper<Rect> {
  const _TopClipper(this.height);

  final double height;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width, height.clamp(0, size.height));

  @override
  bool shouldReclip(_TopClipper old) => old.height != height;
}

/// Lugar dentro de um capítulo: o caractere no topo da página ([text]) e,
/// para capítulos sem texto (só imagens), a fração da altura ([fraction]).
/// [last] é "a última página", usado ao voltar do capítulo seguinte.
class _Position {
  const _Position({this.text, this.fraction = 0, this.last = false});

  final int? text;
  final double fraction;
  final bool last;
}
