import 'package:booktok/core/ui/cover_anchor.dart';
import 'package:booktok/features/reader/widgets/book_open_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(CoverAnchors.reset);

  Future<(GlobalKey<NavigatorState>, ValueNotifier<Offset?>)> setUp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    // Onde a capa do livro está na tela de origem (null = não está mais lá).
    final position = ValueNotifier<Offset?>(const Offset(20, 100));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: ValueListenableBuilder<Offset?>(
            valueListenable: position,
            builder: (_, p, _) => Stack(
              children: [
                if (p != null)
                  Positioned(
                    left: p.dx,
                    top: p.dy,
                    width: 120,
                    height: 180,
                    child: const CoverAnchor(itemId: 'livro', child: ColoredBox(key: Key('origem'), color: Colors.blue)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return (navigator, position);
  }

  void push(GlobalKey<NavigatorState> navigator) {
    navigator.currentState!.push(
      BookOpenRoute<void>(
        from: const Rect.fromLTWH(20, 100, 120, 180),
        itemId: 'livro',
        cover: const ColoredBox(key: Key('capa'), color: Colors.red),
        builder: (_) => const Scaffold(body: Center(child: Text('leitor'))),
      ),
    );
  }

  double opacityOf(WidgetTester tester, Finder f) =>
      tester.widget<Opacity>(find.ancestor(of: f, matching: find.byType(Opacity)).first).opacity;

  testWidgets('fechar volta para onde a capa está agora, não para onde estava', (tester) async {
    final (navigator, position) = await setUp(tester);
    push(navigator);
    await tester.pump();
    await tester.pump();
    // A capa de origem some enquanto o livro está aberto.
    expect(opacityOf(tester, find.byKey(const Key('origem'))), 0);
    await tester.pumpAndSettle();

    // Enquanto lia, a capa mudou de lugar (carrossel girou, grade reordenou).
    position.value = const Offset(250, 500);
    await tester.pump();

    navigator.currentState!.pop();
    await tester.pump();
    // Quase no fim da volta, a capa está chegando no lugar novo.
    await tester.pump(const Duration(milliseconds: 455));
    final rect = tester.getRect(find.byKey(const Key('capa')));
    expect((rect.center - const Rect.fromLTWH(250, 500, 120, 180).center).distance, lessThan(20));
    expect((rect.center - const Rect.fromLTWH(20, 100, 120, 180).center).distance, greaterThan(300));

    await tester.pumpAndSettle();
    expect(find.text('leitor'), findsNothing);
    // A capa original reaparece.
    expect(opacityOf(tester, find.byKey(const Key('origem'))), 1);
  });

  testWidgets('sem a capa na tela, o livro encolhe e some', (tester) async {
    final (navigator, position) = await setUp(tester);
    push(navigator);
    await tester.pumpAndSettle();

    position.value = null;
    await tester.pump();
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byKey(const Key('capa')), findsOneWidget);
    final fade = tester.widgetList<Opacity>(find.ancestor(of: find.byKey(const Key('capa')), matching: find.byType(Opacity)));
    expect(fade.any((o) => o.opacity < 0.3), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('leitor'), findsNothing);
  });
}
