import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

/// Entrada do sumário.
class EpubTocEntry {
  const EpubTocEntry({required this.title, required this.href, this.depth = 0});
  final String title;

  /// Caminho dentro do EPUB, podendo ter `#âncora`.
  final String href;
  final int depth;
}

/// EPUB aberto em memória: capítulos na ordem de leitura (spine), sumário e
/// recursos (imagens).
class EpubDocument {
  EpubDocument._(this._files, this.title, this.spine, this.toc);

  final Map<String, Uint8List> _files;
  final String? title;

  /// Caminhos dos capítulos, na ordem de leitura.
  final List<String> spine;
  final List<EpubTocEntry> toc;

  int get chapterCount => spine.length;

  static Future<EpubDocument> open(String path) => Isolate.run(() => parse(File(path).readAsBytesSync()));

  static EpubDocument parse(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, Uint8List>{
      for (final f in archive.files)
        if (f.isFile) f.name: f.content,
    };

    String? text(String path) {
      final data = files[path];
      return data == null ? null : utf8.decode(data, allowMalformed: true);
    }

    final container = text('META-INF/container.xml');
    if (container == null) throw const FormatException('EPUB sem META-INF/container.xml');
    final opfPath = XmlDocument.parse(container)
        .findAllElements('rootfile')
        .map((e) => e.getAttribute('full-path'))
        .whereType<String>()
        .first;
    final opfDir = p.posix.dirname(opfPath);
    final opf = XmlDocument.parse(text(opfPath) ?? (throw const FormatException('OPF não encontrado')));

    String resolve(String base, String href) {
      final clean = Uri.decodeFull(href.split('#').first);
      final dir = base == '.' ? '' : base;
      return p.posix.normalize(p.posix.join(dir, clean));
    }

    final manifest = <String, ({String href, String? props, String? mediaType})>{};
    for (final item in opf.findAllElements('item')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id == null || href == null) continue;
      manifest[id] = (
        href: resolve(opfDir, href),
        props: item.getAttribute('properties'),
        mediaType: item.getAttribute('media-type'),
      );
    }

    final spineEl = opf.findAllElements('spine').firstOrNull;
    final spine = <String>[
      for (final ref in opf.findAllElements('itemref'))
        if (manifest[ref.getAttribute('idref')] case final m? when files.containsKey(m.href)) m.href,
    ];
    if (spine.isEmpty) throw const FormatException('EPUB sem capítulos');

    final title = opf.descendantElements
        .where((e) => e.name.local == 'title')
        .map((e) => e.innerText.trim())
        .firstOrNull;

    // Sumário: EPUB 3 (nav.xhtml) ou EPUB 2 (toc.ncx).
    var toc = <EpubTocEntry>[];
    final nav = manifest.values.where((m) => (m.props ?? '').split(' ').contains('nav')).firstOrNull;
    if (nav != null && text(nav.href) != null) {
      toc = _parseNav(text(nav.href)!, p.posix.dirname(nav.href), resolve);
    }
    if (toc.isEmpty) {
      final ncxId = spineEl?.getAttribute('toc');
      final ncx = manifest[ncxId] ??
          manifest.values.where((m) => m.mediaType == 'application/x-dtbncx+xml').firstOrNull;
      if (ncx != null && text(ncx.href) != null) {
        toc = _parseNcx(text(ncx.href)!, p.posix.dirname(ncx.href), resolve);
      }
    }

