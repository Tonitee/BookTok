import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'page_layout.dart';
import 'text_detector.dart';

/// Detecta quadros e balões numa página de quadrinho, sem rede e sem IA.
///
/// **Quadros:** corte recursivo X-Y. Procura faixas de "calha" (linhas ou
/// colunas quase só com a cor do fundo da página) e divide a página nelas,
/// alternando cortes horizontais e verticais. A ordem dos cortes já dá a
/// ordem de leitura: de cima para baixo e, em cada faixa, da esquerda para a
/// direita (ou da direita para a esquerda no mangá).
///
/// **Balões:** dentro de cada quadro, regiões quase brancas e sem cor, de
/// formato compacto, com letreiro dentro (vários glifos escuros alinhados).
/// Na dúvida, não marca balão.
class PanelDetector {
  const PanelDetector({this.maxSide = 1000, this.textMinSide = 1000});

  /// A análise é feita numa cópia reduzida da página.
  final int maxSide;

  /// Lado menor da cópia usada para achar texto.
  final int textMinSide;

  /// Decodifica a imagem e analisa. Pensado para rodar em `Isolate.run`.
  ///
  /// [ocrBlocks]: texto já achado por OCR (blocos de linhas, normalizados na
  /// página). Sem ele, o texto é procurado pela heurística do [TextDetector].
  PageLayout analyzeImageBytes(Uint8List bytes, {bool rightToLeft = false, List<List<NRect>>? ocrBlocks}) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return PageLayout.empty;
    img.Image resized(double scale) => scale < 1
        ? img.copyResize(decoded,
            width: (decoded.width * scale).round(),
            height: (decoded.height * scale).round(),
            interpolation: img.Interpolation.average)
        : decoded;

