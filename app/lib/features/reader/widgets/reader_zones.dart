/// Faixas da tela do leitor para toques: só uma faixa fina bem no canto de
/// cada lado vira a página; tocar em qualquer outro lugar mostra/esconde os
/// controles. (Arrastar vira a página em qualquer lugar da tela.)
enum ReaderZone { previous, center, next }

abstract final class ReaderZones {
  /// Largura de cada canto que vira a página, em fração da largura da tela.
  static const edge = 0.12;

  /// Em que faixa está o ponto [x] de uma tela com [width] de largura
  /// (da esquerda para a direita; mangá inverte quem é anterior/próxima).
  static ReaderZone of(double x, double width) {
    if (width <= 0) return ReaderZone.center;
    final f = x / width;
    if (f < edge) return ReaderZone.previous;
    if (f > 1 - edge) return ReaderZone.next;
    return ReaderZone.center;
  }

  static bool isCenter(double x, double width) => of(x, width) == ReaderZone.center;
}
