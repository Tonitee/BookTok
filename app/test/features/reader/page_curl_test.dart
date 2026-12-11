import 'dart:math' as math;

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

  group('PageCurl', () {
    late int page;
    late List<bool> turns;

    Widget host({bool rtl = false}) => MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => PageCurl(
          rightToLeft: rtl,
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
      await tester.fling(find.byType(PageCurl), const Offset(-300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 3);
      expect(find.text('página 3'), findsOneWidget);
      expect(
        find.byType(CustomPaint).evaluate().where((e) => (e.widget as CustomPaint).painter is CurlPainter),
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
      await tester.fling(find.byType(PageCurl), const Offset(300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 1);
    });

    testWidgets('mangá: arrastar para a direita avança', (tester) async {
      await tester.pumpWidget(host(rtl: true));
      await tester.fling(find.byType(PageCurl), const Offset(300, 0), 1500);
      await tester.pumpAndSettle();
      expect(page, 3);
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
