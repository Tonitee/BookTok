import 'dart:io';

import 'package:booktok/features/profile/data/sessions_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reading_stats_test.dart' show session;

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('booktok_sessions_');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  test('grava, junta trechos seguidos e descarta os muito curtos', () async {
    final repo = SessionsRepository(dir);
    final t = DateTime(2026, 12, 10, 20);
    await repo.add(session('a', t, const Duration(minutes: 1)));
    // Trecho seguinte do mesmo item (salvamento periódico): junta.
    await repo.add(session('a', t.add(const Duration(minutes: 1)), const Duration(minutes: 1)));
    // Voltou do segundo plano 90 s depois: ainda junta.
    await repo.add(session('a', t.add(const Duration(minutes: 3, seconds: 30)), const Duration(minutes: 2)));
    // Outro item.
    await repo.add(session('b', t.add(const Duration(minutes: 6)), const Duration(minutes: 3)));
    // Abriu e fechou.
    await repo.add(session('c', t.add(const Duration(minutes: 10)), const Duration(seconds: 2)));
    // Muito depois: sessão nova.
    final list = await repo.add(session('a', t.add(const Duration(hours: 2)), const Duration(minutes: 4)));

    expect(list.map((s) => s.itemId), ['a', 'b', 'a']);
    expect(list.first.duration, const Duration(minutes: 5, seconds: 30));

    final reloaded = await SessionsRepository(dir).loadAll();
    expect(reloaded.map((s) => s.duration), list.map((s) => s.duration));
    expect(reloaded.first.title, 'Livro a');
  });

  test('arquivo corrompido não trava', () async {
    File('${dir.path}/sessions.json').writeAsStringSync('{oops');
    expect(await SessionsRepository(dir).loadAll(), isEmpty);
  });
}
