import 'page_layout.dart';

/// O que a leitura guiada mostra em cada toque.
enum GuidedMode {
  /// Aproxima quadro a quadro.
  panels,

  /// Aproxima nos quadros e depois em cada texto.
  panelsAndBalloons,

  /// A página fica parada e cada texto aparece ampliado num destaque por
  /// cima dela (como no Google Play Livros).
  textPopup,
}

/// Um toque da leitura guiada: o enquadramento da página e, no modo
/// [GuidedMode.textPopup], o trecho mostrado ampliado por cima.
class GuidedStep {
  const GuidedStep(this.view, [this.popup]);
  final NRect view;
  final NRect? popup;
}

/// Sequência de enquadramentos de uma página: a página inteira, depois cada
/// quadro e, se pedido, cada texto de cada quadro.
List<GuidedStep> guidedSteps(PageLayout layout, GuidedMode mode) {
  final steps = <GuidedStep>[const GuidedStep(NRect.full)];
  for (final panel in layout.panels) {
    if (mode == GuidedMode.textPopup) {
      for (final text in panel.balloons) {
        steps.add(GuidedStep(NRect.full, text.inflate(0.12)));
      }
      continue;
    }
    final isWholePage = panel.rect.area > 0.9;
    if (!isWholePage) steps.add(GuidedStep(panel.rect.inflate(0.04)));
    if (mode != GuidedMode.panelsAndBalloons) continue;
    for (final balloon in panel.balloons) {
      // Só vale aproximar se o texto for pequeno com o quadro na tela.
      final relative = balloon.height / panel.rect.height;
      if (relative < 0.4 || isWholePage) steps.add(GuidedStep(balloon.inflate(0.6)));
    }
  }
  return steps;
}