    final small = resized(maxSide / math.max(decoded.width, decoded.height));
    // Letreiro é pequeno: o texto é procurado numa cópia maior, com o lado
    // menor em até [textMinSide] px.
    final forText = resized(textMinSide / math.min(decoded.width, decoded.height));
    return analyze(LumaGrid.fromImage(small),
        textGrid: LumaGrid.fromImage(forText),
        rightToLeft: rightToLeft,
        aspectRatio: decoded.width / decoded.height,
        ocrBlocks: ocrBlocks);
  }

  /// [textGrid] é a mesma página numa resolução maior para achar o texto
  /// (por padrão, a própria [grid]).
  PageLayout analyze(LumaGrid grid,
      {LumaGrid? textGrid, bool rightToLeft = false, double? aspectRatio, List<List<NRect>>? ocrBlocks}) {
    final rects = <_IRect>[];
    _xyCut(grid, grid.borderMedian(), _IRect(0, 0, grid.width, grid.height), rects, rightToLeft, 0, 0);

    final pageArea = grid.width * grid.height;
    var panels = rects.where((r) => r.area >= pageArea * 0.015).map((r) => r.normalized(grid)).toList();

    // Uma "página inteira" sem divisões é uma splash: sem quadros.
    if (panels.length == 1 && panels.first.area >= 0.8) panels = [];

    // Texto: onde houver letreiro, a leitura guiada dá zoom.
    final tg = textGrid ?? grid;
    final texts = [
      for (final t in ocrBlocks == null
          ? const TextDetector().detect(tg)
          : const TextDetector().fromTextBlocks(tg, [
              for (final block in ocrBlocks)
                [
                  for (final l in block)
                    TextBox((l.left * tg.width).floor().clamp(0, tg.width), (l.top * tg.height).floor().clamp(0, tg.height),
                        (l.right * tg.width).ceil().clamp(0, tg.width), (l.bottom * tg.height).ceil().clamp(0, tg.height)),
                ],
            ]))
        (
          text: NRect(t.text.left / tg.width, t.text.top / tg.height, t.text.right / tg.width, t.text.bottom / tg.height),
          target: NRect(
              t.target.left / tg.width, t.target.top / tg.height, t.target.right / tg.width, t.target.bottom / tg.height),
        ),
    ];

    if (panels.isEmpty) {
      // Splash: o texto vale para a página toda.
      if (texts.isEmpty) return PageLayout(aspectRatio: aspectRatio ?? grid.width / grid.height, panels: const []);
      return PageLayout(
        aspectRatio: aspectRatio ?? grid.width / grid.height,
        panels: [Panel(NRect.full, _readingOrder([for (final t in texts) t.target], rightToLeft))],
      );
    }

    // Cada texto vai para o quadro que contém o seu centro (ou o mais perto,
    // se estiver na calha), e o alvo não passa da borda do quadro.
    final perPanel = [for (final _ in panels) <NRect>[]];
    for (final t in texts) {
      var best = 0;
      var bestDistance = double.infinity;
      for (var i = 0; i < panels.length; i++) {
        final p = panels[i];
        final dx = math.max(0.0, math.max(p.left - t.text.centerX, t.text.centerX - p.right));
        final dy = math.max(0.0, math.max(p.top - t.text.centerY, t.text.centerY - p.bottom));
        final d = dx * dx + dy * dy;
        if (d < bestDistance) {
          bestDistance = d;
          best = i;
        }
      }
      final p = panels[best];
      final clipped = bestDistance == 0
          ? NRect(math.max(p.left, t.target.left), math.max(p.top, t.target.top), math.min(p.right, t.target.right),
              math.min(p.bottom, t.target.bottom))
          : t.target;
      perPanel[best].add(clipped);
    }

    return PageLayout(
      aspectRatio: aspectRatio ?? grid.width / grid.height,
      panels: [
        for (var i = 0; i < panels.length; i++) Panel(panels[i], _readingOrder(perPanel[i], rightToLeft)),
      ],
    );
  }

  // ---------- Quadros ----------

  static bool _isBg(int lum, int bg) => (lum - bg).abs() < 45;

  void _xyCut(LumaGrid g, int bg, _IRect region, List<_IRect> out, bool rtl, int depth, int nested) {
    final trimmed = _trim(g, bg, region);
    if (trimmed == null) return;
    if (depth > 8) {
      out.add(trimmed);
      return;
    }

    final minRun = math.max(3, (g.height * 0.03).round());
    final rows = _contentRuns(g, bg, trimmed, horizontal: true, minRun: minRun);
    if (rows.length > 1) {
      for (final (start, end) in rows) {
        _xyCut(g, bg, _IRect(trimmed.left, start, trimmed.right, end), out, rtl, depth + 1, nested);
      }
      return;
    }

    final minCol = math.max(3, (g.width * 0.03).round());
    final cols = _contentRuns(g, bg, trimmed, horizontal: false, minRun: minCol);
    if (cols.length > 1) {
      final ordered = rtl ? cols.reversed : cols;
      for (final (start, end) in ordered) {
        _xyCut(g, bg, _IRect(start, trimmed.top, end, trimmed.bottom), out, rtl, depth + 1, nested);
      }
      return;
    }

    // Página dentro de outra (print de tela com faixas pretas em volta de
    // uma página branca): recomeça usando a cor da borda interna como fundo.
    if (nested == 0 && trimmed.area >= g.width * g.height * 0.4) {
      final inner = _borderColor(g, trimmed);
      if (inner != null && (inner - bg).abs() >= 60) {
        final sub = <_IRect>[];
        _xyCut(g, inner, trimmed, sub, rtl, depth + 1, nested + 1);
        if (sub.length > 1) {
          out.addAll(sub);
          return;
        }
      }
    }

    out.add(trimmed);
  }

  /// Cor da borda de [r], se ela for quase toda de uma cor só.
  int? _borderColor(LumaGrid g, _IRect outer) {
    // Um pouco para dentro: a borda exata mistura as duas cores.
    if (outer.width < 10 || outer.height < 10) return null;
    final r = _IRect(outer.left + 2, outer.top + 2, outer.right - 2, outer.bottom - 2);
    final values = <int>[];
    for (var x = r.left; x < r.right; x += 2) {
      values
        ..add(g.at(x, r.top))
        ..add(g.at(x, r.bottom - 1));
    }
    for (var y = r.top; y < r.bottom; y += 2) {
      values
        ..add(g.at(r.left, y))
        ..add(g.at(r.right - 1, y));
    }
    values.sort();
    final median = values[values.length ~/ 2];
    final close = values.where((v) => (v - median).abs() < 30).length;
    return close >= values.length * 0.9 ? median : null;
  }

  /// Trechos de conteúdo separados por calhas, ao longo de linhas
  /// ([horizontal]) ou colunas.
  List<(int, int)> _contentRuns(LumaGrid g, int bg, _IRect r, {required bool horizontal, required int minRun}) {
    final length = horizontal ? r.height : r.width;
    final span = horizontal ? r.width : r.height;
    final gutter = List<bool>.filled(length, false);
    for (var i = 0; i < length; i++) {
      var bgCount = 0;
      for (var j = 0; j < span; j++) {
        final x = horizontal ? r.left + j : r.left + i;
        final y = horizontal ? r.top + i : r.top + j;
        if (_isBg(g.at(x, y), bg)) bgCount++;
      }
      // Calha de verdade: praticamente sem tinta. Com 3% de tolerância, as
      // bordas de um quadro de fundo branco "cabiam" e o quadro era fatiado.
      gutter[i] = bgCount >= span * 0.995;
    }

    final runs = <(int, int)>[];
    var start = -1;
    for (var i = 0; i <= length; i++) {
      final isContent = i < length && !gutter[i];
      if (isContent && start < 0) start = i;
      if (!isContent && start >= 0) {
        final offset = horizontal ? r.top : r.left;
        if (i - start >= minRun) runs.add((offset + start, offset + i));
        start = -1;
      }
    }
    return runs;
  }

  /// Recorta o retângulo até o conteúdo (tira a calha das bordas).
  _IRect? _trim(LumaGrid g, int bg, _IRect r) {
    bool rowHasContent(int y) {
      var n = 0;
      for (var x = r.left; x < r.right; x++) {
        if (!_isBg(g.at(x, y), bg)) n++;
      }
      return n > r.width * 0.02;
    }

    bool colHasContent(int x) {
      var n = 0;
      for (var y = r.top; y < r.bottom; y++) {
        if (!_isBg(g.at(x, y), bg)) n++;
      }
      return n > r.height * 0.02;
    }

    var top = r.top, bottom = r.bottom, left = r.left, right = r.right;
    while (top < bottom && !rowHasContent(top)) {
      top++;
    }
    while (bottom > top && !rowHasContent(bottom - 1)) {
      bottom--;
    }
    if (bottom - top < 2) return null;
    final inner = _IRect(left, top, right, bottom);
    bool col(int x) => colHasContent(x);
    while (left < right && !col(left)) {
      left++;
    }
    while (right > left && !col(right - 1)) {
      right--;
    }
    if (right - left < 2) return null;
    return _IRect(left, inner.top, right, inner.bottom);
  }

  // ---------- Ordem de leitura ----------

  /// Agrupa em "linhas" (sobreposição vertical) e ordena cada linha na
  /// direção de leitura.
  static List<NRect> _readingOrder(List<NRect> boxes, bool rtl) {
    final sorted = [...boxes]..sort((a, b) => a.top.compareTo(b.top));
    final rows = <List<NRect>>[];
    for (final b in sorted) {
      final row = rows.isEmpty ? null : rows.last;
      if (row != null && row.any((r) => _verticalOverlap(r, b) > 0.5 * math.min(r.height, b.height))) {
        row.add(b);
      } else {
        rows.add([b]);
      }
    }
    return [
      for (final row in rows) ...(row..sort((a, b) => rtl ? b.left.compareTo(a.left) : a.left.compareTo(b.left))),
    ];
  }

  static double _verticalOverlap(NRect a, NRect b) => math.max(0, math.min(a.bottom, b.bottom) - math.max(a.top, b.top));
}

