import 'package:booktok/features/reader/widgets/book_open_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a capa cresce de onde estava, abre e revela o leitor; fechar volta', (tester) async {
    tester.view.physicalSize = const Size(412, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: Text('biblioteca')),
      ),
    );

    const from = Rect.fromLTWH(20, 100, 120, 180);
    navigator.currentState!.push(
      BookOpenRoute<void>(
        from: from,
        cover: const ColoredBox(key: Key('capa'), color: Colors.red),
        builder: (_) => const Scaffold(body: Center(child: Text('leitor'))),
      ),
    );
    await tester.pump();
    await tester.pump(); // o primeiro quadro da rota nova é fora da tela
    // Começa exatamente sobre a capa de origem.
    expect(tester.getRect(find.byKey(const Key('capa'))), from);

    // No meio: maior que a origem e começando a girar.
    await tester.pump(const Duration(milliseconds: 250));
    final mid = tester.getRect(find.byKey(const Key('capa')));
    expect(mid.width, greaterThan(from.width));

    // No fim, só o leitor em tela cheia.
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('capa')), findsNothing);
    expect(find.text('leitor'), findsOneWidget);
    expect(tester.getRect(find.byType(Scaffold).last), const Rect.fromLTWH(0, 0, 412, 880));

    // Fechar: a capa reaparece e volta para a origem.
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('capa')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('leitor'), findsNothing);
    expect(find.text('biblioteca'), findsOneWidget);
  });
}