    return EpubDocument._(files, title, spine, toc);
  }

  static List<EpubTocEntry> _parseNav(
      String xhtml, String dir, String Function(String, String) resolve) {
    final doc = XmlDocument.parse(xhtml);
    final navEl = doc.descendantElements.where((e) {
      if (e.name.local != 'nav') return false;
      final type = e.attributes.where((a) => a.name.local == 'type').map((a) => a.value).firstOrNull;
      return type == 'toc';
    }).firstOrNull ??
        doc.descendantElements.where((e) => e.name.local == 'nav').firstOrNull;
    if (navEl == null) return const [];

    final entries = <EpubTocEntry>[];
    void walk(XmlElement list, int depth) {
      for (final li in list.childElements.where((e) => e.name.local == 'li')) {
        final a = li.childElements.where((e) => e.name.local == 'a').firstOrNull;
        final href = a?.getAttribute('href');
        if (a != null && href != null) {
          entries.add(EpubTocEntry(title: a.innerText.trim(), href: _withAnchor(resolve(dir, href), href), depth: depth));
        }
        for (final sub in li.childElements.where((e) => e.name.local == 'ol')) {
          walk(sub, depth + 1);
        }
      }
    }

    for (final ol in navEl.childElements.where((e) => e.name.local == 'ol')) {
      walk(ol, 0);
    }
    return entries;
  }

  static List<EpubTocEntry> _parseNcx(
      String ncxText, String dir, String Function(String, String) resolve) {
    final doc = XmlDocument.parse(ncxText);
    final entries = <EpubTocEntry>[];
    void walk(XmlElement parent, int depth) {
      for (final point in parent.childElements.where((e) => e.name.local == 'navPoint')) {
        final label = point.descendantElements.where((e) => e.name.local == 'text').firstOrNull?.innerText.trim();
        final src = point.childElements.where((e) => e.name.local == 'content').firstOrNull?.getAttribute('src');
        if (label != null && src != null) {
          entries.add(EpubTocEntry(title: label, href: _withAnchor(resolve(dir, src), src), depth: depth));
        }
        walk(point, depth + 1);
      }
    }

    final navMap = doc.descendantElements.where((e) => e.name.local == 'navMap').firstOrNull;
    if (navMap != null) walk(navMap, 0);
    return entries;
  }

  static String _withAnchor(String resolved, String original) {
    final i = original.indexOf('#');
    return i < 0 ? resolved : '$resolved${original.substring(i)}';
  }

  List<int>? _chapterSizes;

  /// Tamanho aproximado do texto de cada capítulo (sem as tags), para medir
  /// o progresso no livro todo: um capítulo longo pesa mais que um curto.
  List<int> get chapterSizes => _chapterSizes ??= [
        for (final path in spine)
          utf8
              .decode(_files[path] ?? const [], allowMalformed: true)
              .replaceAll(RegExp(r'<[^>]*>'), '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .length
              .clamp(1, 1 << 30),
      ];

  /// Progresso no livro todo (0 a 1) estando a [fraction] do capítulo [chapter].
  double bookFraction(int chapter, double fraction) {
    final sizes = chapterSizes;
    if (sizes.isEmpty) return 0;
    final total = sizes.fold<int>(0, (a, b) => a + b);
    final before = sizes.take(chapter.clamp(0, sizes.length)).fold<int>(0, (a, b) => a + b);
    final current = chapter < sizes.length ? sizes[chapter] : 0;
    return ((before + current * fraction.clamp(0, 1)) / total).clamp(0, 1).toDouble();
  }

  /// Índice do capítulo para um caminho (com ou sem âncora).
  int? chapterIndexOf(String href) {
    final i = spine.indexOf(href.split('#').first);
    return i < 0 ? null : i;
  }

  /// Resolve um link relativo encontrado dentro de um capítulo.
  String resolveLink(int chapter, String href) {
    final anchor = href.contains('#') ? href.substring(href.indexOf('#')) : '';
    final path = href.split('#').first;
    if (path.isEmpty) return '${spine[chapter]}$anchor';
    final dir = p.posix.dirname(spine[chapter]);
    return '${p.posix.normalize(p.posix.join(dir == '.' ? '' : dir, Uri.decodeFull(path)))}$anchor';
  }

  /// HTML do corpo do capítulo, com imagens embutidas como `data:` URIs para
  /// que o renderizador não precise acessar o arquivo.
  String chapterHtml(int index) {
    final path = spine[index];
    final raw = utf8.decode(_files[path]!, allowMalformed: true);
    final dir = p.posix.dirname(path);

    final bodyMatch = RegExp(r'<body[^>]*>([\s\S]*)</body>', caseSensitive: false).firstMatch(raw);
    var body = bodyMatch?.group(1) ?? raw;

    // <svg><image xlink:href="..."/></svg> (comum em capas) vira <img>.
    body = body.replaceAllMapped(
      RegExp(r'<svg[\s\S]*?<image[^>]*?(?:xlink:)?href="([^"]+)"[\s\S]*?</svg>', caseSensitive: false),
      (m) => '<img src="${m.group(1)}"/>',
    );

    body = body.replaceAllMapped(
      RegExp(r'''(<img\b[^>]*?\bsrc\s*=\s*)(["'])([^"']+)\2''', caseSensitive: false),
      (m) {
        final src = m.group(3)!;
        if (src.startsWith('data:') || src.contains('://')) return m.group(0)!;
        final resolved = p.posix.normalize(p.posix.join(dir == '.' ? '' : dir, Uri.decodeFull(src)));
        final data = _files[resolved];
        if (data == null) return m.group(0)!;
        return '${m.group(1)}"data:${_mimeOf(resolved)};base64,${base64Encode(data)}"';
      },
    );
    return body;
  }

  static String _mimeOf(String path) => switch (p.extension(path).toLowerCase()) {
        '.png' => 'image/png',
        '.gif' => 'image/gif',
        '.webp' => 'image/webp',
        '.svg' => 'image/svg+xml',
        _ => 'image/jpeg',
      };
}
