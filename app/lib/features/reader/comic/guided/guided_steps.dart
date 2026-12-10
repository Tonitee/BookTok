import 'page_layout.dart';

/// O que a leitura guiada mostra em cada toque.
enum GuidedMode { panels, panelsAndBalloons }

/// Sequência de enquadramentos de uma página: a página inteira, depois cada
/// quadro e, se pedido, os balões pequenos de cada quadro.
List<NRect> guidedSteps(PageLayout layout, GuidedMode mode) {
  final steps = <NRect>[NRect.full];
  for (final panel in layout.panels) {
    final isWholePage = panel.rect.area > 0.9;
    if (!isWholePage) steps.add(panel.rect.inflate(0.04));
    if (mode != GuidedMode.panelsAndBalloons) continue;
    for (final balloon in panel.balloons) {
      // Só vale aproximar se o balão for pequeno com o quadro na tela.
      final relative = balloon.height / panel.rect.height;
      if (relative < 0.4 || isWholePage) steps.add(balloon.inflate(0.6));
    }
  }
  return steps;
}
