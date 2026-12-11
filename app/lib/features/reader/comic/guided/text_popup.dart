import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'page_layout.dart';

/// Retângulo, em pixels da tela, da página mostrada inteira (BoxFit.contain).
Rect pageRectIn(Size viewport, double aspectRatio) {
  var w = viewport.width, h = w / aspectRatio;
  if (h > viewport.height) {
    h = viewport.height;
    w = h * aspectRatio;
  }
  return Rect.fromLTWH((viewport.width - w) / 2, (viewport.height - h) / 2, w, h);
}

/// Onde o destaque fica: o trecho ampliado até quase a largura da tela (no
/// máximo [maxScale] vezes e 60% da altura), centralizado sobre o próprio
/// trecho e sem sair da tela.
Rect popupRectFor(Rect source, Size viewport, EdgeInsets padding, {double maxScale = 3.5, double margin = 12}) {
  final maxW = viewport.width - margin * 2;
  final maxH = (viewport.height - padding.vertical) * 0.6;
  final scale = math.max(1.0, math.min(maxScale, math.min(maxW / source.width, maxH / source.height)));
  final w = source.width * scale, h = source.height * scale;
  final minTop = padding.top + margin, maxTop = viewport.height - padding.bottom - margin - h;
  final left = (source.center.dx - w / 2).clamp(margin, math.max(margin, viewport.width - margin - w)).toDouble();
  final top = (source.center.dy - h / 2).clamp(minTop, math.max(minTop, maxTop)).toDouble();
  return Rect.fromLTWH(left, top, w, h);
}

/// Destaque no estilo do Google Play Livros: o trecho com texto (balão,
/// recordatório, onomatopeia) recortado da página e mostrado ampliado por
/// cima dela, crescendo a partir do lugar onde está.
class TextPopup extends StatelessWidget {
  const TextPopup({
    super.key,
    required this.image,
    required this.viewport,
    required this.aspectRatio,
    required this.region,
    this.padding = EdgeInsets.zero,
  });

  final ImageProvider image;
  final Size viewport;
  final double aspectRatio;
  final NRect region;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final page = pageRectIn(viewport, aspectRatio);
    final source = Rect.fromLTRB(
      page.left + region.left * page.width,
      page.top + region.top * page.height,
      page.left + region.right * page.width,
      page.top + region.bottom * page.height,
    );
    final target = popupRectFor(source, viewport, padding);

    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) {
          final rect = Rect.lerp(source, target, t)!;
          final scale = rect.width / source.width;
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45 * t),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        // A página inteira ampliada, deslocada para o trecho caber na caixa.
                        Positioned(
                          left: (page.left - source.left) * scale,
                          top: (page.top - source.top) * scale,
                          width: page.width * scale,
                          height: page.height * scale,
                          child: Image(
                            image: image,
                            fit: BoxFit.fill,
                            filterQuality: FilterQuality.high,
                            gaplessPlayback: true,
                          ),
                        ),
                        // Borda fina clara, como vidro.
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.5 * t), width: 1),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
