import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../identify/domain/book_identity.dart';
import '../domain/book_format.dart';
import '../domain/library_item.dart';
import '../domain/reading_progress.dart';
import 'metadata_extractor.dart';

class UnsupportedFormatException implements Exception {
  const UnsupportedFormatException(this.fileName);
  final String fileName;

  @override
  String toString() => 'Formato não suportado: $fileName';
}

/// Resultado de uma importação: o item e se ele já existia na biblioteca.
class ImportResult {
  const ImportResult(this.item, {this.duplicate = false});
  final LibraryItem item;
  final bool duplicate;
}

/// Guarda os arquivos do usuário numa pasta privada do app, com um índice
/// JSON ao lado. Estrutura:
///
/// ```
/// <raiz>/
///   index.json
///   files/<id>.<ext>
///   covers/<id>.<ext>
/// ```
class LibraryRepository {
  LibraryRepository(this.root, {this.extractor = const MetadataExtractor()});

  /// Abre a biblioteca na pasta de suporte do app.
  static Future<LibraryRepository> openDefault() async {
    final support = await getApplicationSupportDirectory();
    return LibraryRepository(Directory(p.join(support.path, 'library')));
  }

  final Directory root;
  final MetadataExtractor extractor;
  final _random = Random.secure();

  List<LibraryItem>? _items;
  Future<void> _writeQueue = Future.value();

  Directory get _filesDir => Directory(p.join(root.path, 'files'));
  Directory get _coversDir => Directory(p.join(root.path, 'covers'));
  File get _indexFile => File(p.join(root.path, 'index.json'));

  File fileFor(LibraryItem item) => File(p.join(_filesDir.path, item.fileName));

  File? coverFor(LibraryItem item) =>
      item.coverFileName == null ? null : File(p.join(_coversDir.path, item.coverFileName!));

  Future<List<LibraryItem>> loadAll() async {
    if (_items != null) return List.unmodifiable(_items!);
    final items = <LibraryItem>[];
    if (await _indexFile.exists()) {
      try {
        final raw = jsonDecode(await _indexFile.readAsString()) as Map<String, Object?>;
        for (final entry in (raw['items'] as List? ?? const [])) {
          final item = LibraryItem.fromJson((entry as Map).cast<String, Object?>());
          // Ignora entradas cujo arquivo sumiu.
          if (item != null && await fileFor(item).exists()) items.add(item);
        }
      } on FormatException {
        // Índice corrompido: começa vazio em vez de travar o app.
      }
    }
    _items = items;
    return List.unmodifiable(items);
  }

  /// Copia o arquivo para a biblioteca e lê seus metadados.
  ///
  /// [originalName] é o nome que o usuário vê (útil quando [sourcePath] é uma
  /// cópia temporária).
  Future<ImportResult> importFile(String sourcePath, {String? originalName}) async {
    final name = originalName ?? p.basename(sourcePath);
    final format = BookFormat.fromPath(name) ?? BookFormat.fromPath(sourcePath);
    if (format == null) throw UnsupportedFormatException(name);

    final items = await _loaded();
    final source = File(sourcePath);
    final size = await source.length();

    final existing = items.where((i) => i.originalName == name && i.sizeBytes == size).firstOrNull;
    if (existing != null) return ImportResult(existing, duplicate: true);

    await _filesDir.create(recursive: true);
    await _coversDir.create(recursive: true);

    final id = _newId();
    final fileName = '$id.${format.extension}';
    final target = await source.copy(p.join(_filesDir.path, fileName));

    final targetPath = target.path;
    // Variável local para que o closure não capture `this` (que não pode ir
    // para outro isolate).
    final metadataExtractor = extractor;
    final meta = await Isolate.run(() => metadataExtractor.extract(targetPath, format));

    String? coverFileName;
    if (meta.coverBytes != null && meta.coverBytes!.isNotEmpty) {
      coverFileName = '$id${meta.coverExtension ?? '.jpg'}';
      await File(p.join(_coversDir.path, coverFileName)).writeAsBytes(meta.coverBytes!);
    }

    final item = LibraryItem(
      id: id,
      title: meta.title ?? MetadataExtractor.titleFromFileName(name),
      author: meta.author,
      format: format,
      fileName: fileName,
      originalName: name,
      coverFileName: coverFileName,
      sizeBytes: size,
      addedAt: DateTime.now(),
      hints: meta.hints,
    );

    items.add(item);
    await _persist();
    return ImportResult(item);
  }

