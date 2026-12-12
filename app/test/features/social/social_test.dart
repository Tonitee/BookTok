import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/backend_client.dart';
import 'package:booktok/features/account/account_controller.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/social/data/social_api.dart';
import 'package:booktok/features/social/data/social_models.dart';
import 'package:booktok/features/social/feed_controller.dart';
import 'package:booktok/features/social/profile_sync.dart';
import 'package:booktok/features/social/ui/feed_screen.dart';
import 'package:booktok/features/social/ui/post_thread_screen.dart';
import 'package:booktok/features/social/ui/public_profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> author(String id, String name, {int streak = 0, int minutes = 0}) => {
  'id': id,
  'name': name,
  'reading': {'minutes': minutes, 'pages': 0, 'goalMinutes': 20, 'goalPages': 20, 'streak': streak},
};

Map<String, Object?> postJson(String id, {String who = 'Marina', int comments = 0, bool mine = false}) => {
  'id': id,
  'clientId': 'c-$id',
  'author': author('u-$who', who, streak: 12, minutes: 18),
  'book': {'title': 'Dom Casmurro', 'author': 'Machado de Assis', 'kind': 'book'},
  'text': 'O problema nunca foi a Capitu.',
  'quote': 'Capitu, apesar daqueles olhos que o diabo lhe deu...',
  'quoteNote': 'O narrador já entrega o julgamento.',
  'quoteLocation': 'Cap. XXXII',
  'commentCount': comments,
  'createdAt': DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String(),
  'mine': mine,
};

Map<String, Object?> commentJson(String id, String who, String text, {String? parent}) => {
  'id': id,
  'parentId': parent,
  'author': author('u-$who', who, streak: 3),
  'text': text,
  'createdAt': DateTime.now().toUtc().toIso8601String(),
  'deleted': false,
  'mine': false,
};

