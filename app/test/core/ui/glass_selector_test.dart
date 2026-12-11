import 'package:booktok/core/ui/glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<List<String>> pump(WidgetTester tester) async {
    final changes = <String>[];
    var selected = 'todos';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 330,
              child: StatefulBuilder(
                builder: (context, setState) => GlassSegmentedSelector<String>(
                  segments: const [
                    GlassSegment(value: 'todos', label: 'Todos'),
                    GlassSegment(value: 'livros', label: 'Livros'),
                    GlassSegment(value: 'hqs', label: 'Quadrinhos'),
                  ],
                  selected: selected,
                  onChanged: (v) => setState(() {
                    selected = v;
                    changes.add(v);
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return changes;
  }

  testWidgets('tocar numa opção seleciona', (tester) async {
    final changes = await pump(tester);
    await tester.tap(find.text('Quadrinhos'));
    await tester.pumpAndSettle();
    expect(changes, ['hqs']);
    await tester.tap(find.text('Todos'));
    await tester.pumpAndSettle();
    expect(changes, ['hqs', 'todos']);
  });

  testWidgets('arrastar a lente encaixa na opção mais perto', (tester) async {
    final changes = await pump(tester);
    // Cada opção tem ~107 px: arrastar 130 px a partir de "Todos" cai em "Livros".
    await tester.drag(find.text('Todos'), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(changes, ['livros']);
    // Arrastar além do fim prende na última opção.
    await tester.drag(find.text('Livros'), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(changes, ['livros', 'hqs']);
  });
}
