import 'dart:math' as math;

import 'package:flutter/rendering.dart';

/// Texto de uma página que dá para selecionar, nas coordenadas de uma caixa
/// "anfitriã" (onde a camada de seleção é desenhada). As posições são
/// índices de caractere; cada leitor (EPUB, PDF) tem a sua implementação.
abstract class SelectableTextLayout {
  /// Caractere mais perto de [local]. Com [maxDistance], só se houver texto
  /// a essa distância (para um toque longo no branco não selecionar nada).
  int? indexAt(Offset local, {double? maxDistance});

  /// Palavra que contém [index] (início inclusivo, fim exclusivo).
  TextRange wordAt(int index);

  /// Retângulos (um por linha) que cobrem os caracteres de [start] a [end].
  List<Rect> rectsFor(int start, int end);

  String textFor(int start, int end);
}

final _wordChar = RegExp(r"[\p{L}\p{N}\p{M}'’_-]", unicode: true);

/// Palavra em volta de [index] em [text], olhando letras, números e apóstrofos.
TextRange wordIn(String text, int index) {
  if (text.isEmpty) return const TextRange(start: 0, end: 0);
  var i = index.clamp(0, text.length - 1);
  if (!_wordChar.hasMatch(text[i])) {
    // Toque logo depois de uma palavra (no espaço): pega a anterior.
    if (i > 0 && _wordChar.hasMatch(text[i - 1])) {
      i--;
    } else {
      return TextRange(start: i, end: i + 1);
    }
  }
  var s = i, e = i + 1;
  while (s > 0 && _wordChar.hasMatch(text[s - 1])) {
    s--;
  }
  while (e < text.length && _wordChar.hasMatch(text[e])) {
    e++;
  }
  return TextRange(start: s, end: e);
}

/// Distância de [p] até [r] (0 se dentro), pesando mais a vertical para
/// preferir a linha onde o dedo está.
double _distance(Rect r, Offset p) {
  final dx = p.dx < r.left ? r.left - p.dx : (p.dx > r.right ? p.dx - r.right : 0.0);
  final dy = p.dy < r.top ? r.top - p.dy : (p.dy > r.bottom ? p.dy - r.bottom : 0.0);
  return math.sqrt(dx * dx + 4 * dy * dy);
}

/// Texto do capítulo EPUB: os parágrafos renderizados que aparecem na página
/// atual ([visible], nas coordenadas de [host]). Os índices contam o texto de
/// todos os parágrafos do capítulo, como em `textOffsetAt`.
class ParagraphTextLayout implements SelectableTextLayout {
  ParagraphTextLayout._(this._paragraphs, this.visible);

  /// Monta a partir da árvore de renderização: [content] é a caixa com o HTML
  /// do capítulo; [host] é onde a seleção será desenhada.
  factory ParagraphTextLayout.of({required RenderBox host, required RenderBox content, required Rect visible}) {
    final list = <_Para>[];
    var base = 0;
    void visit(RenderObject o) {
      if (o is RenderParagraph) {
        final text = o.text.toPlainText();
        if (o.hasSize && o.attached) {
          final toHost = o.getTransformTo(host);
          final rect = MatrixUtils.transformRect(toHost, Offset.zero & o.size);
          if (rect.overlaps(visible) && text.trim().isNotEmpty) {
            list.add(_Para(o, toHost, Matrix4.tryInvert(toHost) ?? Matrix4.identity(), base, text, rect));
          }
        }
        base += text.length;
        return;
      }
      o.visitChildren(visit);
    }

    visit(content);
    return ParagraphTextLayout._(list, visible);
  }

  final List<_Para> _paragraphs;
  final Rect visible;

  bool get isEmpty => _paragraphs.isEmpty;

  /// Parágrafo do caractere [index]. Na divisa entre dois (fim de um =
  /// começo do outro), fica com o que tem uma palavra encostada ali.
  _Para? _paraOf(int index) {
    for (var i = 0; i < _paragraphs.length; i++) {
      final p = _paragraphs[i];
      final end = p.base + p.text.length;
      if (index < end) return p;
      if (index == end) {
        final next = i + 1 < _paragraphs.length ? _paragraphs[i + 1] : null;
        final nextStartsHere = next != null && next.base == index && _wordChar.hasMatch(next.text[0]);
        return nextStartsHere ? next : p;
      }
    }
    return _paragraphs.isEmpty ? null : _paragraphs.last;
  }

