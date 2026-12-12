// Desenha quadros (azul) e alvos de zoom (vermelho) detectados numa página.
// Uso: dart run tool/guided_debug.dart entrada.jpg saida.png [v] [--ocr blocos.json]
// --ocr: texto já achado por um OCR (lista de blocos, cada um uma lista de
// linhas [esq, topo, dir, base] normalizadas), como o ML Kit faz no celular.
import 'dart:convert';
import 'dart:io';

import 'package:booktok/features/reader/comic/guided/page_layout.dart';
import 'package:booktok/features/reader/comic/guided/panel_detector.dart';
import 'package:booktok/features/reader/comic/guided/text_detector.dart';
import 'package:image/image.dart' as img;

void main(List<String> args) {
  final bytes = File(args[0]).readAsBytesSync();
  final blocks = <(TextBox, bool)>[];
  final ocrAt = args.indexOf('--ocr');
  final ocr = ocrAt < 0
      ? null
      : [
          for (final b in jsonDecode(File(args[ocrAt + 1]).readAsStringSync()) as List)
            [for (final l in b as List) NRect.fromJson(l as List)],
        ];
  final verbose = args.length > 2 && args[2] == 'v';
  TextDetector.debugBlock = (box, ok, info) {
    blocks.add((box, ok));
    if (verbose) stdout.writeln('${ok ? 'OK ' : 'no '} $box $info');
  };
  final sw = Stopwatch()..start();
  final layout = const PanelDetector().analyzeImageBytes(bytes, ocrBlocks: ocr);
  stdout.writeln('tempo: ${sw.elapsedMilliseconds} ms');
  final image = img.decodeImage(bytes)!;
  final w = image.width, h = image.height;
  var n = 0;
  // Grade de texto: lado menor = 1000 px (ou o original, se menor).
  final ts = (1000 / (w < h ? w : h)).clamp(0, 1).toDouble();
  for (final (b, ok) in blocks) {
    img.drawRect(
      image,
      x1: b.left ~/ ts,
      y1: b.top ~/ ts,
      x2: b.right ~/ ts,
      y2: b.bottom ~/ ts,
      color: ok ? img.ColorRgb8(0, 220, 0) : img.ColorRgb8(255, 200, 0),
      thickness: 2,
    );
  }
  for (final p in layout.panels) {
    final r = p.rect;
    img.drawRect(
      image,
      x1: (r.left * w).round(),
      y1: (r.top * h).round(),
      x2: (r.right * w).round(),
      y2: (r.bottom * h).round(),
      color: img.ColorRgb8(0, 80, 255),
      thickness: 4,
    );
    for (final b in p.balloons) {
      n++;
      final x1 = (b.left * w).round(), y1 = (b.top * h).round();
      img.drawRect(
        image,
        x1: x1,
        y1: y1,
        x2: (b.right * w).round(),
        y2: (b.bottom * h).round(),
        color: img.ColorRgb8(255, 0, 0),
        thickness: 3,
      );
      img.drawString(image, '$n', font: img.arial24, x: x1 + 2, y: y1 + 2, color: img.ColorRgb8(255, 0, 0));
      stdout.writeln('$n: $b');
    }
  }
  stdout.writeln('quadros: ${layout.panels.length}, alvos: $n');
  File(args[1]).writeAsBytesSync(img.encodePng(image));
}
