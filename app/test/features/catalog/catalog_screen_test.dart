import 'dart:convert';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/backend_client.dart';
import 'package:booktok/features/catalog/ui/catalog_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final requests = <Uri>[];

  http.Response json(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});

  final mock = MockClient((request) async {
    requests.add(request.url);
    if (request.url.path == '/api/catalog/search') {
      final comic = request.url.queryParameters['kind'] == 'comic';
      return json({
        'items': [
          {
            'id': comic ? 'cv:volume:1' : 'ol:OL1W',
            'source': comic ? 'Comic Vine' : 'Open Library',
            'kind': comic ? 'comic' : 'book',
            'title': comic ? 'Watchmen' : 'Dom Casmurro',
            'authors': comic ? <String>[] : ['Machado de Assis'],
            'publisher': comic ? 'DC Comics' : null,
            'year': comic ? 1986 : 1899,
          },
        ],
        'sources': [
          {'source': 'Open Library', 'ok': true},
          {'source': 'Comic Vine', 'ok': false, 'message': 'Comic Vine precisa de uma chave de API gratuita.'},
        ],
      });
    }
    if (Uri.decodeComponent(request.url.path) == '/api/catalog/items/ol:OL1W') {
      return json({
        'id': 'ol:OL1W',
        'source': 'Open Library',
        'kind': 'book',
        'title': 'Dom Casmurro',
        'authors': ['Machado de Assis'],
        'description': 'Bentinho e Capitu.',
        'categories': ['Ficção brasileira'],
      });
    }
    return http.Response('{}', 404);
  });

  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          Provider(create: (_) => BackendClient(settings, httpClient: mock)),
        ],
        child: const MaterialApp(home: CatalogScreen()),
      ),
    );
  }

  testWidgets('busca, mostra aviso de fonte e abre detalhes', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'dom casmurro');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(requests.last.queryParameters['q'], 'dom casmurro');
    expect(requests.last.queryParameters['kind'], 'book');
    expect(find.text('Dom Casmurro'), findsWidgets);
    expect(find.text('Machado de Assis · 1899'), findsOneWidget);
    expect(find.textContaining('chave de API'), findsOneWidget);

    await tester.tap(find.text('Dom Casmurro').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Bentinho e Capitu.'), findsOneWidget);
    expect(find.textContaining('Ficção brasileira'), findsOneWidget);
  });

  testWidgets('trocar para quadrinhos refaz a busca', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'watchmen');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quadrinhos'));
    await tester.pumpAndSettle();

    expect(requests.last.queryParameters['kind'], 'comic');
    expect(find.text('Watchmen'), findsWidgets);
    expect(find.text('DC Comics · 1986'), findsOneWidget);
  });
}
