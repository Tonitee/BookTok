import 'dart:io';

import 'package:booktok/core/app_icon.dart';
import 'package:booktok/features/settings/app_icon_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('cada ícone tem prévia em assets e o A é o padrão da loja', () {
    expect(AppIconService.options.first.key, 'a');
    for (final option in AppIconService.options) {
      expect(File(option.preview).existsSync(), isTrue, reason: option.preview);
    }
  });

  testWidgets('mostra as quatro opções com o A marcado', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppIconPicker())));
    await tester.pump();
    expect(find.text('Ícone do app'), findsOneWidget);
    for (final option in AppIconService.options) {
      expect(find.text(option.name), findsOneWidget);
    }
    final selected = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.selected == true)
        .map((s) => s.properties.label)
        .toList();
    expect(selected, ['Ícone Balão']);
  });
}
