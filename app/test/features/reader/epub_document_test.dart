import 'dart:io';

import 'package:booktok/features/reader/epub/epub_document.dart';
import 'package:flutter_test/flutter_test.dart';

import '../library/fixtures.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('booktok_epub_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('lê spine e sumário NCX com níveis', () {
    final doc = EpubDocument.parse(writeEpub(dir, 'a.epub').readAsBytesSync());
    expect(doc.title, 'Dom Casmurro');
    expect(doc.spine, ['OEBPS/text/cap1.xhtml', 'OEBPS/text/cap2.xhtml']);
    expect(doc.toc.map((e) => e.title), ['Capítulo I', 'Seção', 'Capítulo II']);
    expect(doc.toc[1].depth, 1);
    expect(doc.toc[1].href, 'OEBPS/text/cap1.xhtml#s1');
    expect(doc.chapterIndexOf(doc.toc[2].href), 1);
  });

  test('HTML do capítulo traz só o corpo e imagens embutidas', () {
    final doc = EpubDocument.parse(writeEpub(dir, 'a.epub').readAsBytesSync());
    final html = doc.chapterHtml(0);
    expect(html, contains('<h1>Do título</h1>'));
    expect(html, isNot(contains('<head>')));
    expect(html, contains('src="data:image/png;base64,'));
  });

  test('resolve links relativos entre capítulos', () {
    final doc = EpubDocument.parse(writeEpub(dir, 'a.epub').readAsBytesSync());
    expect(doc.resolveLink(0, 'cap2.xhtml#fim'), 'OEBPS/text/cap2.xhtml#fim');
    expect(doc.resolveLink(0, '#s1'), 'OEBPS/text/cap1.xhtml#s1');
  });

  test('EPUB inválido gera FormatException', () {
    expect(
      () => EpubDocument.parse(writeZip(dir, 'x.epub', {'a.txt': [1]}).readAsBytesSync()),
      throwsFormatException,
    );
  });
}
