import 'package:booktok/features/reader/widgets/reader_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget overlay({required bool visible, VoidCallback? onAction, ValueChanged<int>? onSeek, bool rtl = false}) =>
      MaterialApp(
        home: ReaderOverlay(
          visible: visible,
          title: 'Dom Casmurro',
          progress: ReaderPageLine(value: 2, count: 10, rightToLeft: rtl, onSeek: onSeek ?? (_) {}),
          actions: [IconButton(tooltip: 'Sumário', icon: const Icon(Icons.toc), onPressed: onAction ?? () {})],
          child: const ColoredBox(
            color: Colors.white,
            child: SizedBox.expand(key: Key('livro')),
          ),
        ),
      );

  testWidgets('o livro ocupa a tela toda e a ilha é uma linha só por cima dele', (tester) async {
    var taps = 0;
    await tester.pumpWidget(overlay(visible: true, onAction: () => taps++));
    await tester.pumpAndSettle();

    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(tester.getSize(find.byKey(const Key('livro'))), screen);
    // Tudo embaixo: voltar, página e atalhos na mesma linha; nada no topo.
    expect(find.text('Dom Casmurro'), findsNothing);
    expect(tester.getCenter(find.byTooltip('Voltar')).dy, greaterThan(screen.height / 2));
    expect(find.text('3/10'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsWidgets);
    // Página e atalho na mesma linha.
    expect(
      tester.getCenter(find.text('3/10')).dy,
      moreOrLessEquals(tester.getCenter(find.byTooltip('Sumário')).dy, epsilon: 1),
    );
    expect(
      tester.getCenter(find.byTooltip('Voltar')).dy,
      moreOrLessEquals(tester.getCenter(find.byTooltip('Sumário')).dy, epsilon: 1),
    );

    await tester.tap(find.byTooltip('Sumário'));
    expect(taps, 1);
  });

  testWidgets('tocar ou arrastar na linha troca de página', (tester) async {
    final seeks = <int>[];
    await tester.pumpWidget(overlay(visible: true, onSeek: seeks.add));
    await tester.pumpAndSettle();
    final line = tester.getRect(
      find.descendant(of: find.byType(ReaderPageLine), matching: find.byType(GestureDetector)),
    );

    await tester.tapAt(line.centerRight - const Offset(1, 0));
    await tester.pump();
    expect(seeks, [9]);

    final drag = await tester.startGesture(line.centerLeft + const Offset(40, 0));
    await drag.moveTo(line.centerLeft + const Offset(1, 0));
    await tester.pump();
    expect(find.text('1/10'), findsOneWidget, reason: 'mostra a prévia enquanto arrasta');
    await drag.up();
    await tester.pump();
    expect(seeks, [9, 0]);
  });

  testWidgets('da direita para a esquerda, o fim da linha fica à esquerda', (tester) async {
    final seeks = <int>[];
    await tester.pumpWidget(overlay(visible: true, onSeek: seeks.add, rtl: true));
    await tester.pumpAndSettle();
    final line = tester.getRect(
      find.descendant(of: find.byType(ReaderPageLine), matching: find.byType(GestureDetector)),
    );
    await tester.tapAt(line.centerLeft + const Offset(1, 0));
    await tester.pump();
    expect(seeks, [9]);
  });

  testWidgets('escondida, a ilha não recebe toques', (tester) async {
    var taps = 0;
    await tester.pumpWidget(overlay(visible: false, onAction: () => taps++));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sumário'), warnIfMissed: false);
    expect(taps, 0);
  });
}
