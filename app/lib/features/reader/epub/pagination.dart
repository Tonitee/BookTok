import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';

/// Faixa vertical ocupada por algo que não pode ser cortado (uma linha de
/// texto, uma imagem).
typedef Span = ({double top, double bottom});

/// Onde começa cada página de um conteúdo com [contentHeight] de altura,
/// numa janela de [pageHeight]. As quebras caem entre as faixas de [atoms],
/// para nenhuma linha ficar cortada; só o que for mais alto que a página
/// inteira (uma imagem grande) é dividido.
List<double> pageStarts(List<Span> atoms, double contentHeight, double pageHeight) {
  const eps = 0.5;
  if (pageHeight <= 0 || contentHeight <= pageHeight + eps) return const [0];

  // Junta o que se sobrepõe (pedaços da mesma linha com estilos diferentes).
  final sorted = [...atoms.where((a) => a.bottom - a.top > 0)]..sort((a, b) => a.top.compareTo(b.top));
  final rows = <Span>[];
  for (final a in sorted) {
    if (rows.isNotEmpty && a.top < rows.last.bottom - eps) {
      final last = rows.removeLast();
      rows.add((top: last.top, bottom: a.bottom > last.bottom ? a.bottom : last.bottom));
    } else {
      rows.add(a);
    }
  }

  final starts = <double>[0];
  var s = 0.0;
  for (final r in rows) {
    if (r.bottom <= s + pageHeight + eps) continue;
    if (r.top > s + eps) {
      s = r.top;
      starts.add(s);
    }
    while (r.bottom > s + pageHeight + eps) {
      s += pageHeight;
      starts.add(s);
    }
  }
  return starts;
}

/// Índice da página que contém [offset].
int pageAt(List<double> starts, double offset) {
  var page = 0;
  for (var i = 0; i < starts.length; i++) {
    if (starts[i] <= offset + 1) page = i;
  }
  return page;
}

/// Linhas de texto e folhas (imagens etc.) renderizadas dentro de [root],
/// nas coordenadas de [root].
List<Span> collectSpans(RenderBox root) {
  final out = <Span>[];
  void add(Rect r) => out.add((top: r.top, bottom: r.bottom));

  void visit(RenderObject o) {
    if (o is RenderParagraph) {
      if (!o.hasSize) return;
      final length = o.text.toPlainText().length;
      final transform = o.getTransformTo(root);
      for (final box in o.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: length),
        // Altura da linha inteira (com o espaçamento), não só a dos glifos.
        boxHeightStyle: BoxHeightStyle.max,
      )) {
        add(MatrixUtils.transformRect(transform, box.toRect()));
      }
      return;
    }
    var hasChildren = false;
    o.visitChildren((child) {
      hasChildren = true;
      visit(child);
    });
    if (!hasChildren && o is RenderBox && o.hasSize && o.size.height > 0) {
      add(MatrixUtils.transformRect(o.getTransformTo(root), Offset.zero & o.size));
    }
  }

  visit(root);
  return out;
}

/// Parágrafos renderizados dentro de [root], na ordem do texto, com o
/// tamanho do texto de cada um. Serve para marcar uma posição no capítulo
/// pelo texto (o caractere no topo da página), que não muda quando a fonte,
/// o tamanho da tela ou as imagens mudam a altura do conteúdo.
List<RenderParagraph> collectParagraphs(RenderBox root) {
  final out = <RenderParagraph>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph) {
      if (o.hasSize) out.add(o);
      return;
    }
    o.visitChildren(visit);
  }

  visit(root);
  return out;
}

/// Caractere do capítulo (contando o texto de todos os parágrafos em ordem)
/// que está na altura [y] de [root], ou o primeiro depois dela. `null` se não
/// há texto renderizado.
int? textOffsetAt(RenderBox root, double y) {
  final paragraphs = collectParagraphs(root);
  if (paragraphs.isEmpty) return null;
  var before = 0;
  for (final p in paragraphs) {
    final length = p.text.toPlainText().length;
    final rect = MatrixUtils.transformRect(p.getTransformTo(root), Offset.zero & p.size);
    if (rect.bottom > y + 1) {
      if (rect.top >= y) return before;
      // Um pouco abaixo de y, para cair na linha que começa ali.
      final local = MatrixUtils.transformPoint(
        Matrix4.tryInvert(p.getTransformTo(root)) ?? Matrix4.identity(),
        Offset(0, y + 2),
      );
      final pos = p.getPositionForOffset(Offset(0, local.dy));
      return before + pos.offset.clamp(0, length);
    }
    before += length;
  }
  return before;
}

/// Altura (em [root]) da linha onde está o caractere [offset] do capítulo.
/// `null` se o texto renderizado ainda não chega até ele.
double? yForTextOffset(RenderBox root, int offset) {
  var before = 0;
  for (final p in collectParagraphs(root)) {
    final length = p.text.toPlainText().length;
    if (offset < before + length) {
      final local = offset - before;
      final caret = p.getOffsetForCaret(TextPosition(offset: local), Rect.zero);
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: local, extentOffset: (local + 1).clamp(0, length)),
        boxHeightStyle: BoxHeightStyle.max,
      );
      final top = boxes.isNotEmpty ? boxes.first.top : caret.dy;
      return MatrixUtils.transformPoint(p.getTransformTo(root), Offset(0, top)).dy;
    }
    before += length;
  }
  return null;
}
