import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ui/glass.dart';
import 'selectable_text_layout.dart';

/// Estado de uma seleção de trecho em andamento: onde começou (a palavra do
/// toque longo) e o intervalo atual.
class QuoteSelection {
  const QuoteSelection({required this.layout, required this.anchor, required this.range, this.dragging = true});

  final SelectableTextLayout layout;

  /// Palavra do toque longo: continua selecionada enquanto o dedo arrasta.
  final TextRange anchor;
  final TextRange range;

  /// O dedo ainda está na tela (sem barra de ações).
  final bool dragging;

  /// Começa pela palavra em [local], ou `null` se não há texto ali.
  static QuoteSelection? start(SelectableTextLayout layout, Offset local) {
    final index = layout.indexAt(local, maxDistance: 28);
    if (index == null) return null;
    final word = layout.wordAt(index);
    if (word.end <= word.start) return null;
    return QuoteSelection(layout: layout, anchor: word, range: word);
  }

  /// O dedo do toque longo foi até [local]: estende a partir da palavra inicial.
  QuoteSelection extendTo(Offset local) {
    final index = layout.indexAt(local);
    if (index == null) return this;
    final word = layout.wordAt(index);
    final range = index < anchor.start
        ? TextRange(start: word.start, end: anchor.end)
        // Pega a palavra inteira e a pontuação até o dedo ("bolso.").
        : TextRange(start: anchor.start, end: math.max(anchor.end, math.max(word.end, index)));
    return QuoteSelection(layout: layout, anchor: anchor, range: range, dragging: dragging);
  }

  QuoteSelection withRange(TextRange range, {bool? dragging}) =>
      QuoteSelection(layout: layout, anchor: anchor, range: range, dragging: dragging ?? this.dragging);

  QuoteSelection settled() => withRange(range, dragging: false);

  String get text => layout.textFor(range.start, range.end);
}

/// Camada por cima da página com o trecho selecionado: realce, duas alças
/// para ajustar o começo e o fim e uma barra de vidro com "Copiar" e
/// "Criar post". Tocar fora fecha.
class QuoteSelectionLayer extends StatefulWidget {
  const QuoteSelectionLayer({
    super.key,
    required this.selection,
    required this.onChanged,
    required this.onDismiss,
    required this.onCreatePost,
    this.color,
  });

  final QuoteSelection selection;
  final ValueChanged<QuoteSelection> onChanged;
  final VoidCallback onDismiss;
  final ValueChanged<String> onCreatePost;

  /// Cor do realce e das alças.
  final Color? color;

  @override
  State<QuoteSelectionLayer> createState() => _QuoteSelectionLayerState();
}

class _QuoteSelectionLayerState extends State<QuoteSelectionLayer> {
  static const _handle = 22.0;

  /// Diferença entre o dedo e o ponto da alça, para ela não pular para baixo do dedo.
  Offset _grab = Offset.zero;

  QuoteSelection get _sel => widget.selection;

