import 'dart:io';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/backend_client.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/domain/library_item.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/reader/comic/comic_reader_screen.dart';
import 'package:booktok/features/reader/epub/epub_reader_screen.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';

void main() {
  late Directory sources;
  late LibraryController library;
  late AppSettings settings;

  setUp(() async {
    sources = Directory.systemTemp.createTempSync('booktok_rs_src_');
    final libDir = Directory.systemTemp.createTempSync('booktok_rs_lib_');
    addTearDown(() {
      sources.deleteSync(recursive: true);
      libDir.deleteSync(recursive: true);
    });
    SharedPreferences.setMockInitialValues({});
    settings = await AppSettings.load();
    library = LibraryController(LibraryRepository(libDir));
  });

  Widget host(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          Provider(create: (_) => BackendClient(settings)),
          ChangeNotifierProvider.value(value: library),
        ],
        child: MaterialApp(home: child),
      );

  /// Deixa o IO real (arquivos) terminar dentro do teste de widget.
  Future<void> settleIo(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
  }

  /// Espera o IO real terminar até a condição valer (o CI pode ser lento).
  Future<void> waitFor(WidgetTester tester, bool Function() condition) async {
    for (var i = 0; i < 100 && !condition(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  Future<LibraryItem> import(WidgetTester tester, File file) async {
    await tester.runAsync(() => library.importPaths([(path: file.path, name: file.uri.pathSegments.last)]));
    return library.visibleItems.single;
  }

  testWidgets('leitor de EPUB mostra o capítulo e navega', (tester) async {
    final item = await import(tester, writeEpub(sources, 'dom.epub'));
    await tester.pumpWidget(host(EpubReaderScreen(item: item, filePath: library.fileFor(item).path)));
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('1/2'), findsOneWidget);
    expect(find.textContaining('Uma noite destas', findRichText: true), findsOneWidget);

    await tester.tap(find.byTooltip('Próximo capítulo'));
    await tester.pump(const Duration(milliseconds: 500));
    await settleIo(tester);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.textContaining('Fim.', findRichText: true), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await waitFor(tester, () => library.visibleItems.single.progress?.position == 1);
    expect(library.visibleItems.single.progress?.position, 1);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('leitor de quadrinhos abre as páginas e salva a posição', (tester) async {
    final item = await import(tester, writeCbz(sources, 'hq.cbz'));
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();

    expect(find.byType(PageView), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await waitFor(tester, () => library.visibleItems.single.progress?.position == 1);
    final progress = library.visibleItems.single.progress;
    expect(progress?.total, 3);
    expect(progress?.position, 1);
  });

  testWidgets('CBR em RAR oferece conversão pelo servidor', (tester) async {
    final rar = File('${sources.path}/real.cbr')..writeAsBytesSync([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]);
    final item = await import(tester, rar);
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();
    expect(find.text('Converter para CBZ'), findsOneWidget);
  });

  testWidgets('leitura guiada detecta os quadros e avança quadro a quadro', (tester) async {
    // Página com dois quadros empilhados (borda preta, interior cinza).
    final page = img.Image(width: 300, height: 450);
    img.fill(page, color: img.ColorRgb8(255, 255, 255));
    for (final (y1, y2) in [(20, 210), (240, 430)]) {
      img.fillRect(page, x1: 20, y1: y1, x2: 280, y2: y2, color: img.ColorRgb8(150, 150, 150));
      img.drawRect(page, x1: 20, y1: y1, x2: 280, y2: y2, color: img.ColorRgb8(0, 0, 0), thickness: 3);
    }
    final png = img.encodePng(page);
    final cbz = writeZip(sources, 'guiada.cbz', {'p1.png': png, 'p2.png': png});
    await settings.setComicGuided(true);

    final item = await import(tester, cbz);
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(PageView)));
    await waitFor(tester, () => find.textContaining('quadros · passo').evaluate().isNotEmpty);
    expect(find.text('2 quadros · passo 1 de 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2 quadros · passo 2 de 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2/2'), findsOneWidget);

    await tester.tap(find.byTooltip('Desligar leitura guiada'));
    await tester.pump();
    expect(settings.comicGuided, isFalse);
    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
  });
}
