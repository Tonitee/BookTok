/// Faixas da tela do leitor: as bordas viram a página (toque ou arrasto) e o
/// centro é uma "zona segura", onde tocar só mostra/esconde os controles e
/// arrastar não vira a página.
enum ReaderZone { previous, center, next }

abstract final class ReaderZones {
  /// Largura de cada borda, em fração da largura da tela.
  static const edge = 0.3;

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
