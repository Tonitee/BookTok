import 'dart:io';

import 'package:booktok/app/booktok_app.dart';
import 'package:booktok/core/app_settings.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/profile/data/sessions_repository.dart';
import 'package:booktok/features/profile/profile_controller.dart';
import 'package:booktok/features/profile/ui/profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('mostra a biblioteca vazia e a navegação', (tester) async {
    final dir = Directory.systemTemp.createTempSync('booktok_widget_');
    addTearDown(() => dir.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    late final AppSettings settings;
    late final LibraryController controller;
    late final ProfileController profile;
    await tester.runAsync(() async {
      settings = await AppSettings.load();
      controller = LibraryController(LibraryRepository(Directory('${dir.path}/library')));
      profile = ProfileController(
        repository: SessionsRepository(Directory('${dir.path}/profile')),
        settings: settings,
        library: controller,
      );
      await controller.load();
      await profile.load();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider.value(value: profile),
        ],
        child: const BookTokApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Começa na tela de início: a semana e o carrossel vazio.
    expect(find.byKey(const Key('week-goal-card')), findsOneWidget);
    expect(find.text('Os livros e quadrinhos que você ler esta semana aparecem aqui.'), findsOneWidget);
    expect(find.byTooltip('Catálogo'), findsOneWidget);
    expect(find.byTooltip('Perfil'), findsOneWidget);
    expect(find.byTooltip('Configurações'), findsNothing);

    await tester.tap(find.text('Abrir a biblioteca'));
    await tester.pumpAndSettle();
    expect(find.text('Sua biblioteca está vazia'), findsOneWidget);
    expect(find.byTooltip('Importar'), findsOneWidget);

    // Arrastar para o lado troca o filtro: Todos -> Livros -> Quadrinhos e volta.
    final body = find.text('Sua biblioteca está vazia');
    await tester.drag(body, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(controller.filter, LibraryFilter.books);
    await tester.drag(body, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(controller.filter, LibraryFilter.comics);
    await tester.drag(body, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(controller.filter, LibraryFilter.comics);
    await tester.drag(body, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(controller.filter, LibraryFilter.books);
    // Rolar a grade na vertical não troca o filtro.
    await tester.drag(body, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(controller.filter, LibraryFilter.books);

    // Configurações ficam no fim do perfil.
    await tester.tap(find.byTooltip('Perfil'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Endereço do backend'),
      300,
      scrollable: find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('CONFIGURAÇÕES'), findsOneWidget);
    expect(find.text('Quadrinhos da direita para a esquerda'), findsOneWidget);
  });
}
