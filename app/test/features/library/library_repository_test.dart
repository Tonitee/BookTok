import 'dart:io';

import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/domain/book_format.dart';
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
