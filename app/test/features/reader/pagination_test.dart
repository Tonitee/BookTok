import 'package:booktok/features/reader/epub/pagination.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Linhas de 30 px, uma embaixo da outra.
  List<Span> lines(int n, {double height = 30}) => [
    for (var i = 0; i < n; i++) (top: i * height, bottom: (i + 1) * height),
  ];

  test('conteúdo que cabe numa tela é uma página só', () {
    expect(pageStarts(lines(3), 90, 100), [0]);
  });

  test('quebra antes da linha que não cabe inteira', () {
    // 10 linhas de 30 px numa janela de 100: cabem 3 por página.
    expect(pageStarts(lines(10), 300, 100), [0, 90, 180, 270]);
  });

  test('pedaços da mesma linha contam como uma linha só', () {
    final atoms = [...lines(4), (top: 85.0, bottom: 110.0)];
    expect(pageStarts(atoms, 120, 100), [0, 60]);
  });

  test('imagem mais alta que a tela é dividida', () {
    final atoms = <Span>[(top: 0, bottom: 30), (top: 30, bottom: 280), (top: 280, bottom: 310)];
    expect(pageStarts(atoms, 310, 100), [0, 30, 130, 230]);
  });

  test('pageAt acha a página de um trecho', () {
    const starts = [0.0, 90.0, 180.0];
    expect(pageAt(starts, 0), 0);
    expect(pageAt(starts, 100), 1);
    expect(pageAt(starts, 179.5), 2);
    expect(pageAt(starts, 999), 2);
  });
}
