import 'dart:io';

import 'package:booktok/app/booktok_app.dart';
import 'package:booktok/core/app_settings.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/profile/data/sessions_repository.dart';
import 'package:booktok/features/profile/profile_controller.dart';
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
    expect(find.text('Lidos nesta semana'), findsOneWidget);
    expect(find.byTooltip('Catálogo'), findsOneWidget);
    expect(find.byTooltip('Perfil'), findsOneWidget);

    await tester.tap(find.text('Abrir a biblioteca'));
    await tester.pumpAndSettle();
    expect(find.text('Sua biblioteca está vazia'), findsOneWidget);
    expect(find.text('Importar'), findsOneWidget);
  });
}