  void _dragHandle(bool isStart, Offset fingerLocal) {
    final layout = _sel.layout;
    final index = layout.indexAt(fingerLocal + _grab);
    if (index == null) return;
    var start = _sel.range.start, end = _sel.range.end;
    if (isStart) {
      start = math.min(index, end - 1);
    } else {
      end = math.max(index, start + 1);
    }
    if (start != _sel.range.start || end != _sel.range.end) {
      HapticFeedback.selectionClick();
      widget.onChanged(_sel.withRange(TextRange(start: start, end: end), dragging: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    final rects = _sel.layout.rectsFor(_sel.range.start, _sel.range.end);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final children = <Widget>[
          // Tocar fora do trecho fecha a seleção (e não vira a página).
          Positioned.fill(
            child: GestureDetector(
              key: const Key('quote-selection-dismiss'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onDismiss,
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _HighlightPainter(rects, color.withValues(alpha: 0.28)))),
          ),
        ];
        if (rects.isNotEmpty) {
          final first = rects.first, last = rects.last;
          children
            ..add(_handleAt(Offset(first.left, first.bottom), first.height, color, isStart: true))
            ..add(_handleAt(Offset(last.right, last.bottom), last.height, color, isStart: false));
          if (!_sel.dragging) children.add(_toolbar(context, rects, size));
        }
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }

  /// Alça em gota: uma haste na altura da linha e uma bolinha embaixo.
  Widget _handleAt(Offset bottom, double lineHeight, Color color, {required bool isStart}) {
    const touch = 44.0;
    return Positioned(
      left: bottom.dx - touch / 2,
      top: bottom.dy - lineHeight,
      width: touch,
      height: lineHeight + _handle + 8,
      child: GestureDetector(
        key: Key(isStart ? 'quote-handle-start' : 'quote-handle-end'),
        behavior: HitTestBehavior.opaque,
        onPanStart: (d) {
          final box = context.findRenderObject() as RenderBox;
          final finger = box.globalToLocal(d.globalPosition);
          // Aponta para o meio da linha, não para a bolinha.
          _grab = Offset(bottom.dx, bottom.dy - lineHeight / 2) - finger;
        },
        onPanUpdate: (d) {
          final box = context.findRenderObject() as RenderBox;
          _dragHandle(isStart, box.globalToLocal(d.globalPosition));
        },
        onPanEnd: (_) => widget.onChanged(_sel.settled()),
        onPanCancel: () => widget.onChanged(_sel.settled()),
        child: CustomPaint(painter: _HandlePainter(color, lineHeight, _handle)),
      ),
    );
  }

  Widget _toolbar(BuildContext context, List<Rect> rects, Size size) {
    const height = 60.0, gap = 16.0;
    final bounds = rects.reduce((a, b) => a.expandToInclude(b));
    final padding = MediaQuery.paddingOf(context);
    final minTop = padding.top + 8;
    var top = bounds.top - height - gap;
    if (top < minTop) top = bounds.bottom + _handle + gap;
    final double clampedTop = top.clamp(minTop, math.max(minTop, size.height - height - 8));
    // Centrada no trecho, sem sair da tela.
    final x = size.width <= 0 ? 0.0 : (bounds.center.dx / size.width * 2 - 1).clamp(-1.0, 1.0);
    return Positioned(
      left: 12,
      right: 12,
      top: clampedTop,
      height: height,
      child: Align(
        alignment: Alignment(x, 0),
        child: GlassSurface(
          child: SizedBox(
            height: height,
            child: Material(
              type: MaterialType.transparency,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ToolbarButton(
                    icon: Icons.copy_rounded,
                    label: 'Copiar',
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: _sel.text));
                      widget.onDismiss();
                    },
                  ),
                  Container(
                    width: 0.8,
                    height: 28,
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.15),
                  ),
                  _ToolbarButton(
                    key: const Key('quote-create-post'),
                    icon: Icons.format_quote_rounded,
                    label: 'Criar post',
                    strong: true,
                    onTap: () => widget.onCreatePost(_sel.text),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({super.key, required this.icon, required this.label, required this.onTap, this.strong = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24, color: scheme.onSurface),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 17,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter(this.rects, this.color);

  final List<Rect> rects;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final r in rects) {
      canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(1), const Radius.circular(3)), paint);
    }
  }

  @override
  bool shouldRepaint(_HighlightPainter old) => old.color != color || !_sameRects(old.rects, rects);

  static bool _sameRects(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _HandlePainter extends CustomPainter {
  _HandlePainter(this.color, this.lineHeight, this.knob);

  final Color color;
  final double lineHeight;
  final double knob;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final x = size.width / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x - 1.25, 0, 2.5, lineHeight + 2), const Radius.circular(2)),
      paint,
    );
    final c = Offset(x, lineHeight + knob / 2);
    canvas.drawCircle(c, knob / 2 + 1.5, Paint()..color = const Color(0x33000000));
    canvas.drawCircle(c, knob / 2, paint);
  }

  @override
  bool shouldRepaint(_HandlePainter old) => old.color != color || old.lineHeight != lineHeight;
}
