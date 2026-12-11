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
