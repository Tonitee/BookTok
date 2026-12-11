import 'package:booktok/features/library/domain/reading_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('guarda a posição no texto e o percentual do livro', () {
    final p = ReadingProgress(
      position: 3,
      total: 10,
      offset: 0.5,
      textOffset: 1234,
      percent: 0.42,
      updatedAt: DateTime(2026, 12, 11),
    );
    final back = ReadingProgress.fromJson(p.toJson())!;
    expect(back.textOffset, 1234);
    expect(back.percent, 0.42);
    expect(back.fraction, 0.42);
  });

  test('progresso antigo (sem percentual) continua valendo', () {
    final old = ReadingProgress.fromJson({
      'position': 1,
      'total': 4,
      'offset': 0.5,
      'updatedAt': '2026-12-10T10:00:00',
    })!;
    expect(old.textOffset, isNull);
    expect(old.fraction, closeTo(1.5 / 4, 1e-9));
  });
}
