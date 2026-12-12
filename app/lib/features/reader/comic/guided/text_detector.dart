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
  const TextRegion(this.text, this.target, {this.inBalloon = false});
  final TextBox text;
  final TextBox target;

  /// [target] é o contorno de um balão (ou recordatório) achado em volta do texto.
  final bool inBalloon;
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
      final lineH = block.map((l) => l.height).reduce(math.max);
      final balloon = _balloon(g, [for (final l in block) l.box], box, lineH);
      final contrast = _blockContrast(g, box);
      final ok = _looksLikeText(g, block, balloon != null, contrast);
      debugBlock?.call(box, ok, '${balloon != null ? 'BALAO ' : ''}c=$contrast ${_describe(g, block)}');
      if (!ok) continue;
      regions.add(TextRegion(box, balloon ?? box.inflate(math.max(2, lineH.round()), w, h), inBalloon: balloon != null));
    }
    return _merge(regions, w, h);
  }

  /// Alvos a partir de texto achado por OCR (ML Kit no celular), em pixels
  /// de [g]. O OCR só faz o papel de achar as linhas (é ele que sabe o que é
  /// letra em qualquer estilo de desenho); daqui em diante é o mesmo caminho
  /// da heurística: linhas empilhadas viram blocos, cada bloco acha o seu
  /// balão, e balões colados ficam separados. Os blocos do OCR são ignorados
  /// porque ele às vezes junta balões vizinhos num bloco só.
  List<TextRegion> fromTextBlocks(LumaGrid g, List<List<TextBox>> blocks) {
    final lines = [
      for (final b in blocks)
        for (final l in b)
          if (l.width > 0 && l.height > 0) _Line([_Glyph(l.left, l.top, l.right, l.bottom, l.area)]),
    ];
    final found = <(TextBox, double, TextBox?)>[];
    for (final block in _blocks(lines)) {
      final box = block.map((l) => l.box).reduce((a, b) => a.union(b));
      final lineH = block.map((l) => l.height).reduce(math.max);
      final balloon = _balloon(g, [for (final l in block) l.box], box, lineH);
      // O OCR às vezes lê textura do desenho como letra: sem tinta forte, fora.
      final contrast = _blockContrast(g, box);
      final ok = contrast >= (balloon != null ? 60 : 100);
      debugBlock?.call(box, ok, 'ocr ${balloon != null ? 'BALAO ' : ''}c=$contrast');
      if (ok) found.add((box, lineH, balloon));
    }
    final regions = <TextRegion>[];
    for (final (box, lineH, balloon) in found) {
      final loose = box.inflate(math.max(2, lineH.round()), g.width, g.height);
      if (balloon == null) {
        regions.add(TextRegion(box, loose));
        continue;
      }
      // Dois blocos de texto na mesma região clara são balões colados (o
      // contorno se sobrepõe e a abertura não separa): cada um fica com o
      // seu texto e meia linha de folga, sem sair da região.
      final shared = found.any((o) => o.$1 != box && o.$3 != null && _overlapFraction(o.$3!, balloon) >= 0.5);
      if (!shared) {
        regions.add(TextRegion(box, balloon, inBalloon: true));
        continue;
      }
      final half = box.inflate(math.max(2, (lineH * 0.5).round()), g.width, g.height);
      regions.add(TextRegion(
          box,
          TextBox(math.max(balloon.left, half.left), math.max(balloon.top, half.top), math.min(balloon.right, half.right),
              math.min(balloon.bottom, half.bottom)),
          inBalloon: true));
    }
    return _merge(regions, g.width, g.height);
  }

  /// Quanto [a] e [b] se cobrem, em fração da menor.
  static double _overlapFraction(TextBox a, TextBox b) {
    final w = math.min(a.right, b.right) - math.max(a.left, b.left);
    final h = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
    if (w <= 0 || h <= 0) return 0;
    return w * h / math.max(1, math.min(a.area, b.area));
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
    // Duas peças só valem se forem letras coladas ("GOD." em itálico).
    if (line.glyphs.length < 2 || line.glyphs.length == 2 && line.letters < 3) return false;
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
  /// Contraste do letreiro: distância entre o fundo (mediana) e a tinta
  /// mais forte (percentil 5 ou 95) dentro do bloco.
  static int _blockContrast(LumaGrid g, TextBox box) {
    final lums = <int>[];
    for (var y = box.top; y < box.bottom; y++) {
      for (var x = box.left; x < box.right; x++) {
        lums.add(g.data[y * g.width + x]);
      }
    }
    if (lums.isEmpty) return 0;
    lums.sort();
    final mid = lums[lums.length ~/ 2];
    return math.max(mid - lums[lums.length * 5 ~/ 100], lums[lums.length * 95 ~/ 100] - mid);
  }

  static bool _looksLikeText(LumaGrid g, List<_Line> block, bool inBalloon, int contrast) {
    if (inBalloon) {
      // Letreiro de balão tem tinta forte; uma "região" de pele ou de parede
      // com riscos parecidos com letras, não.
      if (contrast < 90) return false;
      if (block.length == 1) {
        final line = block.single;
        if (line.letters < 3) return false;
        // Duas peças (letras coladas, como "GOD."): só com tinta bem preta.
        if (line.glyphs.length == 2 && contrast < 180) return false;
      }
      if (contrast >= 140) return true;
      // Tinta mais fraca (texto pequeno em recordatório colorido): letras
      // miúdas e regulares. Letras grandes e apagadas costumam ser janelas,
      // óculos ou placas no desenho.
      final unit = math.min(g.width, g.height);
      return block.every((l) => l.height <= unit * 0.02 && _isRegular(l, 0.75, 1.3)) &&
          block.any((l) => l.glyphs.length >= 4);
    }
    // Fora de balão (recordatório sem contorno, onomatopeia, placa) o desenho
    // engana mais: pede contraste alto e letras bem regulares.
    if (contrast < 120) return false;
    if (block.length == 1 && block.single.glyphs.length < 4) return false;
    return block.every((l) => l.glyphs.length >= 3 && _isRegular(l, 0.7, 1.35));
  }

  /// Letras da mesma altura, sem buracos grandes nem sobreposição.
  static bool _isRegular(_Line line, double minH, double maxH) {
    final h = line.height;
    final gaps = _gaps(line);
    if (gaps.any((v) => v > h * 0.8 || v < -h * 0.25)) return false;
    return line.glyphs.every((g) => g.height >= h * minH && g.height <= h * maxH);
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

  /// O balão (ou recordatório) em volta do texto: a região de cor parecida
  /// com o fundo das letras, crescendo a partir delas. Uma "abertura"
  /// morfológica corta o rabicho e as pontes estreitas entre balões colados,
  /// então cada balão vira um alvo. Se a região vazar (balão sem contorno
  /// sobre um fundo da mesma cor), fica o texto com uma linha de folga.
  /// [lines]: todo texto que conta como "papel" (as letras não furam o
  /// balão); [seeds]: as linhas de onde o balão cresce (padrão: [lines]).
  static TextBox? _balloon(LumaGrid g, List<TextBox> lines, TextBox text, double lineH, {List<TextBox>? seeds}) {
    // Fundo das letras: a mediana de uma moldura fina logo em volta do bloco
    // (dentro dele, letras grossas podem ser maioria) ou, se não der, a
    // mediana dentro do bloco (recordatório com margem mais fina que a moldura).
    final ring = text.inflate(math.max(1, (lineH * 0.3).round()), g.width, g.height);
    final tried = <(int, int)>[];
    for (final outside in [true, false]) {
      final bg = _median(g, outside ? ring : text, outside ? text : null);
      if (bg == null || tried.any((t) => (t.$1 - bg.$1).abs() < 15 && (t.$2 - bg.$2).abs() < 15)) continue;
      tried.add(bg);
      final box = _balloonWith(g, lines, seeds ?? lines, text, lineH, bg.$1, bg.$2);
      if (box != null) return box;
    }
    return null;
  }

  /// Mediana de luminância e de cor em [box], sem os pixels de [hole].
  static (int, int)? _median(LumaGrid g, TextBox box, TextBox? hole) {
    final lums = <int>[], chromas = <int>[];
    final chroma = g.chroma;
    for (var y = box.top; y < box.bottom; y++) {
      for (var x = box.left; x < box.right; x++) {
        if (hole != null && x >= hole.left && x < hole.right && y >= hole.top && y < hole.bottom) continue;
        final i = y * g.width + x;
        lums.add(g.data[i]);
        if (chroma != null) chromas.add(chroma[i]);
      }
    }
    if (lums.isEmpty) return null;
    lums.sort();
    chromas.sort();
    return (lums[lums.length ~/ 2], chromas.isEmpty ? 0 : chromas[chromas.length ~/ 2]);
  }

  static TextBox? _balloonWith(
      LumaGrid g, List<TextBox> lines, List<TextBox> seeds, TextBox text, double lineH, int bg, int bgC) {
    // Uma linha sozinha (OCR) pode estar num balão de muitas linhas: janela maior.
    final pad = (lineH * (seeds.length == 1 && lines.length > 1 ? 14 : 6)).round();
    final win = text.inflate(pad, g.width, g.height);
    final ww = win.width, wh = win.height;
    if (ww <= 0 || wh <= 0) return null;
    final chroma = g.chroma;

    // Máscara local: parecido com o fundo, ou dentro das linhas de texto.
    final mask = Uint8List(ww * wh);
    for (var y = 0; y < wh; y++) {
      final gy = win.top + y;
      for (var x = 0; x < ww; x++) {
        final gx = win.left + x;
        final i = gy * g.width + gx;
        var similar = (g.data[i] - bg).abs() <= 30;
        if (similar && chroma != null) similar = (chroma[i] - bgC).abs() <= 36;
        mask[y * ww + x] = similar ? 1 : 0;
      }
    }
    for (final b in lines) {
      for (var y = math.max(b.top - 1, win.top); y < math.min(b.bottom + 1, win.bottom); y++) {
        for (var x = math.max(b.left - 1, win.left); x < math.min(b.right + 1, win.right); x++) {
          mask[(y - win.top) * ww + (x - win.left)] = 1;
        }
      }
    }

    // Abertura: corta o que tiver menos de ~1 linha de largura.
    final r = math.max(1, (lineH * 0.5).round());
    final opened = _dilate(_erode(mask, ww, wh, r), ww, wh, r);
    for (var i = 0; i < opened.length; i++) {
      opened[i] &= mask[i];
    }
    // As linhas de texto ficam sempre (num recordatório justo a abertura
    // apagaria a faixa inteira de uma linha só).
    for (final b in lines) {
      for (var y = math.max(b.top, win.top); y < math.min(b.bottom, win.bottom); y++) {
        for (var x = math.max(b.left, win.left); x < math.min(b.right, win.right); x++) {
          opened[(y - win.top) * ww + (x - win.left)] = 1;
        }
      }
    }

    final first = _region(opened, ww, wh, win, g, seeds, text, lineH);
    if (first != null) return first;
    // Recordatório justo: a margem em volta do texto é mais fina que a
    // abertura. Tenta sem abrir, mas só aceita uma caixa bem colada ao texto.
    final tight = _region(mask, ww, wh, win, g, seeds, text, lineH);
    if (tight == null) return null;
    if (tight.width > text.width + lineH * 3 || tight.height > text.height + lineH * 3) return null;
    return tight;
  }

  /// Componente da máscara que contém o meio das linhas de texto, se for um
  /// balão plausível.
  static TextBox? _region(
      Uint8List opened, int ww, int wh, TextBox win, LumaGrid g, List<TextBox> lines, TextBox text, double lineH) {
    final seeds = <int>[];
    for (final b in lines) {
      final y = ((b.top + b.bottom) ~/ 2) - win.top;
      for (var x = b.left - win.left; x < b.right - win.left; x++) {
        if (opened[y * ww + x] == 1) seeds.add(y * ww + x);
      }
    }
    if (seeds.isEmpty) return null;
    final seen = Uint8List(ww * wh);
    final stack = [...seeds];
    for (final i in seeds) {
      seen[i] = 1;
    }
    var minX = ww, maxX = -1, minY = wh, maxY = -1, count = 0;
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final x = i % ww, y = i ~/ ww;
      count++;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      for (final n in [if (x > 0) i - 1, if (x + 1 < ww) i + 1, if (y > 0) i - ww, if (y + 1 < wh) i + ww]) {
        if (opened[n] == 1 && seen[n] == 0) {
          seen[n] = 1;
          stack.add(n);
        }
      }
    }
    // Vazou até a borda da janela: não é um balão fechado.
    final touchesEdge = (minX == 0 && win.left > 0) ||
        (minY == 0 && win.top > 0) ||
        (maxX == ww - 1 && win.right < g.width) ||
        (maxY == wh - 1 && win.bottom < g.height);
    if (touchesEdge) return null;
    final box = TextBox(win.left + minX, win.top + minY, win.left + maxX + 1, win.top + maxY + 1);
    // Balão de verdade: compacto (elipse ou retângulo) e com o texto dentro.
    if (count < box.area * 0.5) return null;
    final inside = math.max(0, math.min(box.right, text.right) - math.max(box.left, text.left)) *
        math.max(0, math.min(box.bottom, text.bottom) - math.max(box.top, text.top));
    if (inside < text.area * 0.85) return null;
    // Sem margem nenhuma em volta do texto, a "região" é só o próprio letreiro.
    if (box.width < text.width + lineH * 0.6 && box.height < text.height + lineH * 0.6) return null;
    return box.inflate(math.max(1, (lineH * 0.25).round()), g.width, g.height);
  }

  /// Erosão com um quadrado de lado 2r+1 (separável, com somas acumuladas).
  static Uint8List _erode(Uint8List m, int w, int h, int r) => _morph(m, w, h, r, erode: true);

  static Uint8List _dilate(Uint8List m, int w, int h, int r) => _morph(m, w, h, r, erode: false);

  static Uint8List _morph(Uint8List m, int w, int h, int r, {required bool erode}) {
    Uint8List pass(Uint8List src, bool horizontal) {
      final out = Uint8List(w * h);
      final len = horizontal ? w : h, lines = horizontal ? h : w;
      final prefix = Int32List(len + 1);
      for (var l = 0; l < lines; l++) {
        int idx(int k) => horizontal ? l * w + k : k * w + l;
        for (var k = 0; k < len; k++) {
          prefix[k + 1] = prefix[k] + src[idx(k)];
        }
        for (var k = 0; k < len; k++) {
          final a = math.max(0, k - r), b = math.min(len, k + r + 1);
          final sum = prefix[b] - prefix[a];
          // Fora da imagem conta como "cheio" na erosão (não come pela borda).
          final full = erode ? sum == b - a : sum > 0;
          out[idx(k)] = full ? 1 : 0;
        }
      }
      return out;
    }

    return pass(pass(m, true), false);
  }

  // ---------- Junção ----------

  static List<TextRegion> _merge(List<TextRegion> regions, int w, int h) {
    final list = [...regions];
    var merged = true;
    while (merged) {
      merged = false;
      outer:
      for (var i = 0; i < list.length; i++) {
        for (var j = i + 1; j < list.length; j++) {
          if (_sameTarget(list[i], list[j])) {
            // Pedaços do mesmo texto (linhas com tamanhos diferentes,
            // minúsculas numa tela) viram um alvo só.
            list[i] = TextRegion(list[i].text.union(list[j].text), list[i].target.union(list[j].target),
                inBalloon: list[i].inBalloon || list[j].inBalloon);
            list.removeAt(j);
            merged = true;
            break outer;
          }
        }
      }
    }
    return list;
  }

  /// Dois textos viram um alvo só quando estão no mesmo balão: as áreas se
  /// cobrem em boa parte, ou o texto de um está dentro da área do outro.
  /// Balões vizinhos que só encostam continuam separados.
  static bool _sameTarget(TextRegion a, TextRegion b) {
    if (!a.target.overlaps(b.target)) return false;
    // Pedaços de um texto solto (linhas de tamanhos diferentes, letras
    // miúdas numa tela) que se encostam são o mesmo texto.
    if (!a.inBalloon && !b.inBalloon) return true;
    int inter(TextBox p, TextBox q) =>
        math.max(0, math.min(p.right, q.right) - math.max(p.left, q.left)).toInt() *
        math.max(0, math.min(p.bottom, q.bottom) - math.max(p.top, q.top)).toInt();
    final smaller = math.min(a.target.area, b.target.area);
    if (inter(a.target, b.target) >= smaller * 0.5) return true;
    return inter(a.text, b.target) >= a.text.area * 0.6 || inter(b.text, a.target) >= b.text.area * 0.6;
  }
}
