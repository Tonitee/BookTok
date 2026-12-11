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
import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../library/library_controller.dart';
import '../widgets/reader_overlay.dart';
import 'comic_archive.dart';
import 'guided/guided_math.dart';
import 'guided/guided_steps.dart';
import 'guided/page_layout.dart';
import 'guided/panel_detector.dart';
import 'guided/text_popup.dart';

class ComicReaderScreen extends StatefulWidget {
  const ComicReaderScreen({super.key, required this.item});

  final LibraryItem item;

  @override
  State<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen> {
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
  int _step = 0;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _library = context.read<LibraryController>();
    // Sair do app (ou ele ser encerrado em segundo plano) não passa pelo
    // dispose: grava ao esconder.
    _lifecycle = AppLifecycleListener(onHide: _saveProgress);
    _item = widget.item;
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
    _focus.dispose();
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
    setState(() {
      _page = index;
      _zoomed = false;
    });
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
    final x = details.localPosition.dx / width;
    if (x < 0.3) {
      rtl ? _forward() : _backward();
    } else if (x > 0.7) {
      rtl ? _backward() : _forward();
    } else {
      setState(() => _chrome = !_chrome);
    }
  }

  // ---------- Leitura guiada ----------

  AppSettings get _settings => context.read<AppSettings>();

  GuidedMode get _mode => switch (_settings.guidedStyle) {
        'panels' => GuidedMode.panels,
        'balloons' => GuidedMode.panelsAndBalloons,
        _ => GuidedMode.textPopup,
      };

  PageLayout? _layoutOf(int page) => _layouts[(page, _settings.comicRightToLeft)];

  List<GuidedStep> _stepsOf(int page) => guidedSteps(_layoutOf(page) ?? PageLayout.empty, _mode);

  /// Analisa a página atual e as vizinhas em segundo plano.
  void _analyzeAround(int index) {
    if (!_settings.comicGuided) return;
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
      final layout = await _detectInIsolate(bytes, rtl);
      if (!mounted) return;
      setState(() => _layouts[key] = layout);
    } catch (e) {
      debugPrint('Falha ao analisar a página $page: $e');
      if (mounted) setState(() => _layouts[key] = PageLayout.empty);
    } finally {
      _analyzing.remove(key);
    }
  }

  /// Função estática: um closure dentro do método levaria o `State` junto
  /// para o isolate (e ele não pode ser enviado).
  static Future<PageLayout> _detectInIsolate(Uint8List bytes, bool rtl) =>
      Isolate.run(() => const PanelDetector().analyzeImageBytes(bytes, rightToLeft: rtl));

  void _forward() {
    if (!_settings.comicGuided) {
      _goTo(_page + 1);
      return;
    }
    if (_step < _stepsOf(_page).length - 1) {
      setState(() => _step++);
    } else if (_page < (_archive?.pageCount ?? 0) - 1) {
      setState(() => _step = 0);
      _goTo(_page + 1, animate: false);
    }
  }

  void _backward() {
    if (!_settings.comicGuided) {
      _goTo(_page - 1);
      return;
    }
    if (_step > 0) {
      setState(() => _step--);
    } else if (_page > 0) {
      setState(() => _step = _stepsOf(_page - 1).length - 1);
      _goTo(_page - 1, animate: false);
    }
  }

  Future<void> _toggleGuided() async {
    final value = !_settings.comicGuided;
    await _settings.setComicGuided(value);
    setState(() {
      _step = 0;
      _zoomed = false;
    });
    _analyzeAround(_page);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final rtl = _settings.comicRightToLeft;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        rtl ? _backward() : _forward();
      case LogicalKeyboardKey.arrowLeft:
        rtl ? _forward() : _backward();
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.pageDown:
        _forward();
      case LogicalKeyboardKey.pageUp:
        _backward();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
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
        if (archive != null) ...[
          IconButton(
            tooltip: settings.comicGuided ? 'Desligar leitura guiada' : 'Leitura guiada (quadro a quadro)',
            isSelected: settings.comicGuided,
            icon: const Icon(Icons.center_focus_weak),
            selectedIcon: const Icon(Icons.center_focus_strong),
            onPressed: _toggleGuided,
          ),
          if (settings.comicGuided)
            PopupMenuButton<String>(
              tooltip: 'Estilo da leitura guiada',
              icon: const Icon(Icons.tune),
              initialValue: settings.guidedStyle,
              onSelected: (v) {
                settings.setGuidedStyle(v);
                setState(() => _step = 0);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'popup', child: Text('Texto em destaque')),
                PopupMenuItem(value: 'balloons', child: Text('Quadros e textos')),
                PopupMenuItem(value: 'panels', child: Text('Só quadros')),
              ],
            ),
          IconButton(
            tooltip: rtl ? 'Direita para a esquerda' : 'Esquerda para a direita',
            icon: Icon(rtl ? Icons.format_textdirection_r_to_l : Icons.format_textdirection_l_to_r),
            onPressed: () {
              settings.setComicRightToLeft(!rtl);
              setState(() => _step = 0);
              _analyzeAround(_page);
            },
          ),
        ],
      ],
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: _buildBody(archive, rtl, settings.comicGuided),
      ),
    );
  }

  Widget _buildBody(ComicArchive? archive, bool rtl, bool guided) {
    if (_needsConversion) {
      return _Message(
        icon: Icons.sync_alt,
        text: 'Este CBR é um arquivo RAR. Para abrir, ele precisa ser convertido para CBZ '
            'pelo servidor BookTok (uma vez só).',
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
        onTapUp: _zoomed && !guided ? null : (d) => _onTapUp(d, constraints.maxWidth, rtl),
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _pages,
              reverse: rtl,
              physics: _zoomed || guided ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
              itemCount: archive.pageCount,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, index) {
                if (guided) {
                  final layout = _layoutOf(index);
                  final steps = _stepsOf(index);
                  final step = index == _page ? _step.clamp(0, steps.length - 1) : 0;
                  return _GuidedPage(
                    key: ValueKey(('guided', index)),
                    image: _image(index),
                    aspectRatio: layout?.aspectRatio,
                    target: steps[step].view,
                    popup: steps[step].popup,
                  );
                }
                return _ZoomablePage(
                  key: ValueKey(index),
                  image: _image(index),
                  onZoomChanged: (z) {
                    if (z != _zoomed) setState(() => _zoomed = z);
                  },
                );
              },
            ),
            if (guided && _layoutOf(_page) == null)
              Positioned(
                right: 16,
                bottom: MediaQuery.paddingOf(context).bottom + (_chrome ? 96 : 16),
                child: const _Badge(text: 'Analisando quadros…', busy: true),
              )
            else if (guided && _chrome)
              Positioned(
                right: 16,
                top: MediaQuery.paddingOf(context).top + 72,
                child: _Badge(text: _guidedInfo()),
              ),
          ],
        ),
      ),
    );
  }

  String _guidedInfo() {
    final layout = _layoutOf(_page);
    final panels = layout?.panels.where((p) => p.rect.area < 0.9).length ?? 0;
    final steps = _stepsOf(_page).length;
    if (_mode == GuidedMode.textPopup) {
      if (steps <= 1) return 'Sem texto detectado nesta página';
      return _step == 0 ? '${steps - 1} ${steps == 2 ? 'texto' : 'textos'} nesta página' : 'texto $_step de ${steps - 1}';
    }
    return panels == 0
        ? 'Sem quadros detectados nesta página'
        : '$panels quadros · passo ${_step + 1} de $steps';
  }
}

