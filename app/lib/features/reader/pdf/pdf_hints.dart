import 'package:pdfrx/pdfrx.dart';

import '../../identify/domain/book_identity.dart';
import '../../identify/domain/isbn.dart';

/// Procura o ISBN nas primeiras e últimas páginas do PDF (página de créditos,
/// ficha catalográfica, contracapa) e conta as páginas.
Future<FileHints?> readPdfHints(String path) async {
  PdfDocument? doc;
  try {
    doc = await PdfDocument.openFile(path);
    final pages = doc.pages;
    if (pages.isEmpty) return null;
    final toScan = {...pages.take(8), ...pages.skip(pages.length > 10 ? pages.length - 2 : pages.length)};
    final isbns = <String>[];
    for (final page in toScan) {
      final text = await page.loadSearchText(ensureLoaded: true);
      if (text == null) continue;
      isbns.addAll(findIsbns(text).where((i) => !isbns.contains(i)));
      if (isbns.length >= 2) break;
    }
    return FileHints(isbns: isbns, pageCount: pages.length);
  } catch (_) {
    return null;
  } finally {
    await doc?.dispose();
  }
}
