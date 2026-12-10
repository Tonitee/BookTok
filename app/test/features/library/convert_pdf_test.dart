import 'dart:io';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/backend_client.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/domain/book_format.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

void main() {
  test('converte PDF em EPUB pelo backend e adiciona à biblioteca', () async {
    final sources = Directory.systemTemp.createTempSync('booktok_conv_src_');
    final libDir = Directory.systemTemp.createTempSync('booktok_conv_lib_');
    addTearDown(() {
      sources.deleteSync(recursive: true);
      libDir.deleteSync(recursive: true);
    });

    final epubBytes = writeEpub(sources, 'resposta.epub', title: 'Dom Casmurro').readAsBytesSync();
    http.BaseRequest? sent;
    final mock = MockClient.streaming((request, body) async {
      sent = request;
      await body.drain<void>();
      return http.StreamedResponse(Stream.value(epubBytes), 200,
          headers: {'content-type': 'application/epub+zip'});
    });

    SharedPreferences.setMockInitialValues({});
    final backend = BackendClient(await AppSettings.load(), httpClient: mock);
    final library = LibraryController(LibraryRepository(libDir));

    final pdf = File(p.join(sources.path, 'Dom_Casmurro.pdf'))..writeAsBytesSync([37, 80, 68, 70]);
    await library.importPaths([(path: pdf.path, name: 'Dom_Casmurro.pdf')]);
    final pdfItem = library.visibleItems.single;

    final epub = await library.convertPdfToEpub(pdfItem, backend);

    expect(sent!.url.path, '/api/conversions/pdf-to-epub');
    expect((sent as http.MultipartRequest).fields['title'], 'Dom Casmurro');
    expect(epub.format, BookFormat.epub);
    expect(epub.originalName, 'Dom_Casmurro.epub');
    expect(library.visibleItems, hasLength(2));
  });
}
