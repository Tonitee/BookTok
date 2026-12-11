import 'dart:io';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/ui/cover_anchor.dart';
import 'package:booktok/features/home/home_screen.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/profile/data/sessions_repository.dart';
import 'package:booktok/features/profile/profile_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';
import '../profile/reading_stats_test.dart' show session;

void main() {
  testWidgets('a capa reta do centro é sempre a do título, mesmo depois de parar no meio', (tester) async {
    final ticking = ValueNotifier(true);
    final dir = Directory.systemTemp.createTempSync('booktok_home_');
    addTearDown(() => dir.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 12, 10, 19);
    late final AppSettings settings;
    late final LibraryController library;
    late final ProfileController profile;
    late String Function(String) id;
    await tester.runAsync(() async {
      settings = await AppSettings.load();
      library = LibraryController(LibraryRepository(Directory('${dir.path}/library')));
      await library.load();
      final src = Directory('${dir.path}/src')..createSync();
      await library.importPaths([
        for (final t in ['A', 'B', 'C', 'D']) (path: writeEpub(src, '$t.epub', title: t).path, name: '$t.epub'),
      ]);
      id = (title) => library.items.firstWhere((i) => i.title == title).id;
      profile = ProfileController(
        repository: SessionsRepository(Directory('${dir.path}/profile')),
        settings: settings,
        library: library,
        clock: () => now,
      );
      await profile.load();
      for (final (t, h) in [('D', 9), ('C', 10), ('B', 11), ('A', 12)]) {
        await profile.record(session(id(t), DateTime(2026, 12, 9, h), const Duration(minutes: 5)));
      }
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider<ProfileController?>.value(value: profile),
        ],
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: ticking,
            builder: (_, on, _) => TickerMode(enabled: on, child: const HomeScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    String title() => tester.widget<Text>(find.byKey(const Key('week-reads-title'))).data!;
    /// A capa reta (sem giro) e o título mostrado precisam ser a mesma.
    String flat() {
      final flats = [
        for (final e in find.byType(CoverAnchor).evaluate())
          if (e.findAncestorWidgetOfExactType<Transform>()!.transform.entry(0, 2).abs() < 0.01)
            library.items.firstWhere((i) => i.id == (e.widget as CoverAnchor).itemId).title,
      ];
      return flats.join(',');
    }

    expect((flat(), title()), ('A', 'A'));

    // Parado entre duas capas (como quando a animação é pausada com a aba
    // escondida): ao voltar a aba, encaixa na capa mais perto.
    final position = tester.state<ScrollableState>(find.byType(Scrollable).last).position;
    position.jumpTo(position.viewportDimension * 0.5 * 2.35);
    await tester.pump();
    expect(flat(), isEmpty);
    expect(title(), 'C');
    ticking.value = false;
    await tester.pump();
    ticking.value = true;
    await tester.pumpAndSettle();
    expect((flat(), title()), ('C', 'C'));

    // Lido agora, C vai para o começo e continua sendo a capa reta do centro.
    await tester.runAsync(() async {
      await profile.record(session(id('C'), DateTime(2026, 12, 10, 18), const Duration(minutes: 5)));
    });
    await tester.pumpAndSettle();
    expect((flat(), title()), ('C', 'C'));

    // Parado no meio sem mudança de aba: a próxima atualização da tela encaixa.
    position.jumpTo(position.viewportDimension * 0.5 * 0.7);
    await tester.pump();
    expect(title(), 'A');
    await tester.runAsync(() async {
      await profile.record(session(id('B'), DateTime(2026, 12, 9, 11, 30), const Duration(minutes: 1)));
    });
    await tester.pumpAndSettle();
    expect(flat(), title());
  });
}
