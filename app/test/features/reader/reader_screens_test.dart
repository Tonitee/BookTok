import 'dart:convert';
import 'dart:io';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/backend_client.dart';
import 'package:booktok/features/account/account_controller.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/domain/library_item.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/posts/data/posts_repository.dart';
import 'package:booktok/features/posts/posts_controller.dart';
import 'package:booktok/features/reader/widgets/quote_selection.dart';
import 'package:booktok/features/social/data/social_api.dart';
import 'package:booktok/features/social/feed_controller.dart';
import 'package:booktok/features/reader/comic/comic_reader_screen.dart';
import 'package:booktok/features/reader/comic/guided/guided_overlay.dart';
import 'package:booktok/features/reader/comic/guided/guided_steps.dart';
import 'package:booktok/features/reader/comic/guided/page_layout.dart';
import 'package:booktok/features/reader/comic/guided/text_popup.dart';
import 'package:booktok/features/reader/epub/epub_reader_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';

void main() {
  late Directory sources;
  late LibraryController library;
  late AppSettings settings;
  late PostsController posts;
  late BackendClient backend;
  late AccountController account;
  late FeedController feed;
  final sentPosts = <Map<String, Object?>>[];

  setUp(() async {
    sources = Directory.systemTemp.createTempSync('booktok_rs_src_');
    final libDir = Directory.systemTemp.createTempSync('booktok_rs_lib_');
    addTearDown(() {
      sources.deleteSync(recursive: true);
      libDir.deleteSync(recursive: true);
    });
    SharedPreferences.setMockInitialValues({
      'account.token': 'tok',
      'account.expiresAt': DateTime.now().add(const Duration(days: 30)).toIso8601String(),
      'account.user': jsonEncode({'id': 'u1', 'name': 'Antonio'}),
    });
    settings = await AppSettings.load();
    sentPosts.clear();
    backend = BackendClient(settings, httpClient: MockClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/posts') {
        final body = (jsonDecode(request.body) as Map).cast<String, Object?>();
        sentPosts.add(body);
        return http.Response(
          jsonEncode({
            'id': 'srv-1',
            'clientId': body['clientId'],
            'author': {'id': 'u1', 'name': 'Antonio', 'reading': {'streak': 2}},
            'book': {'title': body['bookTitle'], 'author': body['bookAuthor'], 'kind': body['bookKind']},
            'text': body['text'],
            'quote': body['quote'],
            'quoteLocation': body['quoteLocation'],
            'commentCount': 0,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            'mine': true,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    }));
    account = AccountController(await SharedPreferences.getInstance(), backend);
    feed = FeedController(SocialApi(backend));
    library = LibraryController(LibraryRepository(libDir));
    posts = PostsController(PostsRepository(Directory('${libDir.path}/profile')));
  });

  Widget host(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          Provider.value(value: backend),
          ChangeNotifierProvider.value(value: account),
          Provider.value(value: feed.api),
          ChangeNotifierProvider.value(value: feed),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: posts),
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

    expect(find.text('Capítulo 1 de 2'), findsOneWidget);
    expect(find.textContaining('Uma noite destas', findRichText: true), findsOneWidget);

    // Toque na borda direita vira a página (aqui, o capítulo cabe numa só).
    final size = tester.getSize(find.byType(EpubReaderScreen));
    await tester.tapAt(Offset(size.width - 10, size.height / 2));
    await tester.pump(const Duration(milliseconds: 500));
    await settleIo(tester);
    expect(find.text('Capítulo 2 de 2'), findsOneWidget);
    expect(find.textContaining('Fim.', findRichText: true), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await waitFor(tester, () => library.visibleItems.single.progress?.position == 1);
    expect(library.visibleItems.single.progress?.position, 1);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('EPUB: segurar o dedo seleciona um trecho e cria um post ligado ao livro', (tester) async {
    final item = await import(tester, writeEpub(sources, 'dom.epub'));
    await tester.pumpWidget(host(EpubReaderScreen(item: item, filePath: library.fileFor(item).path)));
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 500));

    // Toque no centro (zona segura) só esconde/mostra os controles.
    final size = tester.getSize(find.byType(EpubReaderScreen));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Capítulo 1 de 2'), findsOneWidget);

    final text = find.textContaining('Uma noite destas', findRichText: true);
    final start = tester.getTopLeft(text) + const Offset(6, 12);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(QuoteSelectionLayer), findsOneWidget);
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    await tester.tap(find.byKey(const Key('quote-create-post')));
    await tester.pumpAndSettle();
    expect(find.text('Novo post'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('compose-text')), 'Que começo!');
    await tester.pump();
    await tester.tap(find.byKey(const Key('compose-publish')));
    await settleIo(tester);
    await tester.pumpAndSettle();

    // Foi para o feed (servidor) com livro e citação...
    final sent = sentPosts.single;
    expect(sent['bookTitle'], 'Dom Casmurro');
    expect(sent['text'], 'Que começo!');
    expect(sent['quote'] as String, startsWith('Uma noite'));
    expect(sent['quoteLocation'] as String, startsWith('Capítulo 1'));
    expect(feed.posts.single.id, 'srv-1');
    expect(find.text('Post publicado no feed'), findsOneWidget);

    // ...e ficou no aparelho também (perfil e compartilhar como imagem).
    final post = posts.posts.single;
    expect(post.remoteId, 'srv-1');
    expect(post.quote, startsWith('Uma noite'));
    expect(post.comment, 'Que começo!');
    expect(post.itemId, item.id);
    expect(post.bookTitle, 'Dom Casmurro');
    expect(post.bookAuthor, 'Machado de Assis');
    expect(post.location.label, startsWith('Capítulo 1'));
    expect(find.byType(QuoteSelectionLayer), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('EPUB em páginas: só o que cabe na tela, virando entre capítulos', (tester) async {
    final long = List.generate(60, (i) => '<p>Parágrafo $i de um capítulo bem comprido, para ocupar várias telas.</p>').join();
    final item = await import(tester, writeEpub(sources, 'longo.epub', chapter1Extra: long));
    await tester.pumpWidget(host(EpubReaderScreen(item: item, filePath: library.fileFor(item).path)));
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 500));

    String footer() => tester.widget<Text>(find.textContaining(RegExp(r'^\d+ de \d+$'))).data!;
    final total = int.parse(footer().split(' de ').last);
    expect(total, greaterThan(2));
    expect(footer(), '1 de $total');

    final size = tester.getSize(find.byType(EpubReaderScreen));
    final right = Offset(size.width - 10, size.height / 2);
    final left = Offset(10, size.height / 2);

    await tester.tapAt(right);
    await tester.pump();
    expect(footer(), '2 de $total');

    // Nenhuma linha visível fica cortada: tudo o que aparece cabe na janela.
    final clip = tester.renderObject<RenderClipRect>(
      find.descendant(of: find.byType(EpubReaderScreen), matching: find.byType(ClipRect)).first,
    );
    final window = MatrixUtils.transformRect(clip.getTransformTo(null), clip.clipper!.getClip(clip.size));
    for (final p in tester.renderObjectList<RenderParagraph>(find.textContaining('Parágrafo', findRichText: true))) {
      final r = MatrixUtils.transformRect(p.getTransformTo(null), Offset.zero & p.size);
      if (r.overlaps(window)) {
        expect(r.top, greaterThanOrEqualTo(window.top - 1), reason: 'linha cortada em cima');
        expect(r.bottom, lessThanOrEqualTo(window.bottom + 1), reason: 'linha cortada embaixo');
      }
    }

    // Deslizar (de qualquer lugar) também vira; voltando do capítulo 2 cai na última página do 1.
    await tester.flingFrom(Offset(size.width / 2, size.height / 2), const Offset(-300, 0), 1000);
    await tester.pump();
    expect(footer(), '3 de $total');
    for (var i = 3; i <= total; i++) {
      await tester.tapAt(right);
      await tester.pump();
    }
    await settleIo(tester);
    expect(find.text('Capítulo 2 de 2'), findsOneWidget);
    await tester.tapAt(left);
    await tester.pump();
    await settleIo(tester);
    expect(find.text('Capítulo 1 de 2'), findsOneWidget);
    expect(footer(), '$total de $total');

    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('EPUB reabre na página onde parou, mesmo com capítulo grande e depois de mudar a fonte', (tester) async {
    // Mais de 10 mil caracteres: o HTML é montado de forma assíncrona, e a
    // primeira medição acontece antes do texto existir.
    final long = List.generate(150, (i) => '<p>Parágrafo $i de um capítulo bem comprido, para ocupar várias telas.</p>').join();
    expect(long.length, greaterThan(10000));
    var item = await import(tester, writeEpub(sources, 'grande.epub', chapter1Extra: long));

    String footer() => tester.widget<Text>(find.textContaining(RegExp(r'^\d+ de \d+$'))).data!;
    Future<void> open() async {
      await tester.pumpWidget(host(EpubReaderScreen(key: UniqueKey(), item: item, filePath: library.fileFor(item).path)));
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 500));
      await settleIo(tester);
    }

    /// Primeiro parágrafo que aparece inteiro na janela de leitura.
    int firstVisible() {
      final clip = tester.renderObject<RenderClipRect>(
        find.descendant(of: find.byType(EpubReaderScreen), matching: find.byType(ClipRect)).first,
      );
      final window = MatrixUtils.transformRect(clip.getTransformTo(null), clip.clipper!.getClip(clip.size));
      var best = 1 << 30;
      for (final p in tester.renderObjectList<RenderParagraph>(find.textContaining('Parágrafo', findRichText: true))) {
        final r = MatrixUtils.transformRect(p.getTransformTo(null), Offset.zero & p.size);
        if (r.top >= window.top - 1 && r.bottom <= window.bottom + 1) {
          final n = int.parse(RegExp(r'Parágrafo (\d+)').firstMatch(p.text.toPlainText())!.group(1)!);
          if (n < best) best = n;
        }
      }
      return best;
    }

    await open();
    final size = tester.getSize(find.byType(EpubReaderScreen));
    for (var i = 0; i < 5; i++) {
      await tester.tapAt(Offset(size.width - 10, size.height / 2));
      await tester.pump();
    }
    final page = footer();
    final paragraph = firstVisible();
    expect(page, startsWith('6 de '));

    await tester.pumpWidget(const SizedBox());
    await waitFor(tester, () => library.visibleItems.single.progress?.textOffset != null);
    item = library.visibleItems.single;
    final saved = item.progress!;
    expect(saved.position, 0);
    expect(saved.percent, isNotNull);
    expect(saved.percent!, inExclusiveRange(0, 1));

    // Abrir e fechar sem mexer não apaga a posição.
    await open();
    expect(footer(), page);
    expect(firstVisible(), paragraph);
    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
    expect(library.visibleItems.single.progress?.textOffset, saved.textOffset);

    // Com a fonte maior as páginas mudam, mas o trecho continua o mesmo.
    await tester.runAsync(() => settings.setFontScale(1.4));
    await open();
    expect(footer(), isNot(page));
    expect(firstVisible(), inInclusiveRange(paragraph - 1, paragraph + 1));

    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('quadrinho reabre na página onde parou', (tester) async {
    var item = await import(tester, writeCbz(sources, 'hq.cbz'));
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();
    await tester.dragFrom(tester.getTopRight(find.byType(PageView)) + const Offset(-20, 300), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.dragFrom(tester.getTopRight(find.byType(PageView)) + const Offset(-20, 300), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await waitFor(tester, () => library.visibleItems.single.progress?.position == 2);
    item = library.visibleItems.single;
    expect(item.progress!.fraction, 1.0);

    await tester.pumpWidget(host(ComicReaderScreen(key: UniqueKey(), item: item)));
    await tester.pump();
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.initialPage, 2);
    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
  });

  testWidgets('leitor de quadrinhos abre as páginas e salva a posição', (tester) async {
    final item = await import(tester, writeCbz(sources, 'hq.cbz'));
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();

    expect(find.byType(PageView), findsOneWidget);
    await tester.dragFrom(tester.getTopRight(find.byType(PageView)) + const Offset(-20, 300), const Offset(-600, 0));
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

  /// Swipe vertical no meio da tela (para cima = próximo texto).
  Future<void> swipe(WidgetTester tester, {required bool up}) async {
    await tester.dragFrom(tester.getCenter(find.byType(PageView)), Offset(0, up ? -300 : 300));
    // A virada da folha espera alguns quadros antes de animar.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// Enquadramento mostrado agora pela leitura guiada (null = página limpa).
  NRect? shownView(WidgetTester tester) {
    final overlay = find.byType(GuidedOverlay);
    if (overlay.evaluate().isEmpty) return null;
    return tester.widget<GuidedOverlay>(overlay).from?.view;
  }

  testWidgets('swipe vertical aproxima quadro a quadro (estilo "Só quadros") e lembra onde parou', (tester) async {
    // Página com dois quadros empilhados (borda preta, interior cinza).
    final page = img.Image(width: 300, height: 450);
    img.fill(page, color: img.ColorRgb8(255, 255, 255));
    for (final (y1, y2) in [(20, 210), (240, 430)]) {
      img.fillRect(page, x1: 20, y1: y1, x2: 280, y2: y2, color: img.ColorRgb8(150, 150, 150));
      img.drawRect(page, x1: 20, y1: y1, x2: 280, y2: y2, color: img.ColorRgb8(0, 0, 0), thickness: 3);
    }
    final png = img.encodePng(page);
    final cbz = writeZip(sources, 'guiada.cbz', {'p1.png': png, 'p2.png': png});
    await settings.setGuidedStyle('panels');

    final item = await import(tester, cbz);
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();
    expect(find.byType(GuidedOverlay), findsNothing);

    // O primeiro swipe espera a análise da página e já mostra o 1º quadro.
    await swipe(tester, up: true);
    await waitFor(tester, () => shownView(tester) != null);
    await tester.pump(const Duration(milliseconds: 500));
    expect(shownView(tester)!.top, lessThan(0.2));
    final zoom = tester.widget<Transform>(
      find.descendant(of: find.byType(GuidedOverlay), matching: find.byType(Transform)).first,
    );
    expect(zoom.transform.getMaxScaleOnAxis(), greaterThan(1.5));
    // Sem contador de textos/quadros na tela.
    expect(find.textContaining(' de 2'), findsNothing);

    await swipe(tester, up: true);
    expect(shownView(tester)!.top, greaterThan(0.4));
    expect(settings.guidedSpots(item.id), {0: 2});

    // Sai da leitura guiada virando de lado e volta: o swipe para cima
    // continua do 2º quadro, não do 1º.
    final left = tester.getTopLeft(find.byType(PageView));
    await tester.dragFrom(left + const Offset(400, 300), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    expect(shownView(tester), isNull);
    await tester.dragFrom(left + const Offset(200, 300), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    expect(shownView(tester), isNull);
    await swipe(tester, up: true);
    expect(shownView(tester)!.top, greaterThan(0.4));

    // Depois do último quadro: só a página, ainda na 1.
    await swipe(tester, up: true);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.byType(GuidedOverlay), findsNothing);
    // Mais um swipe passa para a próxima página, no 1º quadro.
    await swipe(tester, up: true);
    expect(find.text('2/2'), findsOneWidget);
    expect(shownView(tester)!.top, lessThan(0.2));

    // Para baixo: volta ao começo da página 2 (limpa, e esquece o lugar) e depois à página 1.
    await swipe(tester, up: false);
    expect(shownView(tester), isNull);
    expect(settings.guidedSpots(item.id), {0: 2});
    await swipe(tester, up: false);
    expect(find.text('1/2'), findsOneWidget);
    expect(shownView(tester)!.top, greaterThan(0.4));

    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
  });

  testWidgets('menu do quadrinho junta leitura guiada e sentido da leitura', (tester) async {
    final png = img.encodePng(img.Image(width: 30, height: 45));
    final item = await import(tester, writeZip(sources, 'menu.cbz', {'p1.png': png, 'p2.png': png}));
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();
    final size = tester.getSize(find.byType(PageView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    // (o toque espera o tempo do toque duplo do zoom)
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 300));
    // Um botão só na ilha.
    expect(find.byIcon(Icons.center_focus_strong), findsNothing);
    expect(find.byIcon(Icons.format_textdirection_l_to_r), findsNothing);
    await tester.tap(find.byTooltip('Opções do quadrinho'));
    await tester.pumpAndSettle();
    expect(find.text('Texto em destaque'), findsOneWidget);
    await tester.tap(find.text('Só quadros'));
    await tester.pump();
    expect(settings.guidedStyle, 'panels');
    await tester.tap(find.text('Mangá'));
    await tester.pumpAndSettle();
    expect(settings.comicRightToLeft, isTrue);
    expect(find.text('Mostrar áreas achadas'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
  });

  testWidgets('texto em destaque: swipe para cima amplia o texto sem escurecer a página', (tester) async {
    final page = img.Image(width: 600, height: 900);
    img.fill(page, color: img.ColorRgb8(150, 150, 150));
    img.fillRect(page, x1: 150, y1: 150, x2: 450, y2: 260, color: img.ColorRgb8(255, 255, 255));
    img.drawString(page, 'ONDE VOCE', font: img.arial24, x: 210, y: 170, color: img.ColorRgb8(0, 0, 0));
    img.drawString(page, 'ESTAVA ONTEM?', font: img.arial24, x: 190, y: 205, color: img.ColorRgb8(0, 0, 0));
    final cbz = writeZip(sources, 'destaque.cbz', {'p1.png': img.encodePng(page), 'p2.png': img.encodePng(page)});
    expect(settings.guidedStyle, 'popup');

    final item = await import(tester, cbz);
    await tester.pumpWidget(host(ComicReaderScreen(item: item)));
    await tester.pump();
    expect(find.byType(TextPopup), findsNothing);

    await swipe(tester, up: true);
    await waitFor(tester, () => find.byType(TextPopup).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TextPopup), findsOneWidget);
    // O destaque é maior que o trecho original e fica sobre ele.
    final box = tester.getRect(find.descendant(of: find.byType(TextPopup), matching: find.byType(ClipRRect)));
    expect(box.width, greaterThan(tester.getSize(find.byType(PageView)).width * 0.4));
    // Nada escurece a página.
    expect(
      find.byWidgetPredicate((w) => w is ColoredBox && w.color.a > 0 && w.color.a < 1 && w.color.r == 0),
      findsNothing,
    );

    // Swipe a mais: só a página; o seguinte vira a página.
    await swipe(tester, up: true);
    expect(find.byType(TextPopup), findsNothing);
    expect(find.text('1/2'), findsOneWidget);
    await swipe(tester, up: true);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.byType(TextPopup), findsOneWidget);

    // Swipe horizontal continua virando a página.
    await tester.dragFrom(tester.getTopLeft(find.byType(PageView)) + const Offset(20, 300), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    expect(find.byType(TextPopup), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
  });

  test('guidedMove: um swipe a mais mostra só a página antes de trocar de página', () {
    expect(guidedMove(step: 0, count: 2, forward: true), (pageDelta: 0, step: 1));
    expect(guidedMove(step: 2, count: 2, forward: true), (pageDelta: 0, step: 3));
    expect(guidedMove(step: 3, count: 2, forward: true).pageDelta, 1);
    expect(guidedMove(step: 1, count: 2, forward: false), (pageDelta: 0, step: 0));
    expect(guidedMove(step: 0, count: 2, forward: false).pageDelta, -1);
    expect(guidedMove(step: 3, count: 2, forward: false), (pageDelta: 0, step: 2));
    expect(guidedMove(step: 0, count: 0, forward: true).pageDelta, 1);
    expect(guidedLanding(count: 3, forward: true), 1);
    expect(guidedLanding(count: 3, forward: false), 3);
    expect(guidedLanding(count: 0, forward: false), 0);
  });
}
