import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'page_bend.dart';

/// Virada de página com a folha inteira se curvando em 3D e seguindo o dedo,
/// como no Play Livros (desenho em page_bend.dart).
///
/// Funciona com qualquer leitor que mostre uma página por vez: no começo da
/// virada tira uma "foto" da página atual, pede ao leitor para ir para a
/// vizinha ([onTurn]) e anima a foto por cima (para a frente: a página atual
/// se enrola e revela a próxima; para trás: a anterior volta por cima da atual).
/// Se o gesto for cancelado, chama [onTurn] na direção contrária.
class PageCurl extends StatefulWidget {
  const PageCurl({
    super.key,
    required this.child,
    required this.canTurn,
    required this.onTurn,
    this.enabled = true,
    this.rightToLeft = false,
    this.paperColor = Colors.white,
    this.verticalSwipe = false,
  });

  /// A página atual (o leitor de verdade).
  final Widget child;

  /// Se dá para virar para a frente (`true`) ou para trás (`false`).
  final bool Function(bool forward) canTurn;

  /// Troca o conteúdo para a página vizinha (sem animação).
  final FutureOr<void> Function(bool forward) onTurn;

  /// Desligado (por exemplo, com zoom): arrastar não vira a página e
  /// [PageCurlState.turn] só troca a página, sem animar.
  final bool enabled;

  /// Mangá: avançar é arrastar para a direita e a página se enrola pela esquerda.
  final bool rightToLeft;

  /// Cor do verso da folha.
  final Color paperColor;

  /// Swipe vertical também vira a página (para cima avança, para baixo volta).
  /// O leitor de quadrinhos deixa desligado: lá o vertical é a leitura guiada.
  final bool verticalSwipe;

  @override
  State<PageCurl> createState() => PageCurlState();
}

enum _Phase { idle, preparing, dragging, settling }

