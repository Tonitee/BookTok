import 'dart:math' as math;

import 'package:booktok/features/reader/widgets/page_bend.dart';
import 'package:booktok/features/reader/widgets/page_curl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('CurlGeometry', () {
    test('o ponto agarrado da borda vai parar embaixo do dedo', () {
      const grab = Offset(400, 600);
      for (final finger in [const Offset(300, 600), const Offset(50, 560), const Offset(-300, 620)]) {
        final geo = CurlGeometry(grab, finger, 400);
        final (pos, theta) = geo.map(grab);
        expect(pos.dx, closeTo(finger.dx, 0.5));
        expect(theta, math.pi);
      }
    });

    test('o que fica antes da dobra não se mexe; dedo no lugar = folha plana', () {
      final geo = CurlGeometry(const Offset(400, 600), const Offset(200, 600), 400);
      final (pos, theta) = geo.map(const Offset(20, 300));
      expect(pos, const Offset(20, 300));
      expect(theta, 0);
      expect(CurlGeometry(const Offset(400, 600), const Offset(400, 600), 400).isFlat, isTrue);
    });
  });

  group('PageBendGeometry', () {
    const size = Size(400, 800);

    test('progresso 0 = folha deitada, sem deformação', () {
      final mesh = PageBendGeometry(size: size, progress: 0, fingerY: 700, edgeLeads: true).mesh(8, 8);
      for (final (c, r) in [(0, 0), (4, 3), (8, 8)]) {
        final p = mesh.position(c, r);
        expect(p.dx, closeTo(400 * c / 8, 0.01));
        expect(p.dy, closeTo(800 * r / 8, 0.01));
      }
    });

    test('progresso 1 = folha virada, toda fora da tela à esquerda', () {
      final mesh = PageBendGeometry(size: size, progress: 1, fingerY: 700, edgeLeads: true).mesh(8, 8);
      for (var c = 1; c <= 8; c++) {
        expect(mesh.position(c, 4).dx, lessThan(0));
      }
    });

    test('a borda livre acompanha o ponto pedido; a folha inteira se curva', () {
      for (final x in [350.0, 200.0, 0.0, -250.0]) {
        final t = PageBendGeometry.progressForEdge(size: size, x: x, fingerY: 700, edgeLeads: true);
        final geo = PageBendGeometry(size: size, progress: t, fingerY: 700, edgeLeads: true);
        expect(geo.edgeX(t), closeTo(x, 1));
      }
      // No meio da virada, até o meio da página já saiu do plano.
      final geo = PageBendGeometry(size: size, progress: 0.4, fingerY: 700, edgeLeads: true);
      expect(geo.angle(0.4, 0.5), greaterThan(0.3));
      // Linhas longe do dedo atrasam (é o que inclina o texto).
      expect(geo.rowProgress(0), lessThan(geo.rowProgress(700)));
    });
  });

  group('PageCurl', () {
    late int page;
    late List<bool> turns;

    Widget host({bool rtl = false, bool vertical = false}) => MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => PageCurl(
          rightToLeft: rtl,
          verticalSwipe: vertical,
          canTurn: (forward) => forward ? page < 5 : page > 0,
          onTurn: (forward) {
            turns.add(forward);
            setState(() => page += forward ? 1 : -1);
          },
          child: ColoredBox(
            color: Colors.white,
            child: Center(child: Text('página $page')),
          ),
        ),
      ),
    );

    setUp(() {
      page = 2;
      turns = [];
    });

    testWidgets('arrastar até o fim vira; a folha some depois', (tester) async {
      await tester.pumpWidget(host());
      await tester.flingFrom(const Offset(760, 300), const Offset(-300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 3);
      expect(find.text('página 3'), findsOneWidget);
      expect(
        find.byType(CustomPaint).evaluate().where((e) => (e.widget as CustomPaint).painter is PageBendPainter),
        isEmpty,
      );
    });

    testWidgets('arrasto curto e solto devolve a folha e a página', (tester) async {
      await tester.pumpWidget(host());
      final gesture = await tester.startGesture(const Offset(700, 300));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(turns, [true, false]);
      expect(page, 2);
    });

    testWidgets('voltar: arrastar para a direita traz a página anterior', (tester) async {
      await tester.pumpWidget(host());
      await tester.flingFrom(const Offset(40, 300), const Offset(300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 1);
    });

    testWidgets('mangá: arrastar para a direita avança', (tester) async {
      await tester.pumpWidget(host(rtl: true));
      await tester.flingFrom(const Offset(40, 300), const Offset(300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 3);
    });

    testWidgets('arrastar a partir do centro também vira a página', (tester) async {
      await tester.pumpWidget(host());
      await tester.flingFrom(const Offset(400, 300), const Offset(-300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 3);
      await tester.flingFrom(const Offset(400, 300), const Offset(300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 2);
    });

    testWidgets('swipe vertical vira só quando ligado: para cima avança, para baixo volta', (tester) async {
      await tester.pumpWidget(host());
      await tester.flingFrom(const Offset(400, 400), const Offset(0, -250), 1500);
      await tester.pumpAndSettle();
      expect(page, 2);

      await tester.pumpWidget(host(vertical: true));
      await tester.flingFrom(const Offset(400, 400), const Offset(0, -250), 1500);
      await tester.pumpAndSettle();
      expect(page, 3);
      await tester.flingFrom(const Offset(400, 200), const Offset(0, 250), 1500);
      await tester.pumpAndSettle();
      expect(page, 2);
      // Um toque leve não vira.
      await tester.dragFrom(const Offset(400, 300), const Offset(0, -20));
      await tester.pumpAndSettle();
      expect(page, 2);
    });

    testWidgets('turn() anima e não passa do fim', (tester) async {
      page = 5;
      await tester.pumpWidget(host());
      final state = tester.state<PageCurlState>(find.byType(PageCurl));
      state.turn(true);
      await tester.pumpAndSettle();
      expect(page, 5);
      state.turn(false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(state.isTurning, isTrue);
      await tester.pumpAndSettle();
      expect(page, 4);
      expect(state.isTurning, isFalse);
    });
  });
}
