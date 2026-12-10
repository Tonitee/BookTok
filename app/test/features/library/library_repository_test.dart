import 'dart:io';

import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/domain/book_format.dart';
import 'package:booktok/features/library/domain/reading_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fixtures.dart';

void main() {
  late Directory sources;
  late Directory libraryDir;

  setUp(() {
    sources = Directory.systemTemp.createTempSync('booktok_src_');
    libraryDir = Directory.systemTemp.createTempSync('booktok_lib_');
  });
  tearDown(() {
    sources.deleteSync(recursive: true);
    libraryDir.deleteSync(recursive: true);
  });

  test('importa, persiste e recarrega o índice', () async {
    final repo = LibraryRepository(libraryDir);
    final epub = writeEpub(sources, 'dom.epub');
    final pdf = File(p.join(sources.path, 'Memórias_Póstumas.pdf'))..writeAsBytesSync([1, 2, 3]);

    final r1 = await repo.importFile(epub.path);
    final r2 = await repo.importFile(pdf.path);

    expect(r1.item.title, 'Dom Casmurro');
    expect(r1.item.format, BookFormat.epub);
    expect(repo.coverFor(r1.item)!.existsSync(), isTrue);
    expect(r2.item.title, 'Memórias Póstumas');
    expect(r2.item.coverFileName, isNull);
    expect(repo.fileFor(r2.item).readAsBytesSync(), [1, 2, 3]);

    final reopened = LibraryRepository(libraryDir);
    final items = await reopened.loadAll();
    expect(items.map((i) => i.title), containsAll(['Dom Casmurro', 'Memórias Póstumas']));
  });

  test('não duplica o mesmo arquivo', () async {
    final repo = LibraryRepository(libraryDir);
    final cbz = writeCbz(sources, 'hq.cbz');
    await repo.importFile(cbz.path);
    final again = await repo.importFile(cbz.path);
    expect(again.duplicate, isTrue);
    expect(await repo.loadAll(), hasLength(1));
  });

  test('recusa formato não suportado', () async {
    final repo = LibraryRepository(libraryDir);
    final txt = File(p.join(sources.path, 'notas.txt'))..writeAsStringSync('oi');
    expect(() => repo.importFile(txt.path), throwsA(isA<UnsupportedFormatException>()));
  });

  test('salva progresso e troca o arquivo mantendo o progresso', () async {
    final repo = LibraryRepository(libraryDir);
    final cbr = writeCbz(sources, 'hq.cbr', withComicInfo: false);
    final item = (await repo.importFile(cbr.path)).item;
    expect(item.format, BookFormat.cbr);

    await repo.updateProgress(
      item.id,
      ReadingProgress(position: 1, total: 3, updatedAt: DateTime(2026)),
    );
    final converted = writeCbz(sources, 'convertido.cbz');
    final updated = await repo.replaceFile(item.id, converted.path, BookFormat.cbz);

    expect(updated.format, BookFormat.cbz);
    expect(updated.fileName, endsWith('.cbz'));
    expect(updated.progress?.position, 1);
    expect(repo.fileFor(updated).existsSync(), isTrue);
    expect(File(p.join(libraryDir.path, 'files', '${item.id}.cbr')).existsSync(), isFalse);

    final reloaded = (await LibraryRepository(libraryDir).loadAll()).single;
    expect(reloaded.progress?.fraction, closeTo(1 / 3, 0.001));
  });

  test('grava capa gerada depois', () async {
    final repo = LibraryRepository(libraryDir);
    final pdf = File(p.join(sources.path, 'a.pdf'))..writeAsBytesSync([1]);
    final item = (await repo.importFile(pdf.path)).item;
    final updated = await repo.setCover(item.id, tinyPng, '.png');
    expect(repo.coverFor(updated)!.readAsBytesSync(), tinyPng);
  });

  test('renomeia e remove apagando arquivo e capa', () async {
    final repo = LibraryRepository(libraryDir);
    final item = (await repo.importFile(writeEpub(sources, 'dom.epub').path)).item;

    final renamed = await repo.rename(item.id, '  Novo título ');
    expect(renamed.title, 'Novo título');

    final file = repo.fileFor(item);
    final cover = repo.coverFor(item)!;
    await repo.remove(item.id);
    expect(file.existsSync(), isFalse);
    expect(cover.existsSync(), isFalse);
    expect(await LibraryRepository(libraryDir).loadAll(), isEmpty);
  });
}