class PageCurlState extends State<PageCurl> with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _anim = AnimationController(vsync: this)..addListener(_onTick);

  _Phase _phase = _Phase.idle;
  bool _forward = true;

  /// Folha que se mexe (a atual indo embora ou a anterior voltando).
  ui.Image? _turning;

  /// Página parada por baixo (só na volta; na ida o leitor já está por baixo).
  ui.Image? _base;
  double _pixelRatio = 1;
  Size _size = Size.zero;

  // Geometria, em coordenadas "espelhadas" (sempre como se avançar fosse para a esquerda).
  Offset _grab = Offset.zero;
  Offset _virtual = Offset.zero;

  // Gesto.
  Offset? _dragStart;
  Offset _dragLast = Offset.zero;
  Offset _virtualAtStart = Offset.zero;
  double _scale = 1;
  bool _dragEnded = false;
  double _endVelocity = 0;
  bool _rejected = false;

  // Animação.
  Offset _from = Offset.zero;
  Offset _to = Offset.zero;
  double _lift = 0;
  VoidCallback? _whenSettled;
  bool _settlingToComplete = false;

  bool get isTurning => _phase != _Phase.idle;

  @override
  void dispose() {
    _anim.dispose();
    _turning?.dispose();
    _base?.dispose();
    super.dispose();
  }

  double get _w => _size.width;
  double get _h => _size.height;
  /// Onde a borda da folha precisa chegar para ela sair toda da tela.
  double get _farX => -(_w + 1);

  Offset _mirror(Offset p) => widget.rightToLeft ? Offset(_w - p.dx, p.dy) : p;

  // ---------- API para toques e teclado ----------

  /// Vira uma página com animação (toque na borda, teclado).
  Future<void> turn(bool forward) async {
    if (!widget.canTurn(forward)) return;
    if (!widget.enabled) {
      await widget.onTurn(forward);
      return;
    }
    _fastForward();
    if (_phase != _Phase.idle) return;
    final y = _h * 0.92;
    if (!await _begin(forward, y)) return;
    _dragEnded = true;
    final target = forward ? Offset(_farX, y - _h * 0.12) : _grab;
    _settle(target, complete: true, duration: const Duration(milliseconds: 520), lift: forward ? 0 : 0.12);
  }

  // ---------- Gesto ----------

  /// Uma virada nova enquanto a anterior ainda termina: conclui a anterior na hora.
  void _fastForward() {
    if (_phase == _Phase.settling && _settlingToComplete) {
      _anim.stop();
      _finishSettle();
    }
  }

  void _onDragStart(DragStartDetails d) {
    _fastForward();
    if (_phase != _Phase.idle) {
      _dragStart = null;
      return;
    }
    _dragStart = d.localPosition;
    _dragLast = d.localPosition;
    _dragEnded = false;
    _rejected = false;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    final start = _dragStart;
    if (start == null || _rejected) return;
    _dragLast = d.localPosition;
    if (_phase == _Phase.idle) {
      final dx = _mirror(d.localPosition).dx - _mirror(start).dx;
      if (dx == 0) return;
      final forward = dx < 0;
      if (!widget.canTurn(forward)) {
        _rejected = true;
        return;
      }
      _begin(forward, _mirror(start).dy).then((ok) {
        if (!ok) return;
        _setupDrag(start);
        _follow(_dragLast);
        if (_dragEnded) _release();
      });
      return;
    }
    if (_phase == _Phase.dragging) _follow(d.localPosition);
  }

  void _onDragEnd(DragEndDetails d) {
    if (_dragStart == null) return;
    _dragStart = null;
    _dragEnded = true;
    final v = d.primaryVelocity ?? 0;
    _endVelocity = widget.rightToLeft ? -v : v;
    if (_phase == _Phase.dragging) _release();
  }

  void _setupDrag(Offset start) {
    final s = _mirror(start);
    _virtualAtStart = _virtual;
    // Escala o arrasto para que levar o dedo até a outra borda vire a página toda.
    _scale = _forward
        ? (_grab.dx - _farX) / math.max(s.dx, _w * 0.4)
        : (_grab.dx - _farX) / math.max(_w - s.dx, _w * 0.4);
    _dragStartMirrored = s;
    _phase = _Phase.dragging;
  }

  Offset _dragStartMirrored = Offset.zero;

  void _follow(Offset finger) {
    final f = _mirror(finger);
    final dx = (f.dx - _dragStartMirrored.dx) * _scale;
    final x = (_virtualAtStart.dx + dx).clamp(_farX, _grab.dx);
    setState(() => _virtual = Offset(x, f.dy));
  }

  /// 0 = folha na posição de leitura, 1 = folha virada (fora da tela).
  double get _progress => ((_grab.dx - _virtual.dx) / (_grab.dx - _farX)).clamp(0.0, 1.0);

  void _release() {
    const fling = 350.0;
    final v = _endVelocity;
    final bool complete;
    if (_forward) {
      complete = v < -fling || (v <= fling && _progress > 0.22);
    } else {
      complete = v > fling || (v >= -fling && _progress < 0.78);
    }
    final turned = Offset(_farX, _virtual.dy);
    final flat = _grab;
    _settle(_forward == complete ? turned : flat, complete: complete);
  }

  // ---------- Swipe vertical ----------

  double _verticalDy = 0;

  void _onVerticalStart(DragStartDetails d) => _verticalDy = 0;

  void _onVerticalUpdate(DragUpdateDetails d) => _verticalDy += d.delta.dy;

  void _onVerticalEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final dy = _verticalDy;
    _verticalDy = 0;
    final forward = dy != 0 ? dy < 0 : v < 0;
    final flung = v.abs() > 450 && (v < 0) == forward;
    if (dy.abs() > 48 || flung) turn(forward);
  }

  // ---------- Começo, animação e fim ----------

  ui.Image? _snapshot() {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty || box.debugNeedsPaint) return null;
    try {
      return box.toImageSync(pixelRatio: _pixelRatio);
    } catch (_) {
      return null;
    }
  }

  Future<void> _frames(int n) async {
    for (var i = 0; i < n; i++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  Future<bool> _begin(bool forward, double grabY) async {
    final current = _snapshot();
    if (current == null) {
      await widget.onTurn(forward);
      return false;
    }
    _forward = forward;
    _grab = Offset(_w, grabY);
    _phase = _Phase.preparing;
    setState(() {
      // Até a página nova estar pronta, a foto da atual cobre tudo.
      _turning = forward ? current : null;
      _base = forward ? null : current;
      _virtual = _grab;
      _lift = 0;
    });
    await widget.onTurn(forward);
    await _frames(forward ? 1 : 3);
    if (!mounted) return false;
    if (!forward) {
      final previous = _snapshot();
      if (previous == null) {
        _cleanUp();
        return false;
      }
      setState(() {
        _turning = previous;
        _virtual = Offset(_farX, grabY);
      });
    }
    return true;
  }

  void _settle(Offset target, {required bool complete, Duration? duration, double lift = 0}) {
    _phase = _Phase.settling;
    _from = _virtual;
    _to = target;
    _lift = lift;
    _settlingToComplete = complete;
    final distance = (target - _virtual).distance / (_grab.dx - _farX);
    _anim.duration = duration ?? Duration(milliseconds: (160 + 360 * distance).round());
    _whenSettled = () {
      if (complete) {
        _cleanUp();
      } else {
        _revert();
      }
    };
    _anim.forward(from: 0);
  }

  void _onTick() {
    if (_phase != _Phase.settling) return;
    final t = Curves.easeOutCubic.transform(_anim.value);
    final p = Offset.lerp(_from, _to, t)!;
    // Na volta por toque, a folha desce um pouco ao chegar (fica mais natural).
    final lift = _lift * _h * math.sin(math.pi * t);
    setState(() => _virtual = p.translate(0, -lift));
    if (_anim.isCompleted) _finishSettle();
  }

  void _finishSettle() {
    final done = _whenSettled;
    _whenSettled = null;
    done?.call();
  }

  Future<void> _revert() async {
    // A folha voltou ao lugar: o leitor também volta.
    final forward = _forward;
    _phase = _Phase.preparing;
    setState(() {
      if (!forward) {
        // A foto da página atual cobre tudo enquanto o leitor volta.
        _turning = _base;
        _base = null;
        _virtual = _grab;
      }
    });
    await widget.onTurn(!forward);
    await _frames(forward ? 2 : 1);
    if (mounted) _cleanUp();
  }

  void _cleanUp() {
    final turning = _turning;
    final base = _base;
    setState(() {
      _phase = _Phase.idle;
      _turning = null;
      _base = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      turning?.dispose();
      if (!identical(base, turning)) base?.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    _pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        final turning = _turning;
        final overlay = turning == null && _base == null
            ? null
            : CustomPaint(
                size: _size,
                painter: PageBendPainter(
                  turning: turning,
                  base: _base,
                  pixelRatio: _pixelRatio,
                  edgeX: _virtual.dx,
                  fingerY: _virtual.dy,
                  edgeLeads: _forward,
                  mirror: widget.rightToLeft,
                  paperColor: widget.paperColor,
                ),
              );
        final drag = widget.enabled;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: drag ? _onDragStart : null,
          onHorizontalDragUpdate: drag ? _onDragUpdate : null,
          onHorizontalDragEnd: drag ? _onDragEnd : null,
          onHorizontalDragCancel: drag ? () => _onDragEnd(DragEndDetails(primaryVelocity: 0)) : null,
          onVerticalDragStart: drag && widget.verticalSwipe ? _onVerticalStart : null,
          onVerticalDragUpdate: drag && widget.verticalSwipe ? _onVerticalUpdate : null,
          onVerticalDragEnd: drag && widget.verticalSwipe ? _onVerticalEnd : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(key: _boundary, child: widget.child),
              if (overlay != null) IgnorePointer(child: overlay),
            ],
          ),
        );
      },
    );
  }
}

