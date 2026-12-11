import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Folha de papel macia virando em 3D, como no Play Livros: a página inteira
/// gira em volta da lombada (borda esquerda) e se curva no caminho, com
/// perspectiva. As linhas de texto se inclinam e se comprimem onde a folha
/// fica mais em pé, em vez de só uma ponta dobrada.
///
/// A folha é uma malha: cada linha da página segue um perfil curvo no plano
/// x-z (z = em direção a quem lê), e cada ponto é projetado com uma câmera
/// a uma distância [cameraDistance] do centro da tela.
@visibleForTesting
class PageBendGeometry {
  PageBendGeometry({required this.size, required this.progress, required this.fingerY, required this.edgeLeads});

  final Size size;

  /// 0 = folha deitada na posição de leitura, 1 = virada (fora da tela, à esquerda).
  final double progress;

  /// Altura do dedo: a parte da folha perto dele vai na frente, o resto atrasa
  /// um pouco (é o que inclina as linhas).
  final double fingerY;

  /// `true` quando a folha é puxada pela borda livre para virar (a borda vai na
  /// frente e a lombada atrasa); `false` quando volta para a posição de leitura.
  final bool edgeLeads;

  /// Quanto a borda livre se adianta à lombada no meio da virada.
  static const lead = 0.7;

  /// Quanto as linhas longe do dedo atrasam.
  static const skew = 0.3;

  double get cameraDistance => math.max(size.width, size.height) * 1.5;

  /// Progresso da linha da folha na altura [y].
  double rowProgress(double y) {
    final t = progress.clamp(0.0, 1.0);
    final d = (y - fingerY) / math.max(size.height, 1);
    return (t - skew * math.sin(math.pi * t) * d * d).clamp(0.0, 1.0);
  }

  /// Ângulo (0 = deitada, π = virada) da folha na fração [u] da largura,
  /// partindo da lombada, numa linha com progresso [t].
  double angle(double t, double u) {
    final l = lead * t * (1 - t);
    final ahead = math.pi * (t + l);
    final behind = math.pi * (t - l);
    final spine = (edgeLeads ? behind : ahead).clamp(0.0, math.pi);
    final edge = (edgeLeads ? ahead : behind).clamp(0.0, math.pi);
    return spine + (edge - spine) * math.pow(u, 1.6);
  }

  /// Onde a borda livre aparece na tela, na altura do dedo, com progresso [t].
  double edgeX(double t) {
    const steps = 24;
    final ds = size.width / steps;
    var x = 0.0;
    var z = 0.0;
    for (var i = 0; i < steps; i++) {
      final a = angle(t, (i + 0.5) / steps);
      x += ds * math.cos(a);
      z += ds * math.sin(a);
    }
    return project(x, fingerY, z).dx;
  }

  /// Progresso em que a borda livre aparece em [x] na tela (assim a folha
  /// acompanha o dedo).
  static double progressForEdge({
    required Size size,
    required double x,
    required double fingerY,
    required bool edgeLeads,
  }) {
    if (x >= size.width) return 0;
    if (x <= -size.width) return 1;
    final geo = PageBendGeometry(size: size, progress: 0, fingerY: fingerY, edgeLeads: edgeLeads);
    var lo = 0.0;
    var hi = 1.0;
    for (var i = 0; i < 22; i++) {
      final mid = (lo + hi) / 2;
      if (geo.edgeX(mid) > x) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2;
  }

  /// Projeta um ponto 3D (x, y, z) da folha na tela.
  Offset project(double x, double y, double z) {
    final c = size.center(Offset.zero);
    final k = cameraDistance / math.max(cameraDistance - z, 1);
    return Offset(c.dx + (x - c.dx) * k, c.dy + (y - c.dy) * k);
  }

  /// Monta a malha com [cols] x [rows] quadrados. Para cada vértice devolve a
  /// posição na tela, o ponto da página (textura) e o ângulo da folha ali.
  BendMesh mesh(int cols, int rows) {
    final w = size.width;
    final h = size.height;
    final n = (cols + 1) * (rows + 1);
    final positions = Float32List(n * 2);
    final textures = Float32List(n * 2);
    final angles = Float32List(n);
    final ds = w / cols;
    for (var row = 0; row <= rows; row++) {
      final y = h * row / rows;
      final t = rowProgress(y);
      var x = 0.0;
      var z = 0.0;
      for (var col = 0; col <= cols; col++) {
        final i = row * (cols + 1) + col;
        final u = col / cols;
        if (col > 0) {
          // Integra o perfil pelo ponto médio do trecho.
          final mid = angle(t, (col - 0.5) / cols);
          x += ds * math.cos(mid);
          z += ds * math.sin(mid);
        }
        final q = project(x, y, z);
        positions[i * 2] = q.dx;
        positions[i * 2 + 1] = q.dy;
        textures[i * 2] = w * u;
        textures[i * 2 + 1] = y;
        angles[i] = angle(t, u);
      }
    }
    return BendMesh(cols, rows, positions, textures, angles);
  }
}

@visibleForTesting
class BendMesh {
  BendMesh(this.cols, this.rows, this.positions, this.textures, this.angles);

