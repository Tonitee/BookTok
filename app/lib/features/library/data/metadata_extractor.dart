import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../../identify/domain/book_identity.dart';
import '../../identify/domain/isbn.dart';
import '../domain/book_format.dart';

/// Metadados lidos do próprio arquivo na importação.
class ExtractedMetadata {
  const ExtractedMetadata({
    this.title,
    this.author,
    this.coverBytes,
    this.coverExtension,
    this.hints = FileHints.empty,
  });

  final String? title;
  final String? author;
  final Uint8List? coverBytes;

  /// Extensão da capa, com ponto (ex.: `.jpg`).
  final String? coverExtension;

  /// Pistas para achar o livro no catálogo (ISBN, série/número, editora, ano).
  final FileHints hints;

  static const empty = ExtractedMetadata();
}

/// Lê título, autor e capa de EPUB e CBZ. PDF e CBR ficam só com o nome do
/// arquivo por enquanto: a capa do PDF virá com o leitor (etapa 2), e CBR é
/// RAR, que não tem decodificador em Dart puro.
class MetadataExtractor {
  const MetadataExtractor();

  static const _imageExtensions = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};

  ExtractedMetadata extract(String filePath, BookFormat format) {
    try {
      switch (format) {
        case BookFormat.epub:
          return _withArchive(filePath, _fromEpub);
        case BookFormat.cbz:
          return _withArchive(filePath, _fromCbz);
        case BookFormat.pdf:
        case BookFormat.cbr:
          return ExtractedMetadata.empty;
      }
    } catch (_) {
      // Arquivo corrompido ou fora do padrão: importa assim mesmo, só sem
      // metadados.
      return ExtractedMetadata.empty;
    }
  }

  /// Gera um título legível a partir do nome do arquivo.
  static String titleFromFileName(String fileName) {
    final base = p.basenameWithoutExtension(fileName);
    final cleaned = base.replaceAll(RegExp(r'[_]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isEmpty ? fileName : cleaned;
  }

  ExtractedMetadata _withArchive(
    String filePath,
    ExtractedMetadata Function(Archive archive) read,
  ) {
    final input = InputFileStream(filePath);
    try {
      return read(ZipDecoder().decodeStream(input));
    } finally {
      input.closeSync();
    }
  }

  ExtractedMetadata _fromEpub(Archive archive) {
    final container = _readText(archive, 'META-INF/container.xml');
    if (container == null) return ExtractedMetadata.empty;

    final opfPath = XmlDocument.parse(container)
        .findAllElements('rootfile')
        .map((e) => e.getAttribute('full-path'))
        .whereType<String>()
        .firstOrNull;
    if (opfPath == null) return ExtractedMetadata.empty;

    final opfText = _readText(archive, opfPath);
    if (opfText == null) return ExtractedMetadata.empty;
    final opf = XmlDocument.parse(opfText);

    final title = _firstText(opf, 'title');
    final author = _firstText(opf, 'creator');
    final hints = FileHints(
      isbns: _epubIsbns(archive, opf),
      publisher: _firstText(opf, 'publisher'),
      year: _year(_firstText(opf, 'date')),
      language: _firstText(opf, 'language'),
    );

    final coverHref = _epubCoverHref(opf);
    Uint8List? coverBytes;
    String? coverExt;
    if (coverHref != null) {
      final coverPath = p.posix.normalize(
        p.posix.join(p.posix.dirname(opfPath), Uri.decodeFull(coverHref)),
      );
      final file = archive.findFile(coverPath);
      if (file != null) {
        coverBytes = file.content;
        coverExt = p.extension(coverPath).toLowerCase();
      }
    }

    return ExtractedMetadata(
      title: title,
      author: author,
      coverBytes: coverBytes,
      coverExtension: coverExt,
      hints: hints,
    );
  }

  /// ISBN do `dc:identifier` ou, se não tiver, da página de créditos (ficha
  /// catalográfica), que nas edições brasileiras costuma trazer "ISBN 978-...".
  static List<String> _epubIsbns(Archive archive, XmlDocument opf) {
    final fromOpf = <String>{};
    for (final e in opf.descendantElements.where((e) => e.name.local == 'identifier' || e.name.local == 'source')) {
      final text = e.innerText.trim();
      final scheme = (e.getAttribute('opf:scheme') ?? e.getAttribute('scheme') ?? '').toLowerCase();
      final isbn = (scheme.contains('isbn') || text.toLowerCase().contains('isbn') || RegExp(r'^[\d\-\s]{10,17}[\dXx]$').hasMatch(text))
          ? toIsbn13(text)
          : null;
      if (isbn != null) fromOpf.add(isbn);
    }
    if (fromOpf.isNotEmpty) return fromOpf.toList();

    final pages = archive.files.where((f) => f.isFile && RegExp(r'\.x?html?$', caseSensitive: false).hasMatch(f.name)).toList()
      ..sort((a, b) => naturalCompare(a.name, b.name));
    final likely = RegExp(r'cop|cred|right|isbn|ficha|info|front|title|rosto|legal', caseSensitive: false);
    final toScan = {...pages.where((f) => likely.hasMatch(p.posix.basename(f.name))), ...pages.take(6)}.take(14);
    for (final page in toScan) {
      final found = findIsbns(utf8.decode(page.content, allowMalformed: true));
      if (found.isNotEmpty) return found;
    }
    return const [];
  }

  static int? _year(String? date) {
    final m = RegExp(r'\d{4}').firstMatch(date ?? '');
    return m == null ? null : int.parse(m.group(0)!);
  }

  String? _epubCoverHref(XmlDocument opf) {
    final items = opf.findAllElements('item').toList();

    // EPUB 3: <item properties="cover-image" .../>
    for (final item in items) {
      final props = item.getAttribute('properties') ?? '';
      if (props.split(' ').contains('cover-image')) {
        return item.getAttribute('href');
      }
    }

    // EPUB 2: <meta name="cover" content="id-do-item"/>
    final coverId = opf
        .findAllElements('meta')
        .where((m) => m.getAttribute('name') == 'cover')
        .map((m) => m.getAttribute('content'))
        .whereType<String>()
        .firstOrNull;
    if (coverId != null) {
      for (final item in items) {
        if (item.getAttribute('id') == coverId) return item.getAttribute('href');
      }
    }
    return null;
  }

  ExtractedMetadata _fromCbz(Archive archive) {
    final images = archive.files
        .where((f) => f.isFile && _isImage(f.name) && !_isHidden(f.name))
        .toList()
      ..sort((a, b) => naturalCompare(a.name, b.name));

    String? title;
    String? author;
    var hints = FileHints(pageCount: images.isEmpty ? null : images.length);
    final infoEntry = archive.files.where((f) => p.posix.basename(f.name).toLowerCase() == 'comicinfo.xml').firstOrNull;
    if (infoEntry != null) {
      final info = XmlDocument.parse(utf8.decode(infoEntry.content, allowMalformed: true));
      final series = _firstText(info, 'Series');
      final number = _firstText(info, 'Number');
      final issueTitle = _firstText(info, 'Title');
      title = [
        if (series != null) number != null ? '$series #$number' : series,
        ?issueTitle,
      ].join(' - ');
      if (title.isEmpty) title = null;
      author = _firstText(info, 'Writer');
      final gtin = toIsbn13(_firstText(info, 'GTIN'));
      hints = FileHints(
        isbns: [?gtin],
        series: series,
        number: number,
        publisher: _firstText(info, 'Publisher'),
        year: int.tryParse(_firstText(info, 'Year') ?? ''),
        language: _firstText(info, 'LanguageISO'),
        pageCount: int.tryParse(_firstText(info, 'PageCount') ?? '') ?? hints.pageCount,
      );
    }

    final cover = images.firstOrNull;
    return ExtractedMetadata(
      title: title,
      author: author,
      coverBytes: cover?.content,
      coverExtension: cover == null ? null : p.extension(cover.name).toLowerCase(),
      hints: hints,
    );
  }

  static bool _isImage(String name) => _imageExtensions.contains(p.extension(name).toLowerCase());

  static bool _isHidden(String name) =>
      name.startsWith('__MACOSX/') || p.posix.basename(name).startsWith('.');

  static String? _readText(Archive archive, String path) {
    final file = archive.findFile(path);
    if (file == null) return null;
    return utf8.decode(file.content, allowMalformed: true);
  }

  static String? _firstText(XmlDocument doc, String localName) {
    final text = doc.descendantElements
        .where((e) => e.name.local == localName)
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .firstOrNull;
    return text;
  }
}

/// Ordenação "natural": `pagina2.jpg` vem antes de `pagina10.jpg`.
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final ma = re.allMatches(a.toLowerCase()).toList();
  final mb = re.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < ma.length && i < mb.length; i++) {
    final sa = ma[i].group(0)!;
    final sb = mb[i].group(0)!;
    final na = int.tryParse(sa);
    final nb = int.tryParse(sb);
    final c = (na != null && nb != null) ? na.compareTo(nb) : sa.compareTo(sb);
    if (c != 0) return c;
  }
  return ma.length.compareTo(mb.length);
}