  Future<LibraryItem> rename(String id, String title) =>
      _update(id, (item) => item.copyWith(title: title.trim()));

  Future<LibraryItem> updateProgress(String id, ReadingProgress progress) =>
      _update(id, (item) => item.copyWith(progress: progress));

  Future<LibraryItem> updateHints(String id, FileHints hints) =>
      _update(id, (item) => item.copyWith(hints: hints));

  Future<LibraryItem> updateIdentity(String id, BookIdentity identity) =>
      _update(id, (item) => item.copyWith(identity: identity));

  /// Lê de novo as pistas do arquivo (itens importados antes da identificação existir).
  Future<FileHints> extractHints(LibraryItem item) async {
    final metadataExtractor = extractor;
    final path = fileFor(item).path;
    final format = item.format;
    final meta = await Isolate.run(() => metadataExtractor.extract(path, format));
    return meta.hints;
  }

  /// Grava uma capa gerada depois da importação (ex.: primeira página do PDF).
  Future<LibraryItem> setCover(String id, List<int> bytes, String extension) async {
    await _coversDir.create(recursive: true);
    final name = '$id$extension';
    await File(p.join(_coversDir.path, name)).writeAsBytes(bytes);
    return _update(id, (item) => item.copyWith(coverFileName: name));
  }

  /// Troca o arquivo de um item por outro formato (ex.: CBR convertido para
  /// CBZ), mantendo título, capa e progresso.
  Future<LibraryItem> replaceFile(String id, String newFilePath, BookFormat format) async {
    final items = await _loaded();
    final old = items.firstWhere((i) => i.id == id);
    final fileName = '$id.${format.extension}';
    final target = File(p.join(_filesDir.path, fileName));
    await File(newFilePath).copy(target.path);
    if (old.fileName != fileName) await _deleteIfExists(fileFor(old));

    var updated = await _update(
      id,
      (item) => item.copyWith(format: format, fileName: fileName, sizeBytes: target.lengthSync()),
    );

    if (updated.coverFileName == null) {
      final metadataExtractor = extractor;
      final path = target.path;
      final meta = await Isolate.run(() => metadataExtractor.extract(path, format));
      if (meta.coverBytes != null && meta.coverBytes!.isNotEmpty) {
        updated = await setCover(id, meta.coverBytes!, meta.coverExtension ?? '.jpg');
      }
    }
    return updated;
  }

  Future<LibraryItem> _update(String id, LibraryItem Function(LibraryItem) change) async {
    final items = await _loaded();
    final index = items.indexWhere((i) => i.id == id);
    if (index < 0) throw StateError('Item $id não encontrado');
    final updated = change(items[index]);
    items[index] = updated;
    await _persist();
    return updated;
  }

  Future<void> remove(String id) async {
    final items = await _loaded();
    final index = items.indexWhere((i) => i.id == id);
    if (index < 0) return;
    final item = items.removeAt(index);
    await _persist();
    await _deleteIfExists(fileFor(item));
    final cover = coverFor(item);
    if (cover != null) await _deleteIfExists(cover);
  }

  Future<List<LibraryItem>> _loaded() async {
    if (_items == null) await loadAll();
    return _items!;
  }

  /// Grava o índice de forma atômica (arquivo temporário + rename), uma
  /// gravação por vez.
  Future<void> _persist() {
    final snapshot = jsonEncode({
      'version': 1,
      'items': _items!.map((i) => i.toJson()).toList(),
    });
    _writeQueue = _writeQueue.then((_) async {
      await root.create(recursive: true);
      final tmp = File('${_indexFile.path}.tmp');
      await tmp.writeAsString(snapshot, flush: true);
      await tmp.rename(_indexFile.path);
    });
    return _writeQueue;
  }

  String _newId() {
    final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _random.nextInt(1 << 32).toRadixString(36).padLeft(7, '0');
    return '$time$rand';
  }

  static Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) await file.delete();
  }
}
