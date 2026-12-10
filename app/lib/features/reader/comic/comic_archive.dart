import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../../library/data/metadata_extractor.dart';

/// O arquivo é um RAR de verdade e precisa ser convertido para CBZ no
/// backend antes de abrir.
class ComicNeedsConversionException implements Exception {
  const ComicNeedsConversionException();
}

/// Páginas de um CBZ (ou CBR que na verdade é ZIP), em ordem natural.
///
/// O arquivo fica aberto enquanto o leitor estiver na tela; as páginas são
/// lidas sob demanda.
class ComicArchive {
  ComicArchive._(this._input, this._pages);

  final InputFileStream _input;
  final List<ArchiveFile> _pages;

  static const _imageExtensions = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};

  int get pageCount => _pages.length;
  String pageName(int index) => _pages[index].name;

  static ComicArchive open(String path) {
    final kind = detectKind(path);
    if (kind == ArchiveKind.rar) throw const ComicNeedsConversionException();
    if (kind != ArchiveKind.zip) throw const FormatException('Arquivo de quadrinho inválido');

    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final pages = archive.files
          .where((f) =>
              f.isFile &&
              _imageExtensions.contains(p.extension(f.name).toLowerCase()) &&
              !f.name.startsWith('__MACOSX/') &&
              !p.posix.basename(f.name).startsWith('.'))
          .toList()
        ..sort((a, b) => naturalCompare(a.name, b.name));
      if (pages.isEmpty) throw const FormatException('Nenhuma imagem encontrada no arquivo');
      return ComicArchive._(input, pages);
    } catch (_) {
      input.closeSync();
      rethrow;
    }
  }

  Uint8List page(int index) => _pages[index].content;

  void close() => _input.closeSync();

  /// Olha os primeiros bytes para saber se é ZIP ou RAR, independente da
  /// extensão.
  static ArchiveKind detectKind(String path) {
    final raf = File(path).openSync();
    try {
      final head = raf.readSync(7);
      if (head.length >= 4 && head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04) {
        return ArchiveKind.zip;
      }
      // "Rar!\x1A\x07"
      if (head.length >= 6 &&
          head[0] == 0x52 &&
          head[1] == 0x61 &&
          head[2] == 0x72 &&
          head[3] == 0x21 &&
          head[4] == 0x1A &&
          head[5] == 0x07) {
        return ArchiveKind.rar;
      }
      return ArchiveKind.unknown;
    } finally {
      raf.closeSync();
    }
  }
}

enum ArchiveKind { zip, rar, unknown }
