import 'dart:math' as math;
import 'dart:typed_data';

import 'panel_detector.dart';

/// Retângulo em pixels da grade de texto.
class TextBox {
  const TextBox(this.left, this.top, this.right, this.bottom);
  final int left, top, right, bottom;

  int get width => right - left;
  int get height => bottom - top;
  int get area => width * height;
  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;

  bool overlaps(TextBox o) => left < o.right && o.left < right && top < o.bottom && o.top < bottom;

  TextBox union(TextBox o) =>
      TextBox(math.min(left, o.left), math.min(top, o.top), math.max(right, o.right), math.max(bottom, o.bottom));

  TextBox inflate(int d, int maxW, int maxH) =>
      TextBox(math.max(0, left - d), math.max(0, top - d), math.min(maxW, right + d), math.min(maxH, bottom + d));

  @override
  String toString() => 'TextBox($left, $top, $right, $bottom)';
}

/// Um trecho de texto achado na página e a área para dar zoom nele (o balão
/// inteiro quando o texto está num balão claro, senão o próprio texto).
class TextRegion {
  const TextRegion(this.text, this.target);
  final TextBox text;
  final TextBox target;
}

class _Glyph {
  _Glyph(this.left, this.top, this.right, this.bottom, this.pixels);
  final int left, top, right, bottom, pixels;
  int get width => right - left;
  int get height => bottom - top;
  double get cy => (top + bottom) / 2;

  /// Letras grudadas numa palavra viram um componente só.
  int get letters => math.max(1, (width / (height * 0.75)).round());
}

class _Line {
  _Line(this.glyphs);
  final List<_Glyph> glyphs;
  late final TextBox box = glyphs.map((g) => TextBox(g.left, g.top, g.right, g.bottom)).reduce((a, b) => a.union(b));
  late final int letters = glyphs.fold(0, (s, g) => s + g.letters);
  late final double height = () {
    final hs = glyphs.map((g) => g.height).toList()..sort();
    return hs[hs.length ~/ 2].toDouble();
  }();
}

/// Acha texto (letreiro de balão, recordatório, onomatopeia, texto numa
/// tela) sem IA: componentes de "tinta" com bom contraste contra o entorno,
/// do tamanho de letras, alinhados lado a lado em linhas, e linhas
/// empilhadas em blocos. Funciona com letra escura em fundo claro e letra
/// clara em fundo escuro ou colorido.
///
/// Desenhos (pele, roupa estampada, multidão) raramente formam várias
/// "letras" do mesmo tamanho, coladas e alinhadas na mesma linha de base.
class TextDetector {
  const TextDetector();

  /// Só para depuração (tool/guided_debug.dart): recebe cada bloco avaliado.
  static void Function(TextBox box, bool accepted, String info)? debugBlock;

  /// Contraste mínimo (em luminância) entre a letra e a média do entorno.
  static const _contrast = 38;

  List<TextRegion> detect(LumaGrid g) {
    final w = g.width, h = g.height;
    if (w < 40 || h < 40) return const [];
    final unit = math.min(w, h);
    final minH = math.max(5, (unit * 0.0055).round());
    final maxH = math.max(minH + 2, (unit * 0.07).round());

    final mean = _localMean(g, math.max(6, (unit * 0.018).round()));

    final lines = <_Line>[];
    for (final dark in [true, false]) {
      final glyphs = _glyphs(g, mean, dark, minH, maxH);
      lines.addAll(_lines(glyphs).where(_isTextLine));
    }
    final blocks = _blocks(lines);

    final regions = <TextRegion>[];
    for (final block in blocks) {
      final box = block.map((l) => l.box).reduce((a, b) => a.union(b));
      final ok = _looksLikeText(g, block);
      debugBlock?.call(box, ok, _describe(g, block));
      if (!ok) continue;
      final lineH = block.map((l) => l.height).reduce(math.max);
      regions.add(TextRegion(box, _target(g, box, lineH)));
    }
    return _merge(regions, w, h);
  }

  // ---------- Tinta ----------