  @override
  int? indexAt(Offset local, {double? maxDistance}) {
    if (_paragraphs.isEmpty) return null;
    final point = Offset(local.dx.clamp(visible.left, visible.right), local.dy.clamp(visible.top, visible.bottom - 1));
    _Para? best;
    var bestD = double.infinity;
    for (final p in _paragraphs) {
      final d = _distance(p.rect, point);
      if (d < bestD) {
        best = p;
        bestD = d;
      }
    }
    final p = best!;
    final inPara = MatrixUtils.transformPoint(p.fromHost, point);
    final pos = p.render.getPositionForOffset(inPara);
    final index = p.base + pos.offset.clamp(0, p.text.length);
    if (maxDistance != null) {
      // Confere se há um caractere de verdade perto do dedo.
      final i = index.clamp(p.base, p.base + p.text.length - 1);
      final boxes = [...rectsFor(i, i + 1), ...rectsFor(math.max(p.base, i - 1), i)];
      if (boxes.every((b) => _distance(b, local) > maxDistance)) return null;
    }
    return index;
  }

  @override
  TextRange wordAt(int index) {
    final p = _paraOf(index);
    if (p == null) return TextRange(start: index, end: index);
    final w = wordIn(p.text, index - p.base);
    return TextRange(start: p.base + w.start, end: p.base + w.end);
  }

  @override
  List<Rect> rectsFor(int start, int end) {
    final out = <Rect>[];
    for (final p in _paragraphs) {
      final s = math.max(start, p.base) - p.base;
      final e = math.min(end, p.base + p.text.length) - p.base;
      if (e <= s) continue;
      for (final box in p.render.getBoxesForSelection(TextSelection(baseOffset: s, extentOffset: e))) {
        final r = MatrixUtils.transformRect(p.toHost, box.toRect()).intersect(visible);
        if (r.width > 0 && r.height > 0) out.add(r);
      }
    }
    return _mergeLines(out);
  }

  @override
  String textFor(int start, int end) {
    final parts = <String>[];
    for (final p in _paragraphs) {
      final s = math.max(start, p.base) - p.base;
      final e = math.min(end, p.base + p.text.length) - p.base;
      if (e > s) parts.add(p.text.substring(s, e));
    }
    // Cada parágrafo renderizado é um bloco do HTML.
    return parts.join('\n\n');
  }
}

class _Para {
  _Para(this.render, this.toHost, this.fromHost, this.base, this.text, this.rect);

  final RenderParagraph render;
  final Matrix4 toHost;
  final Matrix4 fromHost;
  final int base;
  final String text;
  final Rect rect;
}

/// Texto de uma página de PDF: o texto completo e o retângulo de cada
/// caractere, já na escala da página desenhada.
class CharRectsTextLayout implements SelectableTextLayout {
  CharRectsTextLayout(this.text, this.rects) : assert(text.length == rects.length);

  final String text;
  final List<Rect> rects;

  bool get isEmpty => text.trim().isEmpty;

  bool _usable(int i) => !rects[i].isEmpty && text[i].trim().isNotEmpty;

  @override
  int? indexAt(Offset local, {double? maxDistance}) {
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < rects.length; i++) {
      if (!_usable(i)) continue;
      final d = _distance(rects[i], local);
      if (d < bestD) {
        best = i;
        bestD = d;
        if (d == 0) break;
      }
    }
    if (best == null || (maxDistance != null && bestD > maxDistance)) return null;
    // Metade direita do caractere: a posição é depois dele.
    return local.dx > rects[best].center.dx && bestD == 0 ? best + 1 : best;
  }

  @override
  TextRange wordAt(int index) => wordIn(text, index);

  @override
  List<Rect> rectsFor(int start, int end) {
    final out = <Rect>[];
    for (var i = math.max(0, start); i < math.min(end, rects.length); i++) {
      if (!rects[i].isEmpty && text[i] != '\n') out.add(rects[i]);
    }
    return _mergeLines(out);
  }

  @override
  String textFor(int start, int end) => text.substring(start.clamp(0, text.length), end.clamp(0, text.length));
}

/// Junta retângulos vizinhos da mesma linha num só.
List<Rect> _mergeLines(List<Rect> rects) {
  final out = <Rect>[];
  for (final r in rects) {
    if (out.isNotEmpty) {
      final last = out.last;
      final overlap = math.min(last.bottom, r.bottom) - math.max(last.top, r.top);
      final sameLine = overlap > 0.5 * math.min(last.height, r.height);
      if (sameLine && r.left <= last.right + last.height && r.right >= last.left - last.height) {
        out[out.length - 1] = last.expandToInclude(r);
        continue;
      }
    }
    out.add(r);
  }
  return out;
}
