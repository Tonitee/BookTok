import 'dart:io';

import 'package:booktok/features/reader/comic/comic_archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../library/fixtures.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('booktok_comic_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('lista páginas em ordem natural, ignorando lixo', () {
    final comic = ComicArchive.open(writeCbz(dir, 'hq.cbz').path);
    addTearDown(comic.close);
    expect(comic.pageCount, 3);
    expect([for (var i = 0; i < 3; i++) comic.pageName(i)], ['pagina1.png', 'pagina2.png', 'pagina10.png']);
    expect(comic.page(0), tinyPng);
  });

  test('CBR que é ZIP abre direto; RAR pede conversão', () {
    final zipAsCbr = writeCbz(dir, 'hq.cbr');
    expect(ComicArchive.detectKind(zipAsCbr.path), ArchiveKind.zip);

    final rar = File(p.join(dir.path, 'real.cbr'))..writeAsBytesSync([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]);
    expect(ComicArchive.detectKind(rar.path), ArchiveKind.rar);
    expect(() => ComicArchive.open(rar.path), throwsA(isA<ComicNeedsConversionException>()));
  });
}