  /// Média da luminância numa janela (2r+1)², via imagem integral.
  static Uint8List _localMean(LumaGrid g, int r) {
    final w = g.width, h = g.height;
    final integral = Uint32List((w + 1) * (h + 1));
    for (var y = 0; y < h; y++) {
      var row = 0;
      for (var x = 0; x < w; x++) {
        row += g.data[y * w + x];
        integral[(y + 1) * (w + 1) + x + 1] = integral[y * (w + 1) + x + 1] + row;
      }
    }
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      final y0 = math.max(0, y - r), y1 = math.min(h, y + r + 1);
      for (var x = 0; x < w; x++) {
        final x0 = math.max(0, x - r), x1 = math.min(w, x + r + 1);
        final sum =
            integral[y1 * (w + 1) + x1] -
            integral[y0 * (w + 1) + x1] -
            integral[y1 * (w + 1) + x0] +
            integral[y0 * (w + 1) + x0];
        out[y * w + x] = sum ~/ ((x1 - x0) * (y1 - y0));
      }
    }
    return out;
  }

  static List<_Glyph> _glyphs(LumaGrid g, Uint8List mean, bool dark, int minH, int maxH) {
    final w = g.width, h = g.height;
    final ink = Uint8List(w * h);
    for (var i = 0; i < w * h; i++) {
      final d = g.data[i] - mean[i];
      if (dark ? d <= -_contrast : d >= _contrast) ink[i] = 1;
    }

    final glyphs = <_Glyph>[];
    final stack = <int>[];
    for (var start = 0; start < w * h; start++) {
      if (ink[start] != 1) continue;
      ink[start] = 2;
      stack
        ..clear()
        ..add(start);
      var minX = w, maxX = -1, minY = h, maxY = -1, count = 0;
      var tooBig = false;
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        final x = i % w, y = i ~/ w;
        count++;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        if (maxY - minY > maxH * 2 || maxX - minX > maxH * 8) tooBig = true;
        if (x + 1 < w && ink[i + 1] == 1) {
          ink[i + 1] = 2;
          stack.add(i + 1);
        }
        if (x > 0 && ink[i - 1] == 1) {
          ink[i - 1] = 2;
          stack.add(i - 1);
        }
        if (y + 1 < h && ink[i + w] == 1) {
          ink[i + w] = 2;
          stack.add(i + w);
        }
        if (y > 0 && ink[i - w] == 1) {
          ink[i - w] = 2;
          stack.add(i - w);
        }
      }
      if (tooBig) continue;
      final gw = maxX - minX + 1, gh = maxY - minY + 1;
      if (gh < minH || gh > maxH) continue;
      if (gw > gh * 5) continue;
      final fill = count / (gw * gh);
      // Mancha sólida (olho, sombra, botão) não é letra; "I" e "l" são finos.
      if (fill > 0.85 && gw > gh * 0.4) continue;
      if (fill < 0.12) continue;
      glyphs.add(_Glyph(minX, minY, maxX + 1, maxY + 1, count));
    }
    return glyphs;
  }

  // ---------- Linhas e blocos ----------

  /// Liga letras vizinhas: altura parecida, lado a lado, na mesma linha de
  /// base (ou no mesmo topo, por causa de minúsculas com perna).
  static List<_Line> _lines(List<_Glyph> glyphs) {
    glyphs.sort((a, b) => a.left.compareTo(b.left));
    final parent = List<int>.generate(glyphs.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    for (var i = 0; i < glyphs.length; i++) {
      final a = glyphs[i];
      for (var j = i + 1; j < glyphs.length; j++) {
        final b = glyphs[j];
        final hMax = math.max(a.height, b.height), hMin = math.min(a.height, b.height);
        // Ordenado por `left`: daqui em diante só fica mais longe de `a`.
        if (b.left - a.right > a.height * 1.8) break;
        if (b.left - a.right > hMax) continue;
        if (hMax > hMin * 1.8) continue;
        final gap = b.left - a.right;
        if (gap < -math.min(a.width, b.width) * 0.5) continue;
        final tol = hMax * 0.28;
        final sameBase = (a.bottom - b.bottom).abs() <= tol;
        final sameTop = (a.top - b.top).abs() <= tol;
        if (!sameBase && !sameTop) continue;
        if ((a.cy - b.cy).abs() > hMax * 0.45) continue;
        parent[find(j)] = find(i);
      }
    }

    final groups = <int, List<_Glyph>>{};
    for (var i = 0; i < glyphs.length; i++) {
      groups.putIfAbsent(find(i), () => []).add(glyphs[i]);
    }
    return [
      for (final group in groups.values)
        if (group.length >= 2) _Line(group),
    ].where((l) => l.letters >= 3).toList();
  }

  /// Junta linhas empilhadas (texto de várias linhas no mesmo balão).
  static List<List<_Line>> _blocks(List<_Line> lines) {
    lines.sort((a, b) => a.box.top.compareTo(b.box.top));
    final parent = List<int>.generate(lines.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    for (var i = 0; i < lines.length; i++) {
      final a = lines[i];
      for (var j = i + 1; j < lines.length; j++) {
        final b = lines[j];
        final hMax = math.max(a.height, b.height);
        if (b.box.top - a.box.bottom > hMax * 1.2) break;
        if (hMax > math.min(a.height, b.height) * 1.7) continue;
        final gap = b.box.top - a.box.bottom;
        if (gap < -hMax * 0.5) {
          // Linhas sobrepostas (as duas polaridades do mesmo texto, ou letras
          // de contorno): só junta se uma cobre a outra.
          if (!a.box.overlaps(b.box)) continue;
        }
        final overlap = math.min(a.box.right, b.box.right) - math.max(a.box.left, b.box.left);
        // Texto centralizado: as linhas se sobrepõem na horizontal.
        if (overlap < math.min(a.box.width, b.box.width) * 0.3) continue;
        parent[find(j)] = find(i);
      }
    }
    final groups = <int, List<_Line>>{};
    for (var i = 0; i < lines.length; i++) {
      groups.putIfAbsent(find(i), () => []).add(lines[i]);
    }
    return groups.values.toList();
  }

  /// Linha de letreiro: letras de altura quase igual, bem juntas. Traços de
  /// um desenho (estampa de roupa, carros, multidão) que por acaso se alinham
  /// variam muito de tamanho ou ficam espaçados.
  static bool _isTextLine(_Line line) {
    if (line.glyphs.length < 3) return false;
    final h = line.height;
    final similar = line.glyphs.where((g) => g.height >= h * 0.75 && g.height <= h * 1.3).length;
    if (similar < line.glyphs.length * 0.7) return false;
    if (line.glyphs.any((g) => g.height > h * 1.6)) return false;
    final gaps = _gaps(line)..sort();
    // Letras quase não se sobrepõem; manchas de um desenho, sim.
    if (gaps.where((v) => v < -h * 0.2).length * 3 > gaps.length) return false;
    if (gaps[gaps.length ~/ 2] > h * 0.4) return false;
    return gaps.last <= h;
  }

  /// Última peneira: uma linha só (onomatopeia, "NÃO!") precisa de mais
  /// letras que um bloco de várias linhas.
  static bool _looksLikeText(LumaGrid g, List<_Line> block) {
    if (block.length >= 2) return true;
    return block.single.glyphs.length >= 4;
  }

  static String _describe(LumaGrid g, List<_Line> block) => [
    for (final l in block)
      'L h=${l.height} n=${l.glyphs.length} let=${l.letters} gaps=${_gaps(l)} hs=${l.glyphs.map((g) => g.height).toList()}',
  ].join(' | ');

  static List<int> _gaps(_Line l) {
    final gs = [...l.glyphs]..sort((a, b) => a.left.compareTo(b.left));
    return [for (var i = 1; i < gs.length; i++) gs[i].left - gs[i - 1].right];
  }

  // ---------- Alvo do zoom ----------

  /// O texto com uma folga de uma linha em volta (a leitura guiada ainda
  /// aumenta um pouco). Seguir o "papel" do balão às vezes vazava pelo
  /// rabicho ou por um fundo claro e dava zoom no lugar errado.
  static TextBox _target(LumaGrid g, TextBox text, double lineH) =>
      text.inflate(math.max(2, lineH.round()), g.width, g.height);

  // ---------- Junção ----------

  static List<TextRegion> _merge(List<TextRegion> regions, int w, int h) {
    final list = [...regions];
    var merged = true;
    while (merged) {
      merged = false;
      outer:
      for (var i = 0; i < list.length; i++) {
        for (var j = i + 1; j < list.length; j++) {
          if (list[i].target.overlaps(list[j].target)) {
            // Pedaços do mesmo texto (linhas com tamanhos diferentes,
            // minúsculas numa tela) viram um alvo só.
            list[i] = TextRegion(list[i].text.union(list[j].text), list[i].target.union(list[j].target));
            list.removeAt(j);
            merged = true;
            break outer;
          }
        }
      }
    }
    return list;
  }
}
