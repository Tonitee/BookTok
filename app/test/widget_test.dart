import 'dart:io';

import 'package:booktok/app/booktok_app.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('mostra a biblioteca vazia e a navegação', (tester) async {
    final dir = Directory.systemTemp.createTempSync('booktok_widget_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final controller = LibraryController(LibraryRepository(dir));
    await tester.runAsync(controller.load);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: controller, child: const BookTokApp()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sua biblioteca está vazia'), findsOneWidget);
    expect(find.text('Importar'), findsOneWidget);
    expect(find.text('Catálogo'), findsOneWidget);
  });
}
