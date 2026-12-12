import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../../core/app_settings.dart';
import '../../../core/backend_client.dart';
import '../../library/domain/book_format.dart';
import '../../profile/ui/reading_time_tracker.dart';
import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../library/library_controller.dart';
import '../widgets/page_curl.dart';
import '../widgets/reader_overlay.dart';
import '../widgets/reader_zones.dart';
import '../widgets/zoomable_page.dart';
import 'comic_archive.dart';
import 'comic_options_sheet.dart';
import 'guided/guided_overlay.dart';
import 'guided/text_popup.dart' show pageRectIn;
import 'guided/guided_steps.dart';
import 'guided/ocr_text_finder.dart';
import 'guided/page_layout.dart';
import 'guided/panel_detector.dart';

class ComicReaderScreen extends StatefulWidget {
  const ComicReaderScreen({super.key, required this.item});

  final LibraryItem item;

  @override
  State<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen> with SingleTickerProviderStateMixin {
  late final LibraryController _library;
  late final AppLifecycleListener _lifecycle;
  late LibraryItem _item;
  ComicArchive? _archive;
  PageController? _pages;
  Object? _error;
  bool _needsConversion = false;
  bool _converting = false;
  bool _chrome = false;
  bool _zoomed = false;
  int _page = 0;
  Timer? _saveDebounce;

  /// Cache das últimas páginas decodificadas.
  final _cache = <int, MemoryImage>{};

  // Leitura guiada.
  final _layouts = <(int, bool), PageLayout>{};
  final _analyzing = <(int, bool)>{};
  /// Posição na página atual (ver [guidedMove]): 0 = página limpa.
  int _step = 0;

  /// Para onde a leitura guiada está indo; o andamento fica em [_guide].
  int? _toStep;
  late final AnimationController _guide = AnimationController(vsync: this);
  double _guideTarget = 0;

  /// Swipe vertical em andamento.
  double _dragDy = 0;
  ({int pageDelta, int step})? _dragMove;

  /// Ao chegar numa página pela leitura guiada, o destaque entra depois da virada.
  Timer? _landing;

  /// Reconhecimento de texto no celular (ML Kit); fora do Android/iOS, null.
  final _ocr = OcrTextFinder();

  /// Mostra por cima da página as áreas achadas (para conferir a detecção).
  bool _showDetected = false;

  /// Último alvo visto em cada página (ver [AppSettings.guidedSpots]): o
  /// primeiro swipe para cima numa página volta direto para ele.
  Map<int, int> _spots = {};

  /// Swipe feito antes da página terminar de ser analisada: segue quando ficar pronta.
  int? _waitingPage;
  final _focus = FocusNode();
  final _curl = GlobalKey<PageCurlState>();

  @override
  void initState() {
    super.initState();
    _library = context.read<LibraryController>();
    // Sair do app (ou ele ser encerrado em segundo plano) não passa pelo
    // dispose: grava ao esconder.
    _lifecycle = AppLifecycleListener(onHide: _saveProgress);
    _item = widget.item;
    _spots = context.read<AppSettings>().guidedSpots(_item.id);
    _open();
  }

  void _open() {
    try {
      final archive = ComicArchive.open(_library.fileFor(_item).path);
      final progress = _item.progress;
      _page = progress != null && progress.total == archive.pageCount
          ? progress.position.clamp(0, archive.pageCount - 1)
          : 0;
      setState(() {
        _archive = archive;
        _pages = PageController(initialPage: _page);
        _needsConversion = false;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _precacheAround(_page);
        _analyzeAround(_page);
      });
    } on ComicNeedsConversionException {
      setState(() => _needsConversion = true);
    } catch (e) {
      setState(() => _error = e);
    }
  }

  Future<void> _convert() async {
    setState(() => _converting = true);
    final client = context.read<BackendClient>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = _library.fileFor(_item);
      final bytes = await client.convertFile('/api/conversions/cbr-to-cbz', file);
      final tmp = File(p.join(Directory.systemTemp.path, '${_item.id}.cbz'));
      await tmp.writeAsBytes(bytes, flush: true);
      _item = await _library.replaceFile(_item, tmp.path, BookFormat.cbz);
      await tmp.delete();
      _open();
    } on BackendException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Falha na conversão: $e')));
    } finally {
      if (mounted) setState(() => _converting = false);
    }
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _saveProgress();
    _lifecycle.dispose();
    _archive?.close();
    _pages?.dispose();
    _guide.dispose();
    _landing?.cancel();
    _focus.dispose();
    _ocr.close();
    super.dispose();
  }

  void _saveProgress() {
    final archive = _archive;
    if (archive == null) return;
    _library.saveProgress(
      _item,
      ReadingProgress(
        position: _page,
        total: archive.pageCount,
        percent: (_page + 1) / archive.pageCount,
        updatedAt: DateTime.now(),
      ),
    );
  }

  MemoryImage _image(int index) {
    final cached = _cache.remove(index);
    final image = cached ?? MemoryImage(_archive!.page(index));
    _cache[index] = image;
    while (_cache.length > 8) {
      _cache.remove(_cache.keys.first);
    }
    return image;
  }

  void _precacheAround(int index) {
    final archive = _archive;
    if (archive == null || !mounted) return;
    for (final i in [index + 1, index - 1, index + 2]) {
      if (i >= 0 && i < archive.pageCount) precacheImage(_image(i), context);
    }
  }

  void _onPageChanged(int index) {
    _landing?.cancel();
    _guide.stop();
    setState(() {
      _page = index;
      _zoomed = false;
      _step = 0;
      _toStep = null;
      _guide.value = 0;
      _waitingPage = null;
    });
    ReaderPageNotification(index).dispatch(context);
    _precacheAround(index);
    _analyzeAround(index);
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), _saveProgress);
  }

  void _goTo(int index, {bool animate = true}) {
    final archive = _archive;
    if (archive == null || index < 0 || index >= archive.pageCount) return;
    if (animate) {
      _pages!.animateToPage(index, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else {
      _pages!.jumpToPage(index);
    }
  }

  void _onTapUp(TapUpDetails details, double width, bool rtl) {
    switch (ReaderZones.of(details.localPosition.dx, width)) {
      case ReaderZone.previous:
        rtl ? _forward() : _backward();
      case ReaderZone.next:
        rtl ? _backward() : _forward();
      case ReaderZone.center:
        setState(() => _chrome = !_chrome);
    }
  }

  // ---------- Leitura guiada ----------
  //
  // Não é um modo separado: swipe para cima mostra o próximo texto (ou quadro)
  // e swipe para baixo o anterior. Depois do último (e antes do primeiro) há
  // um swipe que deixa só a página; o seguinte passa para a página vizinha.
  // Swipe horizontal e toques nas bordas continuam virando a página.

  AppSettings get _settings => context.read<AppSettings>();

  GuidedMode get _mode => switch (_settings.guidedStyle) {
        'panels' => GuidedMode.panels,
        'balloons' => GuidedMode.panelsAndBalloons,
        _ => GuidedMode.textPopup,
      };

  PageLayout? _layoutOf(int page) => _layouts[(page, _settings.comicRightToLeft)];

  /// Alvos da página (sem o passo "página inteira").
  List<GuidedStep> _targetsOf(int page) {
    final layout = _layoutOf(page);
    if (layout == null) return const [];
    return guidedSteps(layout, _mode).skip(1).toList();
  }

  GuidedStep? _targetAt(int page, int step) {
    final targets = _targetsOf(page);
    return step >= 1 && step <= targets.length ? targets[step - 1] : null;
  }

  /// Analisa a página atual e as vizinhas em segundo plano, para o primeiro
  /// swipe já ter os textos prontos.
  void _analyzeAround(int index) {
    for (final i in [index, index + 1, index - 1]) {
      _analyze(i);
    }
  }

  Future<void> _analyze(int page) async {
    final archive = _archive;
    if (archive == null || page < 0 || page >= archive.pageCount) return;
    final rtl = _settings.comicRightToLeft;
    final key = (page, rtl);
    if (_layouts.containsKey(key) || !_analyzing.add(key)) return;
    try {
      final bytes = archive.page(page);
      // O OCR roda no lado nativo (não bloqueia a tela); o resto, num isolate.
      final ocr = await _ocr.find(bytes);
      final layout = await _detectInIsolate(bytes, rtl, ocr);
      if (!mounted) return;
      setState(() => _layouts[key] = layout);
    } catch (e) {
      debugPrint('Falha ao analisar a página $page: $e');
      if (mounted) setState(() => _layouts[key] = PageLayout.empty);
    } finally {
      _analyzing.remove(key);
    }
    if (mounted && _waitingPage == page && page == _page) {
      setState(() => _waitingPage = null);
      _guided(true);
    }
  }

  /// Função estática: um closure dentro do método levaria o `State` junto
  /// para o isolate (e ele não pode ser enviado).
  static Future<PageLayout> _detectInIsolate(Uint8List bytes, bool rtl, List<List<NRect>>? ocr) =>
      Isolate.run(() => const PanelDetector().analyzeImageBytes(bytes, rightToLeft: rtl, ocrBlocks: ocr));

  /// Virada com a folha curvando.
  bool _canTurn(bool forward) {
    final next = _page + (forward ? 1 : -1);
    return next >= 0 && next < (_archive?.pageCount ?? 0);
  }

  void _turnNow(bool forward) => _goTo(_page + (forward ? 1 : -1), animate: false);

  void _forward() => _curl.currentState?.turn(true);

  void _backward() => _curl.currentState?.turn(false);

  /// Conclui na hora uma passagem da leitura guiada que ainda está animando.
  void _finishGuide() {
    final to = _toStep;
    if (to != null && _guideTarget == 1) {
      _step = to;
      _remember(_page, to);
    }
    _toStep = null;
    _guide.value = 0;
  }

  /// Guarda em que texto (ou quadro) da página o leitor está. Depois do último
  /// fica o último; voltar para a página limpa do começo esquece.
  void _remember(int page, int step) {
    final count = _targetsOf(page).length;
    final int? spot = step <= 0 || count == 0 ? null : step.clamp(1, count);
    if (_spots[page] == spot) return;
    if (spot == null) {
      _spots.remove(page);
    } else {
      _spots[page] = spot;
    }
    _settings.setGuidedSpot(_item.id, page, spot);
  }

  /// Para onde vai um passo da leitura guiada na página atual. Numa página
  /// limpa com um texto guardado, o swipe para cima continua de onde parou.
  ({int pageDelta, int step}) _move(bool forward) {
    final count = _targetsOf(_page).length;
    final spot = _spots[_page];
    if (forward && _step == 0 && spot != null && count > 0) {
      return (pageDelta: 0, step: spot.clamp(1, count));
    }
    return guidedMove(step: _step, count: count, forward: forward);
  }

  void _animateGuide(double target, {Duration? duration}) {
    _guideTarget = target;
    final distance = (target - _guide.value).abs();
    _guide
        .animateTo(
          target,
          duration: duration ?? Duration(milliseconds: (90 + 260 * distance).round()),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
      if (mounted) setState(_finishGuide);
    });
  }

  /// Um passo da leitura guiada sem arrastar (teclado, ou depois da análise).
  void _guided(bool forward) {
    if (_layoutOf(_page) == null) {
      setState(() => _waitingPage = _page);
      _analyze(_page);
      return;
    }
    _landing?.cancel();
    setState(_finishGuide);
    final move = _move(forward);
    if (move.pageDelta != 0) {
      _turnGuided(forward);
      return;
    }
    setState(() => _toStep = move.step);
    _animateGuide(1, duration: const Duration(milliseconds: 320));
  }

  /// Passa de página pela leitura guiada: vira a folha e, quando ela assenta,
  /// o primeiro texto (indo) ou o último (voltando) cresce do seu lugar.
  Future<void> _turnGuided(bool forward) async {
    if (!_canTurn(forward)) return;
    final curl = _curl.currentState;
    if (curl == null) return;
    await curl.turn(forward);
    if (!mounted) return;
    _landing?.cancel();
    _landing = Timer(Duration(milliseconds: forward ? 300 : 560), () {
      if (!mounted) return;
      final landing = guidedLanding(count: _targetsOf(_page).length, forward: forward);
      if (landing == 0 || _step != 0 || _toStep != null) return;
      setState(() => _toStep = landing);
      _animateGuide(1, duration: const Duration(milliseconds: 340));
    });
  }

  bool get _canGuide => _archive != null && !_zoomed;

  void _onVerticalDragStart(DragStartDetails d) {
    _landing?.cancel();
    setState(_finishGuide);
    _dragDy = 0;
    _dragMove = null;
  }

  void _onVerticalDragUpdate(DragUpdateDetails d, double height) {
    _dragDy += d.delta.dy;
    if (_dragDy == 0) return;
    final forward = _dragDy < 0; // para cima avança
    final layout = _layoutOf(_page);
    if (layout == null) return;
    final move = _move(forward);
    _dragMove = move;
    setState(() {
      if (move.pageDelta != 0) {
        _toStep = null;
        _guide.value = 0;
      } else {
        // O destaque acompanha o dedo: ¼ da tela completa a passagem.
        _toStep = move.step;
        _guide.value = (_dragDy.abs() / (height * 0.25)).clamp(0.0, 1.0);
      }
    });
  }

  void _onVerticalDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final forward = _dragDy != 0 ? _dragDy < 0 : v < 0;
    final flung = v.abs() > 450 && (v < 0) == forward;
    if (_layoutOf(_page) == null) {
      if (_dragDy.abs() > 40 || flung) _guided(forward);
      return;
    }
    final move = _dragMove;
    _dragMove = null;
    if (move == null) return;
    if (move.pageDelta != 0) {
      if (_dragDy.abs() > 48 || flung) _turnGuided(forward);
      return;
    }
    _animateGuide(_guide.value > 0.3 || flung ? 1 : 0);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final rtl = _settings.comicRightToLeft;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        rtl ? _backward() : _forward();
      case LogicalKeyboardKey.arrowLeft:
        rtl ? _forward() : _backward();
      case LogicalKeyboardKey.arrowDown:
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.pageDown:
        if (_canGuide) _guided(true);
      case LogicalKeyboardKey.arrowUp:
      case LogicalKeyboardKey.pageUp:
        if (_canGuide) _guided(false);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Volta a página para o estado limpo (sem destaque aberto).
  void _resetGuided() {
    setState(() {
      _step = 0;
      _toStep = null;
      _guide.value = 0;
    });
  }

  /// Menu do quadrinho: estilo da leitura guiada, sentido da leitura e a
  /// conferência das áreas achadas, num painel de vidro acima da ilha.
  void _showOptions() {
    final settings = _settings;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.transparent,
      elevation: 0,
      isScrollControlled: true,
      builder: (ctx) => ChangeNotifierProvider.value(
        value: settings,
        child: ComicOptionsSheet(
          showDetected: _showDetected,
          onGuidedStyle: (v) {
            settings.setGuidedStyle(v);
            _resetGuided();
          },
          onRightToLeft: (v) {
            settings.setComicRightToLeft(v);
            _resetGuided();
            _analyzeAround(_page);
          },
          onShowDetected: (v) => setState(() => _showDetected = v),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final rtl = settings.comicRightToLeft;
    final archive = _archive;

    return ReaderOverlay(
      visible: _chrome || archive == null,
      title: _item.title,
      backgroundColor: Colors.black,
      progress: archive == null
          ? null
          : ReaderPageLine(
              value: _page,
              count: archive.pageCount,
              rightToLeft: rtl,
              onSeek: (v) => _goTo(v, animate: false),
            ),
      actions: [
        if (archive != null)
          IconButton(
            tooltip: 'Opções do quadrinho',
            icon: const Icon(Icons.tune),
            onPressed: _showOptions,
          ),
      ],
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: _buildBody(archive, rtl),
      ),
    );
  }

  Widget _buildBody(ComicArchive? archive, bool rtl) {
    if (_needsConversion) {
      return _Message(
        icon: Icons.sync_alt,
        text: 'Este CBR é um arquivo RAR. Para abrir, ele precisa ser convertido para CBZ '
            'pelo servidor do Lido (uma vez só).',
        action: _converting
            ? const CircularProgressIndicator()
            : FilledButton.icon(
                onPressed: _convert,
                icon: const Icon(Icons.sync),
                label: const Text('Converter para CBZ'),
              ),
      );
    }
    if (_error != null) {
      return _Message(icon: Icons.error_outline, text: 'Não foi possível abrir o quadrinho.\n$_error');
    }
    if (archive == null) return const Center(child: CircularProgressIndicator());

    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        onTapUp: _zoomed ? null : (d) => _onTapUp(d, constraints.maxWidth, rtl),
        onVerticalDragStart: _canGuide ? _onVerticalDragStart : null,
        onVerticalDragUpdate: _canGuide ? (d) => _onVerticalDragUpdate(d, constraints.maxHeight) : null,
        onVerticalDragEnd: _canGuide ? _onVerticalDragEnd : null,
        onVerticalDragCancel: _canGuide ? () => _onVerticalDragEnd(DragEndDetails(primaryVelocity: 0)) : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageCurl(
              key: _curl,
              enabled: !_zoomed,
              rightToLeft: rtl,
              canTurn: _canTurn,
              onTurn: _turnNow,
              // A camada guiada fica dentro da folha: se a página virar com um
              // destaque aberto, ele vai junto com ela.
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: Colors.black,
                    child: PageView.builder(
                      controller: _pages,
                      reverse: rtl,
                      // Quem vira a página é o PageCurl (ou a leitura guiada).
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: archive.pageCount,
                      onPageChanged: _onPageChanged,
                      itemBuilder: (context, index) {
                        return ZoomablePage(
                          key: ValueKey(index),
                          onZoomChanged: (z) {
                            if (z == _zoomed) return;
                            setState(() {
                              _zoomed = z;
                              // Zoom com os dedos: a leitura guiada sai de cena.
                              _step = 0;
                              _toStep = null;
                              _guide.value = 0;
                            });
                          },
                          child: Image(
                            image: _image(index),
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => const Center(
                              child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  _buildGuided(),
                  if (_showDetected) _buildDetected(),
                ],
              ),
            ),
            if (_waitingPage == _page && _layoutOf(_page) == null)
              Positioned(
                right: 16,
                bottom: MediaQuery.paddingOf(context).bottom + (_chrome ? 96 : 16),
                child: const _Badge(text: 'Procurando os textos…', busy: true),
              ),
          ],
        ),
      ),
    );
  }

  /// Contornos dos alvos da página atual, numerados na ordem de leitura.
  Widget _buildDetected() {
    final layout = _layoutOf(_page);
    if (layout == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        painter: _DetectedPainter(layout, [for (final t in _targetsOf(_page)) t.popup ?? t.view]),
      ),
    );
  }

  Widget _buildGuided() {
    final layout = _layoutOf(_page);
    if (layout == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _guide,
      builder: (context, _) {
        final from = _targetAt(_page, _step);
        final to = _toStep == null ? null : _targetAt(_page, _toStep!);
        if (from == null && to == null) return const SizedBox.shrink();
        return GuidedOverlay(
          image: _image(_page),
          aspectRatio: layout.aspectRatio,
          from: from,
          to: to,
          progress: _toStep == null ? 0 : _guide.value,
        );
      },
    );
  }
}

class _DetectedPainter extends CustomPainter {
  _DetectedPainter(this.layout, this.targets);
  final PageLayout layout;
  final List<NRect> targets;

  @override
  void paint(Canvas canvas, Size size) {
    final page = pageRectIn(size, layout.aspectRatio);
    Rect toScreen(NRect r) => Rect.fromLTRB(page.left + r.left * page.width, page.top + r.top * page.height,
        page.left + r.right * page.width, page.top + r.bottom * page.height);
    final panelPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xCC2979FF);
    for (final p in layout.panels) {
      canvas.drawRect(toScreen(p.rect), panelPaint);
    }
    final targetPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFFFF1744);
    for (var i = 0; i < targets.length; i++) {
      final r = toScreen(targets[i]);
      canvas.drawRect(r, targetPaint);
      final label = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(color: Colors.white, fontSize: 11, backgroundColor: Color(0xFFFF1744)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, r.topLeft);
    }
  }

  @override
  bool shouldRepaint(_DetectedPainter old) => old.layout != layout || old.targets.length != targets.length;
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.busy = false});
  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) ...[
                const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                const SizedBox(width: 8),
              ],
              Text(text, style: const TextStyle(color: Colors.white, fontSize: 12)),
            ],
          ),
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white70, size: 56),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}
