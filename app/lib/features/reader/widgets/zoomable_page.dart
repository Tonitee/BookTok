import 'package:material_ui/material_ui.dart';

/// Página com pinça para zoom e toque duplo para ampliar no ponto tocado.
class ZoomablePage extends StatefulWidget {
  const ZoomablePage({super.key, required this.child, required this.onZoomChanged});

  final Widget child;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<ZoomablePage> with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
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
    _animateTo(
      Matrix4.identity()
        ..translateByDouble(-pos.dx * (scale - 1), -pos.dy * (scale - 1), 0, 1)
        ..scaleByDouble(scale, scale, 1, 1),
    );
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
        child: SizedBox.expand(child: widget.child),
      ),
    );
  }
}
