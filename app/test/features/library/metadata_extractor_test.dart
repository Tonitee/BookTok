import 'dart:io';

import 'package:booktok/features/library/data/metadata_extractor.dart';
import 'package:booktok/features/library/domain/book_format.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late Directory dir;
  const extractor = MetadataExtractor();

  setUp(() => dir = Directory.systemTemp.createTempSync('booktok_meta_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('lê título, autor e capa de um EPUB', () {
    final file = writeEpub(dir, 'livro.epub');
    final meta = extractor.extract(file.path, BookFormat.epub);
    expect(meta.title, 'Dom Casmurro');
    expect(meta.author, 'Machado de Assis');
    expect(meta.coverBytes, tinyPng);
    expect(meta.coverExtension, '.png');
  });

  test('usa ComicInfo.xml e a primeira página como capa no CBZ', () {
    final file = writeCbz(dir, 'hq.cbz');
    final meta = extractor.extract(file.path, BookFormat.cbz);
    expect(meta.title, 'Turma da Mônica #1');
    expect(meta.author, 'Mauricio de Sousa');
    expect(meta.coverBytes, isNotNull);
    expect(meta.coverExtension, '.png');
  });

  test('arquivo inválido não quebra a importação', () {
    final file = File('${dir.path}/quebrado.epub')..writeAsStringSync('não é zip');
    final meta = extractor.extract(file.path, BookFormat.epub);
    expect(meta.title, isNull);
    expect(meta.coverBytes, isNull);
  });

  test('título a partir do nome do arquivo', () {
    expect(MetadataExtractor.titleFromFileName('O_Alienista__vol1.pdf'), 'O Alienista vol1');
  });

  test('ordenação natural das páginas', () {
    final names = ['p10.jpg', 'p2.jpg', 'p1.jpg']..sort(naturalCompare);
    expect(names, ['p1.jpg', 'p2.jpg', 'p10.jpg']);
  });

  test('detecta formato pela extensão', () {
    expect(BookFormat.fromPath('a/b/Livro.PDF'), BookFormat.pdf);
    expect(BookFormat.fromPath('x.cbr')?.kind, ContentKind.comic);
    expect(BookFormat.fromPath('x.mobi'), isNull);
  });
}
