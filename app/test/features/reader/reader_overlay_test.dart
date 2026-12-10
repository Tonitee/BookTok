import 'package:booktok/features/reader/widgets/reader_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget overlay({required bool visible, required VoidCallback onAction}) => MaterialApp(
    home: ReaderOverlay(
      visible: visible,
      title: 'Dom Casmurro',
      progress: const ReaderProgressRow(value: 2, count: 10, label: '3'),
      actions: [IconButton(tooltip: 'Sumário', icon: const Icon(Icons.toc), onPressed: onAction)],
      child: const ColoredBox(
        color: Colors.white,
        child: SizedBox.expand(key: Key('livro')),
      ),
    ),
  );

  testWidgets('o livro ocupa a tela toda e a ilha flutua por cima', (tester) async {
    var taps = 0;
    await tester.pumpWidget(overlay(visible: true, onAction: () => taps++));
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byKey(const Key('livro'))), tester.view.physicalSize / tester.view.devicePixelRatio);
    expect(find.text('Dom Casmurro'), findsOneWidget);
    expect(find.text('3/10'), findsOneWidget);
    final island = tester.getRect(find.byTooltip('Sumário'));
    expect(island.bottom, lessThan(tester.getSize(find.byKey(const Key('livro'))).height));

    await tester.tap(find.byTooltip('Sumário'));
    expect(taps, 1);
  });

  testWidgets('escondida, a ilha não recebe toques', (tester) async {
    var taps = 0;
    await tester.pumpWidget(overlay(visible: false, onAction: () => taps++));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sumário'), warnIfMissed: false);
    expect(taps, 0);
  });
}
