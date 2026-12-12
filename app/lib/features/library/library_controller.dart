import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/backend_client.dart';
import '../identify/data/identify_api.dart';
import '../identify/domain/book_identity.dart';
import 'data/library_repository.dart';
import 'domain/book_format.dart';
import 'domain/library_item.dart';
import 'domain/reading_progress.dart';

enum LibraryFilter { all, books, comics }

enum LibrarySort { recent, lastRead, title }

/// Resumo de uma importação em lote, para a mensagem ao usuário.
class ImportSummary {
  const ImportSummary({this.added = 0, this.duplicates = 0, this.failed = const []});
  final int added;
  final int duplicates;
  final List<String> failed;

  bool get isEmpty => added == 0 && duplicates == 0 && failed.isEmpty;
}

/// Gera a capa de um PDF (PNG). Injetado para não depender do PDFium nos
/// testes.
typedef PdfCoverRenderer = Future<Uint8List?> Function(String path);

/// Lê ISBN e número de páginas de um PDF. Injetado pelo mesmo motivo.
typedef PdfHintsReader = Future<FileHints?> Function(String path);

class LibraryController extends ChangeNotifier {
  LibraryController(this.repository, {this.pdfCoverRenderer, this.pdfHintsReader});

  final LibraryRepository repository;
  final PdfCoverRenderer? pdfCoverRenderer;
  final PdfHintsReader? pdfHintsReader;
  final _coverAttempts = <String>{};

  /// Liga os arquivos aos livros do catálogo. Sem ele (testes), não identifica.
  IdentifyApi? identifyApi;
  bool _identifying = false;
  final _identifyingIds = <String>{};

  /// Itens sem resultado são tentados de novo depois desse tempo (catálogo cresce).
  static const retryNotFoundAfter = Duration(days: 7);

  List<LibraryItem> _items = const [];
  bool _loading = true;
  bool _importing = false;
  LibraryFilter _filter = LibraryFilter.all;
  LibrarySort _sort = LibrarySort.recent;
  String _query = '';

  bool get loading => _loading;
  bool get importing => _importing;
  LibraryFilter get filter => _filter;
  LibrarySort get sort => _sort;
  String get query => _query;
  int get totalCount => _items.length;

  /// Todos os itens, sem filtro.
  List<LibraryItem> get items => _items;

  /// Itens visíveis com filtro, busca e ordenação aplicados.
  List<LibraryItem> get visibleItems {
    final q = _query.trim().toLowerCase();
    final list = _items.where((item) {
      final matchesFilter = switch (_filter) {
        LibraryFilter.all => true,
        LibraryFilter.books => item.kind == ContentKind.book,
        LibraryFilter.comics => item.kind == ContentKind.comic,
      };
      if (!matchesFilter) return false;
      if (q.isEmpty) return true;
      return item.title.toLowerCase().contains(q) ||
          (item.author?.toLowerCase().contains(q) ?? false);
    }).toList();

    switch (_sort) {
      case LibrarySort.recent:
        list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      case LibrarySort.lastRead:
        final epoch = DateTime.fromMillisecondsSinceEpoch(0);
        list.sort((a, b) => (b.progress?.updatedAt ?? epoch).compareTo(a.progress?.updatedAt ?? epoch));
      case LibrarySort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    }
    return list;
  }

  File? coverFor(LibraryItem item) => repository.coverFor(item);
  File fileFor(LibraryItem item) => repository.fileFor(item);

  Future<void> load() async {
    _loading = true;
    notifyListeners();
    _items = await repository.loadAll();
    _loading = false;
    notifyListeners();
    unawaited(_generateMissingPdfCovers().then((_) => identifyPending()));
  }

  bool isIdentifying(LibraryItem item) => _identifyingIds.contains(item.id);

  /// Identifica, em segundo plano, os itens que ainda não foram ligados a um
  /// livro do catálogo. Para no primeiro sinal de servidor fora do ar.
  Future<void> identifyPending() async {
    final api = identifyApi;
    if (api == null || _identifying) return;
    _identifying = true;
    try {
      final now = DateTime.now();
      final pending = _items
          .where((i) =>
              i.identity == null ||
              (i.identity!.status == IdentityStatus.notFound &&
                  i.identity!.matchedBy != 'user' &&
                  now.difference(i.identity!.checkedAt) > retryNotFoundAfter))
          .toList()
        ..sort((a, b) => (b.progress?.updatedAt ?? b.addedAt).compareTo(a.progress?.updatedAt ?? a.addedAt));
      for (final item in pending) {
        try {
          await _identify(item, api);
        } on BackendException catch (e) {
          if (e.unreachable || e.statusCode == 401 || e.statusCode == 503) return;
        } on StateError {
          continue; // removido no meio do caminho
        } catch (e) {
          debugPrint('Falha ao identificar ${item.title}: $e');
        }
      }
    } finally {
      _identifying = false;
    }
  }

