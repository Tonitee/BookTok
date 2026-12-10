import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../../core/app_settings.dart';
import '../../../core/backend_client.dart';
import '../../library/domain/book_format.dart';
import '../../library/domain/library_item.dart';
import '../../library/domain/reading_progress.dart';
import '../../library/library_controller.dart';
import 'comic_archive.dart';

class ComicReaderScreen extends StatefulWidget {
  const ComicReaderScreen({super.key, required this.item});

  final LibraryItem item;

  @override
  State<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen> {
  late final LibraryController _library;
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

  @override
  void initState() {
    super.initState();
    _library = context.read<LibraryController>();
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
      WidgetsBinding.instance.addPostFrameCallback((_) => _precacheAround(_page));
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
    _archive?.close();
    _pages?.dispose();
    super.dispose();
  }

  void _saveProgress() {
    final archive = _archive;
    if (archive == null) return;
    _library.saveProgress(
      _item,
      ReadingProgress(position: _page, total: archive.pageCount, updatedAt: DateTime.now()),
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
      _goTo(rtl ? _page + 1 : _page - 1);
    } else if (x > 0.7) {
      _goTo(rtl ? _page - 1 : _page + 1);
    } else {
      setState(() => _chrome = !_chrome);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final rtl = settings.comicRightToLeft;
    final archive = _archive;

    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: _chrome || archive == null
          ? AppBar(
              backgroundColor: Colors.black54,
              foregroundColor: Colors.white,
              title: Text(_item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (archive != null)
                  IconButton(
                    tooltip: rtl ? 'Direita para a esquerda' : 'Esquerda para a direita',
                    icon: Icon(rtl ? Icons.format_textdirection_r_to_l : Icons.format_textdirection_l_to_r),
                    onPressed: () => settings.setComicRightToLeft(!rtl),
                  ),
              ],
            )
          : null,
      body: _buildBody(archive, rtl),
      bottomNavigationBar: _chrome && archive != null ? _bottomBar(archive, rtl) : null,
    );
  }

  Widget _buildBody(ComicArchive? archive, bool rtl) {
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
        onTapUp: _zoomed ? null : (d) => _onTapUp(d, constraints.maxWidth, rtl),
        child: PageView.builder(
          controller: _pages,
          reverse: rtl,
          physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
          itemCount: archive.pageCount,
          onPageChanged: _onPageChanged,
          itemBuilder: (context, index) => _ZoomablePage(
            key: ValueKey(index),
            image: _image(index),
            onZoomChanged: (z) {
              if (z != _zoomed) setState(() => _zoomed = z);
            },
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(ComicArchive archive, bool rtl) {
    return BottomAppBar(
      color: Colors.black54,
      child: Row(
        children: [
          Text('${_page + 1}/${archive.pageCount}', style: const TextStyle(color: Colors.white)),
          Expanded(
            child: archive.pageCount > 1
                ? Directionality(
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Slider(
                      value: _page.toDouble(),
                      max: (archive.pageCount - 1).toDouble(),
                      divisions: archive.pageCount - 1,
                      label: '${_page + 1}',
                      onChanged: (v) => _goTo(v.round(), animate: false),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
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