/// Geometria da folha curvada: tudo que passa da linha de dobra se enrola em
/// um cilindro de raio [radius] e, depois de meia volta, fica deitado de
/// costas por cima da própria página.
@visibleForTesting
class CurlGeometry {
  CurlGeometry._(this.normal, this.fold, this.radius);

  /// Monta a dobra para que o ponto [grab] da borda da folha vá parar em [finger].
  factory CurlGeometry(Offset grab, Offset finger, double width) {
    var delta = grab - finger;
    final distance = delta.distance;
    if (distance < 0.5) return CurlGeometry._(const Offset(1, 0), grab, 0);
    // Limita a inclinação da dobra.
    const maxAngle = 0.6;
    var angle = math.atan2(delta.dy, delta.dx).clamp(-maxAngle, maxAngle);
    if (delta.dx < 0) angle = 0;
    final normal = Offset(math.cos(angle), math.sin(angle));
    final radius = math.min(distance * 0.16, width * 0.11);
    // O ponto agarrado anda 2s - πr ao passar da meia volta: s = (d + πr) / 2.
    final s = (distance + math.pi * radius) / 2;
    return CurlGeometry._(normal, grab - normal * s, radius);
  }

  /// Direção (unitária) da dobra para a borda livre.
  final Offset normal;

  /// Um ponto da linha de dobra.
  final Offset fold;
  final double radius;