  /// "Tentar de novo" no detalhe do livro.
  Future<BookIdentity?> identifyAgain(LibraryItem item) async {
    final api = identifyApi;
    if (api == null) return null;
    return _identify(item, api);
  }

  Future<BookIdentity> _identify(LibraryItem item, IdentifyApi api) async {
    _identifyingIds.add(item.id);
    notifyListeners();
    try {
      var current = item;
      if (current.hints == null || (current.format == BookFormat.pdf && current.hints!.pageCount == null)) {
        var hints = current.hints ?? await repository.extractHints(current);
        final readPdf = pdfHintsReader;
        if (current.format == BookFormat.pdf && readPdf != null) {
          final pdf = await readPdf(fileFor(current).path);
          if (pdf != null) hints = hints.copyWith(isbns: {...hints.isbns, ...pdf.isbns}.toList(), pageCount: pdf.pageCount);
        }
        current = await repository.updateHints(current.id, hints);
      }
      final identity = await api.identify(current);
      await repository.updateIdentity(current.id, identity);
      _items = await repository.loadAll();
      return identity;
    } finally {
      _identifyingIds.remove(item.id);
      notifyListeners();
    }
  }

  /// O usuário escolheu o livro certo (palpite ou busca no catálogo).
  Future<void> confirmIdentity(LibraryItem item, String candidateId) async {
    final api = identifyApi;
    if (api == null) return;
    final match = await api.confirm(item, candidateId);
    await repository.updateIdentity(
      item.id,
      BookIdentity(
        status: IdentityStatus.matched,
        match: match,
        candidates: item.identity?.candidates ?? const [],
        score: 100,
        matchedBy: 'user',
        checkedAt: DateTime.now(),
      ),
    );
    _items = await repository.loadAll();
    notifyListeners();
  }

  /// Cadastra o livro no catálogo (nenhuma fonte tinha) e liga o arquivo a ele.
  /// Devolve true se o livro já existia no catálogo.
  Future<bool> submitBook(LibraryItem item, SubmitBookForm form) async {
    final api = identifyApi;
    if (api == null) return false;
    final result = await api.submit(item, form);
    await repository.updateIdentity(
      item.id,
      BookIdentity(
        status: IdentityStatus.matched,
        match: result.match,
        score: 100,
        matchedBy: 'user',
        checkedAt: DateTime.now(),
      ),
    );
    _items = await repository.loadAll();
    notifyListeners();
    return result.alreadyExisted;
  }

  /// "Não é nenhum destes": fica sem livro e não tenta sozinho de novo.
  Future<void> rejectIdentity(LibraryItem item) async {
    await repository.updateIdentity(
      item.id,
      BookIdentity(status: IdentityStatus.notFound, matchedBy: 'user', checkedAt: DateTime.now()),
    );
    _items = await repository.loadAll();
    notifyListeners();
  }

  /// PDFs não têm capa embutida: renderiza a primeira página.
  Future<void> _generateMissingPdfCovers() async {
    final render = pdfCoverRenderer;
    if (render == null) return;
    final pending = _items
        .where((i) => i.format == BookFormat.pdf && i.coverFileName == null && _coverAttempts.add(i.id))
        .toList();
    for (final item in pending) {
      final png = await render(fileFor(item).path);
      if (png == null) continue;
      try {
        await repository.setCover(item.id, png, '.png');
      } on StateError {
        continue;
      }
      _items = await repository.loadAll();
      notifyListeners();
    }
  }

  void setFilter(LibraryFilter value) {
    if (value == _filter) return;
    _filter = value;
    notifyListeners();
  }

  void setSort(LibrarySort value) {
    if (value == _sort) return;
    _sort = value;
    notifyListeners();
  }

  void setQuery(String value) {
    _query = value;
    notifyListeners();
  }

  /// Abre o seletor de arquivos do sistema e importa o que for escolhido.
  /// No Android e no iOS o seletor do sistema filtra por tipo MIME/UTI, e
  /// .cbz/.cbr não têm um registrado: com filtro, os quadrinhos aparecem
  /// desabilitados. Nessas plataformas o seletor abre sem filtro e a extensão
  /// é conferida depois.
  @visibleForTesting
  static bool systemPickerFiltersComics(TargetPlatform platform) =>
      platform != TargetPlatform.android && platform != TargetPlatform.iOS;

