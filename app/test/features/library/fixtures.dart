import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

/// PNG 1x1 válido, usado como capa nos testes.
final Uint8List tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

File writeZip(Directory dir, String name, Map<String, List<int>> entries) {
  final archive = Archive();
  entries.forEach((path, bytes) => archive.addFile(ArchiveFile.bytes(path, bytes)));
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(ZipEncoder().encodeBytes(archive));
  return file;
}

File writeEpub(
  Directory dir,
  String name, {
  String title = 'Dom Casmurro',
  String author = 'Machado de Assis',
  String chapter1Extra = '',
  String extraMetadata = '',
}) {
  return writeZip(dir, name, {
    'mimetype': utf8.encode('application/epub+zip'),
    'META-INF/container.xml': utf8.encode('''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>'''),
    'OEBPS/content.opf': utf8.encode('''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>$title</dc:title>
    <dc:creator>$author</dc:creator>
    <meta name="cover" content="cover-img"/>
    $extraMetadata
  </metadata>
  <manifest>
    <item id="cover-img" href="images/capa.png" media-type="image/png"/>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="c1" href="text/cap1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="text/cap2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="c1"/>
    <itemref idref="c2"/>
  </spine>
</package>'''),
    'OEBPS/toc.ncx': utf8.encode('''<?xml version="1.0"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <navMap>
    <navPoint id="n1"><navLabel><text>Capítulo I</text></navLabel><content src="text/cap1.xhtml"/>
      <navPoint id="n1a"><navLabel><text>Seção</text></navLabel><content src="text/cap1.xhtml#s1"/></navPoint>
    </navPoint>
    <navPoint id="n2"><navLabel><text>Capítulo II</text></navLabel><content src="text/cap2.xhtml"/></navPoint>
  </navMap>
</ncx>'''),
    'OEBPS/text/cap1.xhtml': utf8.encode('''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>I</title></head>
<body><h1>Do título</h1><p>Uma noite destas…</p><img src="../images/capa.png"/><a href="cap2.xhtml#fim">ir</a><p id="s1">Seção</p>$chapter1Extra</body></html>'''),
    'OEBPS/text/cap2.xhtml': utf8.encode('''<html><body><p id="fim">Fim.</p></body></html>'''),
    'OEBPS/images/capa.png': tinyPng,
  });
}

File writeCbz(Directory dir, String name, {bool withComicInfo = true, String comicInfoExtra = ''}) {
  return writeZip(dir, name, {
    'pagina10.png': tinyPng,
    'pagina2.png': tinyPng,
    'pagina1.png': tinyPng,
    '__MACOSX/._pagina1.png': [0, 1, 2],
    if (withComicInfo)
      'ComicInfo.xml': utf8.encode('''<?xml version="1.0"?>
<ComicInfo><Series>Turma da Mônica</Series><Number>1</Number><Writer>Mauricio de Sousa</Writer>$comicInfoExtra</ComicInfo>'''),
  });
}