  bool get isFlat => radius <= 0;

  /// Posição na tela do ponto [p] da folha e o ângulo dele no cilindro
  /// (0 = plano, π/2 = topo, π = de costas).
  (Offset, double) map(Offset p) {
    final s = (p - fold).dx * normal.dx + (p - fold).dy * normal.dy;
    if (s <= 0 || radius <= 0) return (p, 0);
    final base = p - normal * s;
    if (s < math.pi * radius) {
      final theta = s / radius;
      return (base + normal * (radius * math.sin(theta)), theta);
    }
    return (base - normal * (s - math.pi * radius), math.pi);
  }
}

/// Desenha a folha [turning] enrolando por cima de [base] (também usado pela
/// capa macia ao abrir um livro, em book_open_route.dart).
class CurlPainter extends CustomPainter {
  CurlPainter({
    required this.turning,
    required this.base,
    required this.pixelRatio,
    required this.grab,
    required this.finger,
    required this.mirror,
    required this.paperColor,
  });

  final ui.Image? turning;
  final ui.Image? base;
  final double pixelRatio;
  final Offset grab;
  final Offset finger;
  final bool mirror;
  final Color paperColor;

  static const _cols = 36;
  static const _rows = 44;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    final base = this.base;
    if (base != null) _drawFlat(canvas, base, size);
    final turning = this.turning;
    if (turning == null) {
      canvas.restore();
      return;
    }
    if (mirror) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final geo = CurlGeometry(grab, finger, size.width);
    if (geo.isFlat) {
      canvas.restore();
      _drawFlat(canvas, turning, size);
      return;
    }
    _drawShadow(canvas, size, geo);
    _drawSheet(canvas, size, geo, turning);
    canvas.restore();
  }

  void _drawFlat(Canvas canvas, ui.Image image, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  /// Sombra que o rolo da folha joga na página de baixo.
  void _drawShadow(Canvas canvas, Size size, CurlGeometry geo) {
    final r = geo.radius;
    final start = geo.fold + geo.normal * r;
    final end = geo.fold + geo.normal * (r + 10 + r * 1.4);
    final strength = (r / (size.width * 0.11)).clamp(0.0, 1.0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          start,
          end,
          [Color.fromRGBO(0, 0, 0, 0.38 * strength), Color.fromRGBO(0, 0, 0, 0.12 * strength), const Color(0x00000000)],
          [0, 0.35, 1],
        ),
    );
  }

  void _drawSheet(Canvas canvas, Size size, CurlGeometry geo, ui.Image image) {
    final w = size.width;
    final h = size.height;
    const n = (_cols + 1) * (_rows + 1);
    final positions = Float32List(n * 2);
    final textures = Float32List(n * 2);
    final thetas = Float32List(n);
    var i = 0;
    for (var row = 0; row <= _rows; row++) {
      for (var col = 0; col <= _cols; col++) {
        final p = Offset(w * col / _cols, h * row / _rows);
        final (q, theta) = geo.map(p);
        positions[i * 2] = q.dx;
        positions[i * 2 + 1] = q.dy;
        // Com o canvas espelhado, a textura também é lida espelhada para o
        // conteúdo continuar certo.
        textures[i * 2] = mirror ? w - p.dx : p.dx;
        textures[i * 2 + 1] = p.dy;
        thetas[i] = theta;
        i++;
      }
    }

    final front = <int>[];
    final back = <int>[];
    for (var row = 0; row < _rows; row++) {
      for (var col = 0; col < _cols; col++) {
        final a = row * (_cols + 1) + col;
        final b = a + 1;
        final c = a + _cols + 1;
        final d = c + 1;
        for (final tri in [
          [a, b, c],
          [b, d, c],
        ]) {
          final mid = (thetas[tri[0]] + thetas[tri[1]] + thetas[tri[2]]) / 3;
          (mid > math.pi / 2 ? back : front).addAll(tri);
        }
      }
    }

    final frontColors = Int32List(n);
    final backColors = Int32List(n);
    final washColors = Int32List(n);
    final paper = paperColor;
    for (var k = 0; k < n; k++) {
      final t = thetas[k];
      // Frente: escurece enquanto sobe no rolo.
      final f = 1 - 0.32 * math.pow(math.sin(math.min(t, math.pi / 2)), 1.6);
      frontColors[k] = _gray(f);
      // Verso: claro no alto do rolo, um pouco mais escuro deitado.
      final s = t >= math.pi ? 0.0 : math.sin(t);
      backColors[k] = _gray(0.82 + 0.16 * s);
      // Véu de papel: o verso mostra o conteúdo bem apagado, como papel contra a luz.
      final alpha = (0.82 - 0.1 * s).clamp(0.0, 1.0);
      washColors[k] = Color.from(alpha: alpha, red: paper.r, green: paper.g, blue: paper.b).toARGB32();
    }

    final matrix = Float64List(16)
      ..[0] = 1 / pixelRatio
      ..[5] = 1 / pixelRatio
      ..[10] = 1
      ..[15] = 1;
    final shader = ImageShader(image, TileMode.clamp, TileMode.clamp, matrix);
    final paint = Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium;

    if (front.isNotEmpty) {
      canvas.drawVertices(
        ui.Vertices.raw(
          VertexMode.triangles,
          positions,
          textureCoordinates: textures,
          colors: frontColors,
          indices: Uint16List.fromList(front),
        ),
        BlendMode.modulate,
        paint,
      );
    }
    if (back.isNotEmpty) {
      final indices = Uint16List.fromList(back);
      _drawBackShadow(canvas, positions, indices);
      canvas.drawVertices(
        ui.Vertices.raw(
          VertexMode.triangles,
          positions,
          textureCoordinates: textures,
          colors: backColors,
          indices: indices,
        ),
        BlendMode.modulate,
        paint,
      );
      canvas.drawVertices(
        ui.Vertices.raw(VertexMode.triangles, positions, colors: washColors, indices: indices),
        BlendMode.dst,
        Paint(),
      );
    }
  }

  /// Sombra suave do verso deitado sobre a frente da folha.
  void _drawBackShadow(Canvas canvas, Float32List positions, Uint16List indices) {
    final path = Path();
    for (var k = 0; k < indices.length; k += 3) {
      final a = indices[k] * 2;
      final b = indices[k + 1] * 2;
      final c = indices[k + 2] * 2;
      path
        ..moveTo(positions[a], positions[a + 1])
        ..lineTo(positions[b], positions[b + 1])
        ..lineTo(positions[c], positions[c + 1])
        ..close();
    }
    canvas.drawShadow(path, const Color(0xFF000000), 6, false);
  }

  static int _gray(double v) {
    final c = (v.clamp(0.0, 1.0) * 255).round();
    return 0xFF000000 | (c << 16) | (c << 8) | c;
  }

  @override
  bool shouldRepaint(CurlPainter old) =>
      old.turning != turning ||
      old.base != base ||
      old.grab != grab ||
      old.finger != finger ||
      old.mirror != mirror ||
      old.paperColor != paperColor;
}