  final int cols;
  final int rows;
  final Float32List positions;
  final Float32List textures;
  final Float32List angles;

  int index(int col, int row) => row * (cols + 1) + col;

  Offset position(int col, int row) {
    final i = index(col, row);
    return Offset(positions[i * 2], positions[i * 2 + 1]);
  }
}

/// Desenha a folha [turning] virando em 3D por cima de [base] (ou, sem base,
/// por cima do próprio leitor, que já mostra a página de baixo).
@visibleForTesting
class PageBendPainter extends CustomPainter {
  PageBendPainter({
    required this.turning,
    required this.base,
    required this.pixelRatio,
    required this.edgeX,
    required this.fingerY,
    required this.edgeLeads,
    required this.mirror,
    required this.paperColor,
  });

  final ui.Image? turning;
  final ui.Image? base;
  final double pixelRatio;

  /// Onde a borda livre da folha deve aparecer (em coordenadas espelhadas,
  /// como se avançar fosse sempre para a esquerda): da largura da tela (folha
  /// deitada) até menos a largura (virada).
  final double edgeX;
  final double fingerY;
  final bool edgeLeads;
  final bool mirror;
  final Color paperColor;

  static const _cols = 40;
  static const _rows = 40;

  // Luz vindo de cima, um pouco da esquerda e da frente.
  static const _lx = -0.35;
  static const _lz = 1.0;
  static final _flatLight = _lz / math.sqrt(_lx * _lx + _lz * _lz);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final base = this.base;
    if (base != null) _drawFlat(canvas, base, size);
    final turning = this.turning;
    if (turning == null) {
      canvas.restore();
      return;
    }
    final progress = PageBendGeometry.progressForEdge(size: size, x: edgeX, fingerY: fingerY, edgeLeads: edgeLeads);
    if (progress <= 0.0005) {
      _drawFlat(canvas, turning, size);
      canvas.restore();
      return;
    }
    if (mirror) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final geo = PageBendGeometry(size: size, progress: progress, fingerY: fingerY, edgeLeads: edgeLeads);
    final mesh = geo.mesh(_cols, _rows);
    _drawShadow(canvas, mesh, progress);
    _drawSheet(canvas, size, mesh, turning);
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

