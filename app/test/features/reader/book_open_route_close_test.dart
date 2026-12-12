import 'package:booktok/core/ui/cover_anchor.dart';
import 'package:booktok/features/reader/widgets/book_open_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(CoverAnchors.reset);

  testWidgets('o livro fechado sai da tela mesmo se a animação de fechar parar no meio', (tester) async {
    final ticking = ValueNotifier(true);
    await tester.pumpWidget(
      ValueListenableBuilder<bool>(
        valueListenable: ticking,
        builder: (_, on, child) => TickerMode(enabled: on, child: child!),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 100,
                height: 150,
                child: CoverAnchor(
                  itemId: 'a',
                  child: Container(key: const Key('origin'), color: Colors.blue),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(
      BookOpenRoute<void>(
        builder: (_) => const ColoredBox(color: Colors.white, child: SizedBox.expand()),
        itemId: 'a',
        from: tester.getRect(find.byKey(const Key('origin'))),
        cover: Container(key: const Key('flying-cover'), color: Colors.red),
      ),
    );
    await tester.pumpAndSettle();
    expect(CoverAnchors.flying.value, {'a'});

    // Fecha e a animação para quase no fim (ticker parado).
    nav.pop();
    await tester.pump(const Duration(milliseconds: 440));
    ticking.value = false;
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(BookOpenTransition), findsOneWidget);

    // Passado o tempo de fechar com folga, a rota sai e a capa original volta.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(BookOpenTransition), findsNothing);
    expect(find.byKey(const Key('flying-cover')), findsNothing);
    expect(CoverAnchors.flying.value, isEmpty);
    expect(nav.canPop(), isFalse);
    ticking.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(BookOpenTransition), findsNothing);
  });
}