/// Imagem em tons de cinza (0 = preto, 255 = branco).
class LumaGrid {
  LumaGrid(this.width, this.height, this.data, {this.chroma})
      : assert(data.length == width * height),
        assert(chroma == null || chroma.length == width * height);

  /// Luminância e "cor" (max − min dos canais RGB) de cada pixel.
  factory LumaGrid.fromImage(img.Image image) {
    final n = image.width * image.height;
    final lum = Uint8List(n);
    final chroma = Uint8List(n);
    var i = 0;
    for (final p in image) {
      final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
      lum[i] = img.getLuminanceRgb(r, g, b).round().clamp(0, 255);
      chroma[i] = (math.max(r, math.max(g, b)) - math.min(r, math.min(g, b))).clamp(0, 255).toInt();
      i++;
    }
    return LumaGrid(image.width, image.height, lum, chroma: chroma);
  }

  final int width;
  final int height;
  final Uint8List data;
  final Uint8List? chroma;

  int at(int x, int y) => data[y * width + x];

  /// Quase branco e sem cor: o "papel" de um balão.
  bool isPaper(int x, int y, int minLum, int maxChroma) {
    final i = y * width + x;
    if (data[i] < minLum) return false;
    final c = chroma;
    return c == null || c[i] <= maxChroma;
  }

  /// Cor do fundo: mediana dos pixels da borda da página.
  int borderMedian() {
    final values = <int>[];
    for (var x = 0; x < width; x += 2) {
      values
        ..add(at(x, 0))
        ..add(at(x, height - 1));
    }
    for (var y = 0; y < height; y += 2) {
      values
        ..add(at(0, y))
        ..add(at(width - 1, y));
    }
    values.sort();
    return values[values.length ~/ 2];
  }
}

class _IRect {
  const _IRect(this.left, this.top, this.right, this.bottom);
  final int left, top, right, bottom;

  int get width => right - left;
  int get height => bottom - top;
  int get area => width * height;

  bool overlaps(_IRect o) => left < o.right && o.left < right && top < o.bottom && o.top < bottom;

  _IRect union(_IRect o) =>
      _IRect(math.min(left, o.left), math.min(top, o.top), math.max(right, o.right), math.max(bottom, o.bottom));

  _IRect shrink(double fraction) {
    final dx = (width * fraction / 2).round();
    final dy = (height * fraction / 2).round();
    return _IRect(left + dx, top + dy, right - dx, bottom - dy);
  }

  NRect normalized(LumaGrid g) => NRect(left / g.width, top / g.height, right / g.width, bottom / g.height);
}