/// Página da leitura guiada: anima o enquadramento até [target].
class _GuidedPage extends StatefulWidget {
  const _GuidedPage({super.key, required this.image, required this.aspectRatio, required this.target, this.popup});

  final ImageProvider image;

  /// Largura/altura da página; null enquanto não foi analisada.
  final double? aspectRatio;
  final NRect target;

  /// Trecho mostrado ampliado por cima da página (modo destaque).
  final NRect? popup;

  @override
  State<_GuidedPage> createState() => _GuidedPageState();
}

class _GuidedPageState extends State<_GuidedPage> with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 380))
        ..addListener(() => _transform.value = _tween!.evaluate(CurvedAnimation(parent: _anim, curve: Curves.easeInOutCubic)));
  Matrix4Tween? _tween;
  Size? _viewport;

  @override
  void didUpdateWidget(_GuidedPage old) {
    super.didUpdateWidget(old);
    if (old.target != widget.target || old.aspectRatio != widget.aspectRatio) _animate();
  }

  @override
  void dispose() {
    _anim.dispose();
    _transform.dispose();
    super.dispose();
  }

  Matrix4 _targetMatrix() {
    final viewport = _viewport;
    final aspect = widget.aspectRatio;
    if (viewport == null || aspect == null || viewport.isEmpty) return Matrix4.identity();
    return matrixForRect(widget.target, viewport, aspect);
  }

  void _animate() {
    _tween = Matrix4Tween(begin: _transform.value, end: _targetMatrix());
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (_viewport != size) {
          _viewport = size;
          // Tela girou ou mudou de tamanho: reenquadra sem animação.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _transform.value = _targetMatrix();
          });
        }
        final aspect = widget.aspectRatio;
        final popup = widget.popup;
        return Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              transformationController: _transform,
              panEnabled: false,
              scaleEnabled: false,
              minScale: 1,
              maxScale: 8,
              child: SizedBox.expand(
                child: Image(image: widget.image, fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true),
              ),
            ),
            // Escurece a página por trás do destaque.
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: popup == null ? 0 : 1,
                duration: const Duration(milliseconds: 220),
                child: const ColoredBox(color: Color(0x66000000)),
              ),
            ),
            if (popup != null && aspect != null)
              TextPopup(
                key: ValueKey(popup.toJson().join(',')),
                image: widget.image,
                viewport: size,
                aspectRatio: aspect,
                region: popup,
                padding: MediaQuery.paddingOf(context),
              ),
          ],
        );
      },
    );
  }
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

/// Página com pinça para zoom e toque duplo para ampliar no ponto tocado.
class _ZoomablePage extends StatefulWidget {
  const _ZoomablePage({super.key, required this.image, required this.onZoomChanged});

  final ImageProvider image;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<_ZoomablePage> with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
        ..addListener(() => _transform.value = _tween!.evaluate(_anim));
  Matrix4Tween? _tween;
  TapDownDetails? _doubleTapDown;

  @override
  void dispose() {
    _anim.dispose();
    _transform.dispose();
    super.dispose();
  }

  bool get _isZoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  void _animateTo(Matrix4 target) {
    _tween = Matrix4Tween(begin: _transform.value, end: target);
    _anim.forward(from: 0);
    widget.onZoomChanged(target.getMaxScaleOnAxis() > 1.01);
  }

  void _onDoubleTap() {
    if (_isZoomed) {
      _animateTo(Matrix4.identity());
      return;
    }
    final pos = _doubleTapDown?.localPosition ?? Offset.zero;
    const scale = 2.5;
    _animateTo(Matrix4.identity()
      ..translateByDouble(-pos.dx * (scale - 1), -pos.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1));
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (d) => _doubleTapDown = d,
      onDoubleTap: _onDoubleTap,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 6,
        onInteractionEnd: (_) => widget.onZoomChanged(_isZoomed),
        child: SizedBox.expand(
          child: Image(
            image: widget.image,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const Center(
              child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
            ),
          ),
        ),
      ),
    );
  }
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
