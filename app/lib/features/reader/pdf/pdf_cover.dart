import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

/// Renderiza a primeira página do PDF como PNG, para usar de capa.
Future<Uint8List?> renderPdfCover(String path, {double width = 360}) async {
  PdfDocument? doc;
  try {
    doc = await PdfDocument.openFile(path);
    if (doc.pages.isEmpty) return null;
    final page = doc.pages.first;
    final scale = width / page.width;
    final fullWidth = page.width * scale;
    final fullHeight = page.height * scale;
    final rendered = await page.render(
      fullWidth: fullWidth,
      fullHeight: fullHeight,
      width: fullWidth.round(),
      height: fullHeight.round(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (rendered == null) return null;
    try {
      final image = await rendered.createImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data?.buffer.asUint8List();
    } finally {
      rendered.dispose();
    }
  } catch (_) {
    // PDF protegido por senha ou inválido: fica sem capa.
    return null;
  } finally {
    await doc?.dispose();
  }
}