  Future<ImportSummary> pickAndImport() async {
    final filterBySystem = systemPickerFiltersComics(defaultTargetPlatform);
    final all = await FilePicker.pickFiles(
      dialogTitle: 'Importar livros e quadrinhos',
      type: filterBySystem ? FileType.custom : FileType.any,
      allowedExtensions: filterBySystem ? BookFormat.allowedExtensions : null,
    );
    if (all.isEmpty) return const ImportSummary();

    final failed = <String>[];
    final picked = <PlatformFile>[];
    for (final file in all) {
      if (BookFormat.fromPath(file.name) != null) {
        picked.add(file);
      } else {
        failed.add('${file.name} (formato não suportado)');
      }
    }

    final sources = <({String path, String name, bool temp})>[];
    for (final file in picked) {
      final path = file.path;
      if (path != null) {
        sources.add((path: path, name: file.name, temp: false));
      } else {
        // Sem caminho local (ex.: provedor de nuvem): salva uma cópia
        // temporária antes de importar.
        try {
          final tmp = p.join(Directory.systemTemp.path, 'booktok_${DateTime.now().microsecondsSinceEpoch}_${file.name}');
          await file.xFile.saveTo(tmp);
          sources.add((path: tmp, name: file.name, temp: true));
        } catch (_) {
          failed.add(file.name);
        }
      }
    }

    final summary = await importPaths(sources.map((s) => (path: s.path, name: s.name)));

    for (final s in sources.where((s) => s.temp)) {
      final f = File(s.path);
      if (await f.exists()) await f.delete();
    }

    return ImportSummary(
      added: summary.added,
      duplicates: summary.duplicates,
      failed: [...failed, ...summary.failed],
    );
  }

  /// Importa arquivos já disponíveis no disco.
  Future<ImportSummary> importPaths(Iterable<({String path, String name})> files) async {
    _importing = true;
    notifyListeners();

    var added = 0;
    var duplicates = 0;
    final failed = <String>[];
    try {
      for (final f in files) {
        try {
          final result = await repository.importFile(f.path, originalName: f.name);
          result.duplicate ? duplicates++ : added++;
        } catch (_) {
          failed.add(f.name);
        }
      }
      _items = await repository.loadAll();
    } finally {
      _importing = false;
      notifyListeners();
    }
    unawaited(_generateMissingPdfCovers().then((_) => identifyPending()));
    return ImportSummary(added: added, duplicates: duplicates, failed: failed);
  }

  Future<void> rename(LibraryItem item, String title) async {
    if (title.trim().isEmpty) return;
    await repository.rename(item.id, title);
    _items = await repository.loadAll();
    notifyListeners();
  }

  /// Salva onde o usuário parou. Atualiza a lista sem bloquear o leitor.
  Future<void> saveProgress(LibraryItem item, ReadingProgress progress) async {
    try {
      await repository.updateProgress(item.id, progress);
      _items = await repository.loadAll();
      notifyListeners();
    } on StateError {
      // Item removido enquanto estava aberto.
    }
  }

  Future<LibraryItem> replaceFile(LibraryItem item, String path, BookFormat format) async {
    final updated = await repository.replaceFile(item.id, path, format);
    _items = await repository.loadAll();
    notifyListeners();
    return updated;
  }

  /// Converte um PDF em EPUB no backend e adiciona o EPUB como item novo,
  /// reaproveitando a capa do PDF.
  Future<LibraryItem> convertPdfToEpub(LibraryItem pdf, BackendClient backend) async {
    final bytes = await backend.convertFile(
      '/api/conversions/pdf-to-epub',
      fileFor(pdf),
      fileName: pdf.originalName,
      fields: {
        'title': pdf.title,
        if (pdf.author != null) 'author': pdf.author!,
      },
    );
    final name = '${p.basenameWithoutExtension(pdf.originalName)}.epub';
    final tmpDir = await Directory.systemTemp.createTemp('booktok_epub_');
    try {
      final tmp = File(p.join(tmpDir.path, name));
      await tmp.writeAsBytes(bytes, flush: true);
      final result = await repository.importFile(tmp.path, originalName: name);
      var item = result.item;
      final pdfCover = coverFor(pdf);
      if (item.coverFileName == null && pdfCover != null && await pdfCover.exists()) {
        item = await repository.setCover(item.id, await pdfCover.readAsBytes(), p.extension(pdfCover.path));
      }
      _items = await repository.loadAll();
      notifyListeners();
      return item;
    } finally {
      await tmpDir.delete(recursive: true);
    }
  }

  Future<void> remove(LibraryItem item) async {
    await repository.remove(item.id);
    _items = await repository.loadAll();
    notifyListeners();
  }
}
