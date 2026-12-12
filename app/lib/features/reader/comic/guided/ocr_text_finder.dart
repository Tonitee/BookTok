import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;

import 'page_layout.dart';

/// Acha o texto da página com o reconhecimento de texto do ML Kit (Google),
/// que roda no próprio celular, sem internet e de graça. É um modelo treinado
/// para achar letras em qualquer imagem, então serve para qualquer quadrinho,
/// sem regra ajustada para um estilo de letreiro.
///
/// Só existe no Android e no iOS; nas outras plataformas a leitura guiada usa
/// a heurística do `TextDetector`.
class OcrTextFinder {
  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  TextRecognizer? _recognizer;
  int _next = 0;

  /// Blocos de texto (cada um, as suas linhas) normalizados na página, ou
  /// null se o OCR não estiver disponível ou falhar.
  Future<List<List<NRect>>?> find(Uint8List bytes) async {
    if (!supported) return null;
    final size = await _imageSize(bytes);
    if (size == null) return null;
    // O ML Kit lê de arquivo (ou de buffer de câmera): grava a página num temporário.
    final file = File(p.join(Directory.systemTemp.path, 'booktok_ocr_${identityHashCode(this)}_${_next++}'));
    try {
      await file.writeAsBytes(bytes, flush: true);
      final recognizer = _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
      final result = await recognizer.processImage(InputImage.fromFilePath(file.path));
      return blocksFrom(
        [
          for (final b in result.blocks)
            [for (final l in b.lines) (text: l.text, box: l.boundingBox, confidence: l.confidence)],
        ],
        size.width,
        size.height,
      );
    } catch (e) {
      debugPrint('OCR falhou: $e');
      return null;
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> close() async {
    await _recognizer?.close();
    _recognizer = null;
  }

  static Future<ui.Size?> _imageSize(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final size = ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
      descriptor.dispose();
      buffer.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }

  static final _letter = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]');

  /// Filtra o que o OCR devolveu e normaliza na página. Fica de fora linha sem
  /// pelo menos duas letras ("!", "...", riscos lidos como "|") ou com
  /// confiança baixa (textura do desenho lida como letra).
  @visibleForTesting
  static List<List<NRect>> blocksFrom(
    List<List<({String text, ui.Rect box, double? confidence})>> blocks,
    double width,
    double height,
  ) {
    final out = <List<NRect>>[];
    for (final block in blocks) {
      final lines = <NRect>[];
      for (final line in block) {
        if (_letter.allMatches(line.text).length < 2) continue;
        final c = line.confidence;
        if (c != null && c < 0.4) continue;
        final r = line.box;
        // Linha de texto é mais larga que alta; caixa quadrada ou em pé com
        // "letras" costuma ser rosto, mão ou textura.
        if (r.width <= 0 || r.height <= 0 || r.width < r.height * 0.9) continue;
        lines.add(
          NRect(
            (r.left / width).clamp(0.0, 1.0),
            (r.top / height).clamp(0.0, 1.0),
            (r.right / width).clamp(0.0, 1.0),
            (r.bottom / height).clamp(0.0, 1.0),
          ),
        );
      }
      if (lines.isNotEmpty) out.add(lines);
    }
    return out;
  }
}
