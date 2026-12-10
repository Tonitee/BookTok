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
/// **Balões:** dentro de cada quadro, regiões claras conectadas, com formato
/// compacto (oval ou retângulo arredondado) e com texto escuro dentro.
class PanelDetector {
  const PanelDetector({this.maxSide = 800});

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

    final lum = Uint8List(small.width * small.height);
    var i = 0;
    for (final p in small) {
      lum[i++] = img.getLuminanceRgb(p.r, p.g, p.b).round().clamp(0, 255);
    }
    final grid = LumaGrid(small.width, small.height, lum);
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
      gutter[i] = bgCount >= span * 0.97;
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

  List<_IRect> _balloons(LumaGrid g, _IRect panel, bool rtl) {
    // Margem para não pegar a borda do quadro nem a calha.
    final inset = math.max(2, (math.min(panel.width, panel.height) * 0.02).round());
    final area = _IRect(panel.left + inset, panel.top + inset, panel.right - inset, panel.bottom - inset);
    if (area.width < 10 || area.height < 10) return const [];

    const light = 215;
    final w = area.width;
    final visited = Uint8List(w * area.height);
    final candidates = <_IRect>[];
    final panelArea = panel.area;
    final queue = <int>[];

    for (var y0 = 0; y0 < area.height; y0++) {
      for (var x0 = 0; x0 < w; x0++) {
        final idx0 = y0 * w + x0;
        if (visited[idx0] != 0 || g.at(area.left + x0, area.top + y0) < light) continue;

        // Flood fill da região clara.
        var count = 0, minX = x0, maxX = x0, minY = y0, maxY = y0;
        var touchesEdge = 0;
        queue
          ..clear()
          ..add(idx0);
        visited[idx0] = 1;
        while (queue.isNotEmpty) {
          final idx = queue.removeLast();
          final x = idx % w, y = idx ~/ w;
          count++;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
          if (x == 0 || y == 0 || x == w - 1 || y == area.height - 1) touchesEdge++;
          for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
            if (nx < 0 || ny < 0 || nx >= w || ny >= area.height) continue;
            final n = ny * w + nx;
            if (visited[n] != 0 || g.at(area.left + nx, area.top + ny) < light) continue;
            visited[n] = 1;
            queue.add(n);
          }
        }

        final box = _IRect(area.left + minX, area.top + minY, area.left + maxX + 1, area.top + maxY + 1);
        if (_looksLikeBalloon(g, box, count, panelArea, touchesEdge)) candidates.add(box);
      }
    }

    return _readingOrder(_mergeOverlapping(candidates), rtl);
  }

  bool _looksLikeBalloon(LumaGrid g, _IRect box, int lightPixels, int panelArea, int touchesEdge) {
    if (box.area < panelArea * 0.004 || box.area > panelArea * 0.35) return false;
    if (box.width < 8 || box.height < 6) return false;
    final aspect = box.width / box.height;
    if (aspect < 0.25 || aspect > 5) return false;
    // Muito encostado na borda do quadro costuma ser céu ou fundo.
    if (touchesEdge > (box.width + box.height) * 0.6) return false;

    // Região clara + texto dentro deve preencher boa parte da caixa (oval ≈ 78%).
    final interior = box.shrink(0.18);
    var dark = 0, lightIn = 0;
    for (var y = interior.top; y < interior.bottom; y++) {
      for (var x = interior.left; x < interior.right; x++) {
        final v = g.at(x, y);
        if (v < 110) {
          dark++;
        } else if (v >= 215) {
          lightIn++;
        }
      }
    }
    final inner = math.max(1, interior.area);
    final darkRatio = dark / inner;
    final lightRatio = lightIn / inner;
    final fill = lightPixels / box.area;
    return fill >= 0.4 && lightRatio >= 0.45 && darkRatio >= 0.02 && darkRatio <= 0.45;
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
  LumaGrid(this.width, this.height, this.data) : assert(data.length == width * height);

  final int width;
  final int height;
  final Uint8List data;

  int at(int x, int y) => data[y * width + x];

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