void main() {
  group('modelos', () {
    test('monta as threads pela parentId e conta as respostas', () {
      SocialComment c(String id, [String? parent]) => SocialComment(id: id, parentId: parent, createdAt: DateTime(2026));
      final tree = buildCommentTree([c('a'), c('b', 'a'), c('c', 'b'), c('d'), c('e', 'sumiu')]);
      expect(tree.map((n) => n.comment.id), ['a', 'd', 'e']);
      expect(tree.first.replies.single.comment.id, 'b');
      expect(tree.first.descendants, 2);
    });

    test('anel: frações das metas e sem meta de páginas vira anel único', () {
      const r = ReadingToday(minutes: 10, pages: 30, goalMinutes: 20, goalPages: 20, streak: 4);
      expect(r.timeFraction, 0.5);
      expect(r.pagesFraction, 1);
      expect(const ReadingToday(minutes: 5, goalMinutes: 20).pagesFraction, isNull);
      expect(const ReadingToday(minutes: 1).timeFraction, 1);
    });

    test('foto do perfil é recortada em quadrado e reduzida', () {
      final big = img.Image(width: 900, height: 600);
      final out = shrinkAvatar(Uint8List.fromList(img.encodePng(big)))!;
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, SocialProfileSync.avatarSize);
      expect(decoded.height, SocialProfileSync.avatarSize);
      expect(shrinkAvatar(Uint8List.fromList([1, 2, 3])), isNull);
    });
  });

  group('telas', () {
    late AppSettings settings;
    late BackendClient backend;
    late AccountController account;
    late FeedController feed;
    late LibraryController library;
    late List<http.Request> requests;
    late Directory dir;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('booktok_social_');
      addTearDown(() => dir.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({
        'account.token': 'tok',
        'account.expiresAt': DateTime.now().add(const Duration(days: 30)).toIso8601String(),
        'account.user': jsonEncode({'id': 'u-Antonio', 'name': 'Antonio'}),
      });
      settings = await AppSettings.load();
      requests = [];
      backend = BackendClient(settings, httpClient: MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        Object? body;
        if (path == '/api/feed') {
          body = {
            'posts': [postJson('p1', comments: 3), postJson('p2', who: 'Caio')],
            'nextBefore': null,
          };
        } else if (path == '/api/posts/p1' && request.method == 'GET') {
          body = {
            'post': postJson('p1', comments: 3),
            'comments': [
              commentJson('c1', 'Caio', 'Concordo!'),
              commentJson('c2', 'Bia', 'Mas e o retrato?', parent: 'c1'),
              commentJson('c3', 'Marina', 'Quem segura a caneta é ele.', parent: 'c2'),
            ],
          };
        } else if (path == '/api/posts/p1/comments') {
          final sent = jsonDecode(request.body) as Map;
          body = {
            ...commentJson('c4', 'Antonio', sent['text'] as String, parent: sent['parentId'] as String?),
            'mine': true,
          };
        } else if (path == '/api/users/u-Marina') {
          body = {
            'id': 'u-Marina',
            'name': 'Marina',
            'since': '2026-11-02T00:00:00Z',
            'reading': {'minutes': 27, 'pages': 25, 'goalMinutes': 30, 'goalPages': 25, 'streak': 12},
            'booksRead': 23,
            'days': [
              {'date': DateTime.now().subtract(const Duration(days: 1)).toIso8601String().substring(0, 10), 'seconds': 1800, 'pages': 25},
            ],
            'totalMinutes': 2460,
            'postCount': 1,
            'readingNow': [
              {'title': 'Grande Sertão', 'kind': 'book'},
            ],
            'mine': false,
          };
        } else if (path == '/api/users/u-Marina/posts') {
          body = {
            'posts': [postJson('p1')],
            'nextBefore': null,
          };
        } else {
          return http.Response('{}', 404);
        }
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
      }));
      account = AccountController(await SharedPreferences.getInstance(), backend);
      feed = FeedController(SocialApi(backend));
      library = LibraryController(LibraryRepository(dir));
    });

    void tallScreen(WidgetTester tester) {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    Widget host(Widget child) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        Provider.value(value: backend),
        ChangeNotifierProvider.value(value: account),
        Provider.value(value: feed.api),
        ChangeNotifierProvider.value(value: feed),
        ChangeNotifierProvider.value(value: library),
      ],
      child: MaterialApp(home: child),
    );

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    testWidgets('feed mostra os posts com ofensiva, citação e o botão de criar post', (tester) async {
      await tester.pumpWidget(host(const FeedScreen()));
      await settle(tester);

      expect(find.text('Feed'), findsOneWidget);
      expect(find.text('Marina'), findsOneWidget);
      expect(find.text('Caio'), findsOneWidget);
      expect(find.text('12'), findsNWidgets(2));
      expect(find.textContaining('Capitu, apesar'), findsNWidgets(2));
      expect(find.text('3 comentários'), findsOneWidget);
      expect(find.byKey(const Key('feed-compose')), findsOneWidget);

      await tester.tap(find.byKey(const Key('feed-compose')));
      await tester.pumpAndSettle();
      expect(find.text('Novo post'), findsOneWidget);
      expect(find.text('Escolher da biblioteca'), findsOneWidget);
      final publish = tester.widget<FilledButton>(find.byKey(const Key('compose-publish')));
      expect(publish.onPressed, isNull, reason: 'sem livro não publica');
      await tester.tap(find.byKey(const Key('compose-add-quote')));
      await tester.pump();
      expect(find.byKey(const Key('compose-quote')), findsOneWidget);
      expect(find.byKey(const Key('compose-quote-note')), findsOneWidget);
    });

    testWidgets('thread: respostas em níveis, recolhidas no fundo, e responder envia parentId', (tester) async {
      tallScreen(tester);
      await tester.pumpWidget(host(const PostThreadScreen(postId: 'p1')));
      await settle(tester);

      expect(find.text('3 comentários'), findsOneWidget);
      expect(find.text('Concordo!'), findsOneWidget);
      expect(find.text('Mas e o retrato?'), findsOneWidget);
      // O terceiro nível começa recolhido.
      expect(find.text('Quem segura a caneta é ele.'), findsNothing);
      await tester.tap(find.text('Ver 1 resposta'));
      await tester.pump();
      expect(find.text('Quem segura a caneta é ele.'), findsOneWidget);

      await tester.tap(find.text('Responder').first);
      await tester.pump();
      expect(find.text('Respondendo a Caio'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('thread-input')), 'Boa!');
      await tester.pump();
      await tester.tap(find.byKey(const Key('thread-send')));
      await settle(tester);

      final sent = requests.lastWhere((r) => r.url.path == '/api/posts/p1/comments');
      expect(jsonDecode(sent.body), {'text': 'Boa!', 'parentId': 'c1'});
      expect(find.text('Boa!'), findsOneWidget);
      expect(find.text('4 comentários'), findsOneWidget);
    });

    testWidgets('perfil público reaproveita o Perfil e mostra lendo agora e os posts', (tester) async {
      tallScreen(tester);
      await tester.pumpWidget(host(const PublicProfileScreen(userId: 'u-Marina')));
      await settle(tester);

      // Mesmo cartão e mapa de dias do Perfil, só para ver.
      expect(find.byKey(const Key('profile-card')), findsOneWidget);
      expect(find.text('Marina'), findsWidgets);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.text('Lendo agora'), findsOneWidget);
      expect(find.text('Grande Sertão'), findsWidgets);
      expect(find.text('Publicações'), findsOneWidget);
      expect(find.textContaining('O problema nunca foi'), findsOneWidget);
    });
  });
}
