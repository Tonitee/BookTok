import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'page_layout.dart';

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
  const PanelDetector({this.maxSide = 1000});

  /// A análise é feita numa cópia reduzida da página.
  final int maxSide;

  /// Decodifica a imagem e analisa. Pensado para rodar em `Isolate.run`.
  PageLayout analyzeImageBytes(Uint8List bytes, {bool rightToLeft = false}) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return PageLayout.empty;
    final scale = maxSide / math.max(decoded.width, decoded.height);
    final small = scale < 1
        ? img.copyResize(decoded,
            width: (decoded.width * scale).round(),
            height: (decoded.height * scale).round(),
            interpolation: img.Interpolation.average)
        : decoded;

    final grid = LumaGrid.fromImage(small);
    return analyze(grid, rightToLeft: rightToLeft, aspectRatio: decoded.width / decoded.height);
  }

  PageLayout analyze(LumaGrid grid, {bool rightToLeft = false, double? aspectRatio}) {
    final background = grid.borderMedian();
    final rects = <_IRect>[];
    _xyCut(grid, background, _IRect(0, 0, grid.width, grid.height), rects, rightToLeft, 0);

    final pageArea = grid.width * grid.height;
    var panels = rects.where((r) => r.area >= pageArea * 0.015).toList();

    // Uma "página inteira" sem divisões é uma splash: sem quadros.
    if (panels.length == 1 && panels.first.area >= pageArea * 0.8) panels = [];

    final result = <Panel>[];
    for (final r in panels) {
      result.add(Panel(r.normalized(grid), [
        for (final b in _balloons(grid, r, rightToLeft)) b.normalized(grid),
      ]));
    }

    // Splash: ainda vale procurar balões na página toda.
    if (result.isEmpty) {
      final whole = _IRect(0, 0, grid.width, grid.height);
      final balloons = _balloons(grid, whole, rightToLeft);
      if (balloons.isNotEmpty) {
        result.add(Panel(NRect.full, [for (final b in balloons) b.normalized(grid)]));
      }
    }

    return PageLayout(aspectRatio: aspectRatio ?? grid.width / grid.height, panels: result);
  }

  // ---------- Quadros ----------

  static bool _isBg(int lum, int bg) => (lum - bg).abs() < 45;

  void _xyCut(LumaGrid g, int bg, _IRect region, List<_IRect> out, bool rtl, int depth) {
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
        _xyCut(g, bg, _IRect(trimmed.left, start, trimmed.right, end), out, rtl, depth + 1);
      }
      return;
    }

    final minCol = math.max(3, (g.width * 0.03).round());
    final cols = _contentRuns(g, bg, trimmed, horizontal: false, minRun: minCol);
    if (cols.length > 1) {
      final ordered = rtl ? cols.reversed : cols;
      for (final (start, end) in ordered) {
        _xyCut(g, bg, _IRect(start, trimmed.top, end, trimmed.bottom), out, rtl, depth + 1);
      }
      return;
    }

    out.add(trimmed);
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

  // ---------- Balões ----------
  //
  // Preferimos perder um balão a inventar um: um zoom no lugar errado
  // atrapalha mais do que mostrar só o quadro. Por isso o balão precisa de
  // três provas ao mesmo tempo:
  //  1. "papel": região conectada quase branca e sem cor (pele, céu amarelo
  //     ou roupa clara colorida não passam);
  //  2. formato compacto e fechado (oval ou retângulo arredondado);
  //  3. letreiro: vários "buracos" escuros dentro da região, de altura
  //     parecida, alinhados em linhas e centralizados, como texto.

  static const _paperLum = 222;
  static const _paperChroma = 40;

  List<_IRect> _balloons(LumaGrid g, _IRect panel, bool rtl) {
    // Margem para não pegar a borda do quadro nem a calha.
    final inset = math.max(2, (math.min(panel.width, panel.height) * 0.02).round());
    final area = _IRect(panel.left + inset, panel.top + inset, panel.right - inset, panel.bottom - inset);
    if (area.width < 10 || area.height < 10) return const [];

    final w = area.width, h = area.height;
    // 0 = não visitado; >0 = id da região de papel.
    final labels = Int32List(w * h);
    final candidates = <_IRect>[];
    final panelArea = panel.area;
    final queue = <int>[];
    var nextId = 0;

    bool paperAt(int x, int y) => g.isPaper(area.left + x, area.top + y, _paperLum, _paperChroma);

    for (var y0 = 0; y0 < h; y0++) {
      for (var x0 = 0; x0 < w; x0++) {
        final idx0 = y0 * w + x0;
        if (labels[idx0] != 0 || !paperAt(x0, y0)) continue;

        final id = ++nextId;
        var count = 0, minX = x0, maxX = x0, minY = y0, maxY = y0;
        var touchesEdge = 0;
        queue
          ..clear()
          ..add(idx0);
        labels[idx0] = id;
        while (queue.isNotEmpty) {
          final idx = queue.removeLast();
          final x = idx % w, y = idx ~/ w;
          count++;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
          if (x == 0 || y == 0 || x == w - 1 || y == h - 1) touchesEdge++;
          if (x + 1 < w) _visit(labels, queue, idx + 1, id, paperAt(x + 1, y));
          if (x > 0) _visit(labels, queue, idx - 1, id, paperAt(x - 1, y));
          if (y + 1 < h) _visit(labels, queue, idx + w, id, paperAt(x, y + 1));
          if (y > 0) _visit(labels, queue, idx - w, id, paperAt(x, y - 1));
        }

        final local = _IRect(minX, minY, maxX + 1, maxY + 1);
        final box = _IRect(area.left + minX, area.top + minY, area.left + maxX + 1, area.top + maxY + 1);
        if (!_plausibleShape(box, count, panelArea, touchesEdge)) continue;
        if (_hasLettering(g, labels, w, id, local, area)) candidates.add(box);
      }
    }

    return _readingOrder(_mergeOverlapping(candidates), rtl);
  }

  static void _visit(Int32List labels, List<int> queue, int n, int id, bool paper) {
    if (labels[n] != 0 || !paper) return;
    labels[n] = id;
    queue.add(n);
  }

  static bool _plausibleShape(_IRect box, int paperPixels, int panelArea, int touchesEdge) {
    if (box.area < panelArea * 0.004 || box.area > panelArea * 0.4) return false;
    if (box.width < 12 || box.height < 8) return false;
    final aspect = box.width / box.height;
    if (aspect < 0.25 || aspect > 6) return false;
    // Encostado na borda do quadro costuma ser céu ou fundo branco.
    if (touchesEdge > (box.width + box.height) * 0.25) return false;
    // Papel sozinho (sem o texto) ainda ocupa boa parte da caixa.
    return paperPixels >= box.area * 0.3;
  }

  /// Procura texto: componentes "não papel" totalmente cercados pela região
  /// (buracos), escuros, de altura parecida, em linhas e centralizados.
  static bool _hasLettering(LumaGrid g, Int32List labels, int w, int id, _IRect local, _IRect area) {
    final bw = local.width, bh = local.height;
    final seen = Uint8List(bw * bh);
    final queue = <int>[];
    final glyphs = <_IRect>[];
    var holePixels = 0, darkPixels = 0, outsidePixels = 0;

    bool inRegion(int lx, int ly) => labels[(local.top + ly) * w + local.left + lx] == id;

    for (var y0 = 0; y0 < bh; y0++) {
      for (var x0 = 0; x0 < bw; x0++) {
        final i0 = y0 * bw + x0;
        if (seen[i0] != 0 || inRegion(x0, y0)) continue;
        var minX = x0, maxX = x0, minY = y0, maxY = y0, count = 0, dark = 0;
        var touchesBox = false;
        queue
          ..clear()
          ..add(i0);
        seen[i0] = 1;
        while (queue.isNotEmpty) {
          final i = queue.removeLast();
          final x = i % bw, y = i ~/ bw;
          count++;
          if (g.at(area.left + local.left + x, area.top + local.top + y) < 110) dark++;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
          if (x == 0 || y == 0 || x == bw - 1 || y == bh - 1) touchesBox = true;
          for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
            if (nx < 0 || ny < 0 || nx >= bw || ny >= bh) continue;
            final n = ny * bw + nx;
            if (seen[n] != 0 || inRegion(nx, ny)) continue;
            seen[n] = 1;
            queue.add(n);
          }
        }
        if (touchesBox) {
          // Fora do balão (cantos da caixa, rabicho): não é texto.
          outsidePixels += count;
          continue;
        }
        holePixels += count;
        darkPixels += dark;
        // Buracos de 1–2 px são ruído; buracos claros não são tinta.
        if (count >= 3 && dark >= count * 0.3) glyphs.add(_IRect(minX, minY, maxX + 1, maxY + 1));
      }
    }

    // Região "cheia": papel + texto preenchem a caixa (oval ≈ 78%).
    final filled = local.area - outsidePixels;
    if (filled < local.area * 0.45) return false;
    if (holePixels == 0 || darkPixels < filled * 0.006 || holePixels > filled * 0.45) return false;
    if (glyphs.length < 3) return false;

    // Altura típica de uma letra/palavra em relação ao balão.
    final heights = glyphs.map((r) => r.height).toList()..sort();
    final median = heights[heights.length ~/ 2];
    if (median < 2 || median > bh * 0.35) return false;
    final similar = glyphs.where((r) => r.height >= median * 0.5 && r.height <= median * 1.8).toList();
    if (similar.length < 3 || similar.length < glyphs.length * 0.7) return false;
    // Nenhum "glifo" gigante (olho, sombra, objeto).
    if (glyphs.any((r) => r.height > median * 3 || r.width > bw * 0.9)) return false;

    // Linhas de texto: agrupa por centro vertical.
    final rows = <List<_IRect>>[];
    for (final r in [...similar]..sort((a, b) => a.top.compareTo(b.top))) {
      final cy = (r.top + r.bottom) / 2;
      final row = rows.isEmpty ? null : rows.last;
      if (row != null && (cy - (row.first.top + row.first.bottom) / 2).abs() <= median * 0.6) {
        row.add(r);
      } else {
        rows.add([r]);
      }
    }
    // Texto: linhas com várias letras/palavras coladas e alinhadas, ou (página
    // reduzida, palavras grudadas) várias linhas de uma palavra larga,
    // centralizadas umas sob as outras. Traços soltos de um desenho (rugas,
    // cabelo, olhos) ficam espalhados e desalinhados.
    bool textRow(List<_IRect> row) {
      if (row.length < 2) return false;
      row.sort((a, b) => a.left.compareTo(b.left));
      final span = row.last.right - row.first.left;
      final covered = row.fold<int>(0, (s, r) => s + r.width);
      if (covered < span * 0.5) return false;
      for (var i = 1; i < row.length; i++) {
        if (row[i].left - row[i - 1].right > median * 1.6) return false;
      }
      // Letras de uma linha começam e terminam quase na mesma altura.
      final tops = row.map((r) => r.top).toList()..sort();
      final bottoms = row.map((r) => r.bottom).toList()..sort();
      final tolerance = math.max(2, median * 0.35);
      final alignedTop = row.where((r) => (r.top - tops[tops.length ~/ 2]).abs() <= tolerance).length;
      final alignedBottom = row.where((r) => (r.bottom - bottoms[bottoms.length ~/ 2]).abs() <= tolerance).length;
      return alignedTop >= row.length * 0.7 && alignedBottom >= row.length * 0.7;
    }

    final grouped = rows.where(textRow).fold<int>(0, (s, row) => s + row.length);
    final wordRows = grouped >= 3 && grouped >= similar.length * 0.7;
    var stacked = false;
    if (!wordRows && rows.length >= 3 && rows.every((row) => row.length == 1)) {
      final words = rows.map((row) => row.first).toList();
      final mean = words.map((r) => (r.left + r.right) / 2).reduce((a, b) => a + b) / words.length;
      stacked = words.every((r) => (((r.left + r.right) / 2) - mean).abs() <= bw * 0.08 && r.width >= r.height * 2);
    }
    if (!wordRows && !stacked) return false;

    // Bloco de texto mais ou menos centralizado e com largura razoável.
    final block = similar.reduce((a, b) => a.union(b));
    final cx = (block.left + block.right) / 2 / bw;
    final cy = (block.top + block.bottom) / 2 / bh;
    if (cx < 0.25 || cx > 0.75 || cy < 0.2 || cy > 0.8) return false;
    if (block.width < bw * 0.25) return false;
    return true;
  }

  static List<_IRect> _mergeOverlapping(List<_IRect> boxes) {
    final list = [...boxes];
    var merged = true;
    while (merged) {
      merged = false;
      outer:
      for (var i = 0; i < list.length; i++) {
        for (var j = i + 1; j < list.length; j++) {
          if (list[i].overlaps(list[j])) {
            list[i] = list[i].union(list[j]);
            list.removeAt(j);
            merged = true;
            break outer;
          }
        }
      }
    }
    return list;
  }

  /// Agrupa em "linhas" (sobreposição vertical) e ordena cada linha na
  /// direção de leitura.
  static List<_IRect> _readingOrder(List<_IRect> boxes, bool rtl) {
    final sorted = [...boxes]..sort((a, b) => a.top.compareTo(b.top));
    final rows = <List<_IRect>>[];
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

  static int _verticalOverlap(_IRect a, _IRect b) => math.max(0, math.min(a.bottom, b.bottom) - math.max(a.top, b.top));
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