  /// Sombra que a folha levantada joga na página de baixo.
  void _drawShadow(Canvas canvas, BendMesh mesh, double progress) {
    final lift = math.sin(math.pi * progress.clamp(0.0, 1.0));
    if (lift < 0.01) return;
    final path = Path()..moveTo(mesh.position(0, 0).dx, mesh.position(0, 0).dy);
    for (var c = 1; c <= mesh.cols; c++) {
      final p = mesh.position(c, 0);
      path.lineTo(p.dx, p.dy);
    }
    for (var r = 1; r <= mesh.rows; r++) {
      final p = mesh.position(mesh.cols, r);
      path.lineTo(p.dx, p.dy);
    }
    for (var c = mesh.cols - 1; c >= 0; c--) {
      final p = mesh.position(c, mesh.rows);
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawShadow(path, const Color(0xFF000000), 4 + 14 * lift, false);
  }

  void _drawSheet(Canvas canvas, Size size, BendMesh mesh, ui.Image image) {
    final w = size.width;
    final n = mesh.angles.length;
    final textures = mesh.textures;
    if (mirror) {
      // Com o canvas espelhado, a textura também é lida espelhada para o
      // conteúdo continuar certo.
      for (var i = 0; i < n; i++) {
        textures[i * 2] = w - textures[i * 2];
      }
    }

    final frontColors = Int32List(n);
    final backColors = Int32List(n);
    final washColors = Int32List(n);
    final paper = paperColor;
    for (var k = 0; k < n; k++) {
      final a = mesh.angles[k];
      // Normal da frente: (-sen a, 0, cos a).
      final light = (-math.sin(a) * _lx + math.cos(a) * _lz) / math.sqrt(_lx * _lx + _lz * _lz);
      frontColors[k] = _gray(0.5 + 0.5 * light / _flatLight);
      backColors[k] = _gray(0.62 + 0.38 * (-light) / _flatLight);
      // Véu de papel: o verso mostra o conteúdo bem apagado, como papel contra a luz.
      washColors[k] = Color.from(alpha: 0.8, red: paper.r, green: paper.g, blue: paper.b).toARGB32();
    }

    // Separa os triângulos em frente/verso pelo sentido na tela e desenha em
    // ordem da lombada para a borda: em uma folha curva a parte mais perto da
    // borda é a que fica por cima.
    final batches = <(bool, List<int>)>[];
    final pos = mesh.positions;
    for (var col = 0; col < mesh.cols; col++) {
      final front = <int>[];
      final back = <int>[];
      for (var row = 0; row < mesh.rows; row++) {
        final a = mesh.index(col, row);
        final b = a + 1;
        final c = mesh.index(col, row + 1);
        final d = c + 1;
        for (final (p, q, r) in [(a, b, c), (b, d, c)]) {
          final cross =
              (pos[q * 2] - pos[p * 2]) * (pos[r * 2 + 1] - pos[p * 2 + 1]) -
              (pos[q * 2 + 1] - pos[p * 2 + 1]) * (pos[r * 2] - pos[p * 2]);
          (cross >= 0 ? front : back).addAll([p, q, r]);
        }
      }
      // Dentro da coluna, a face que vem depois na curva fica por cima.
      final order = edgeLeads ? [(true, front), (false, back)] : [(false, back), (true, front)];
      for (final (isFront, tris) in order) {
        if (tris.isEmpty) continue;
        if (batches.isNotEmpty && batches.last.$1 == isFront) {
          batches.last.$2.addAll(tris);
        } else {
          batches.add((isFront, List.of(tris)));
        }
      }
    }

    final matrix = Float64List(16)
      ..[0] = 1 / pixelRatio
      ..[5] = 1 / pixelRatio
      ..[10] = 1
      ..[15] = 1;
    final paint = Paint()
      ..shader = ImageShader(image, TileMode.clamp, TileMode.clamp, matrix)
      ..filterQuality = FilterQuality.medium;

    for (final (isFront, tris) in batches) {
      final indices = Uint16List.fromList(tris);
      canvas.drawVertices(
        ui.Vertices.raw(
          VertexMode.triangles,
          pos,
          textureCoordinates: textures,
          colors: isFront ? frontColors : backColors,
          indices: indices,
        ),
        BlendMode.modulate,
        paint,
      );
      if (!isFront) {
        canvas.drawVertices(
          ui.Vertices.raw(VertexMode.triangles, pos, colors: washColors, indices: indices),
          BlendMode.dst,
          Paint(),
        );
      }
    }
  }

  static int _gray(double v) {
    final c = (v.clamp(0.0, 1.0) * 255).round();
    return 0xFF000000 | (c << 16) | (c << 8) | c;
  }

  @override
  bool shouldRepaint(PageBendPainter old) =>
      old.turning != turning ||
      old.base != base ||
      old.edgeX != edgeX ||
      old.fingerY != fingerY ||
      old.edgeLeads != edgeLeads ||
      old.mirror != mirror ||
      old.paperColor != paperColor;
}
