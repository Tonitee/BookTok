import 'dart:io';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/features/home/home_screen.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/profile/data/sessions_repository.dart';
import 'package:booktok/features/profile/domain/reading_stats.dart';
import 'package:booktok/features/profile/profile_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';
import '../profile/reading_stats_test.dart' show session;

void main() {
  test('semana começa no domingo', () {
    expect(weekStartOf(DateTime(2026, 12, 10, 19)), DateTime(2026, 12, 6)); // quinta
    expect(weekStartOf(DateTime(2026, 12, 6, 0, 5)), DateTime(2026, 12, 6)); // domingo
    expect(weekStartOf(DateTime(2026, 12, 12, 23)), DateTime(2026, 12, 6)); // sábado
    expect(weekStartOf(DateTime(2027, 1, 1)), DateTime(2026, 12, 27)); // virada de ano
  });

  test('itens da semana do mais recente para o mais antigo', () {
    final stats = ReadingStats([
      session('a', DateTime(2026, 12, 7, 10), const Duration(minutes: 40)),
      session('b', DateTime(2026, 12, 9, 10), const Duration(minutes: 5)),
      session('c', DateTime(2026, 12, 5, 10), const Duration(minutes: 5)), // semana passada
      session('a', DateTime(2026, 12, 8, 9), const Duration(minutes: 5)),
    ]);
    final items = stats.recentItems(DateTime(2026, 12, 6), DateTime(2026, 12, 13));
    expect(items.map((i) => i.itemId), ['b', 'a']);
    expect(items.last.time, const Duration(minutes: 45));
    expect(items.last.lastRead, DateTime(2026, 12, 8, 9, 5));
    expect(stats.daysOfWeek(DateTime(2026, 12, 6))[1], const Duration(minutes: 40));
  });

  testWidgets('mostra os dias da semana com a meta e o carrossel do mais recente', (tester) async {
    final dir = Directory.systemTemp.createTempSync('booktok_home_');
    addTearDown(() => dir.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final now = DateTime(2026, 12, 10, 19); // quinta-feira
    late final AppSettings settings;
    late final LibraryController library;
    late final ProfileController profile;
    await tester.runAsync(() async {
      settings = await AppSettings.load();
      library = LibraryController(LibraryRepository(Directory('${dir.path}/library')));
      await library.load();
      final src = Directory('${dir.path}/src')..createSync();
      await library.importPaths([
        for (final t in ['Dom Casmurro', 'Iracema', 'O Cortiço'])
          (path: writeEpub(src, '$t.epub', title: t).path, name: '$t.epub'),
      ]);
      String id(String title) => library.items.firstWhere((i) => i.title == title).id;
      profile = ProfileController(
        repository: SessionsRepository(Directory('${dir.path}/profile')),
        settings: settings,
        library: library,
        clock: () => now,
      );
      await profile.load();
      for (final s in [
        session(id('Dom Casmurro'), DateTime(2026, 12, 7, 20), const Duration(minutes: 25)), // segunda
        session(id('Iracema'), DateTime(2026, 12, 9, 21), const Duration(minutes: 20)), // quarta
        session(id('O Cortiço'), DateTime(2026, 12, 4, 21), const Duration(minutes: 30)), // semana passada
        session('removido', DateTime(2026, 12, 10, 8), const Duration(minutes: 2)),
        session(id('Dom Casmurro'), DateTime(2026, 12, 10, 18), const Duration(minutes: 5)), // hoje
      ]) {
        await profile.record(s);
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
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Dias em cima, carrossel embaixo.
    expect(
      tester.getTopLeft(find.byKey(const Key('week-goal-card'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('week-reads'))).dy),
    );

    double? ring(int day) => tester
        .widgetList<CircularProgressIndicator>(
          find.descendant(of: find.byKey(Key('week-day-$day')), matching: find.byType(CircularProgressIndicator)),
        )
        .firstOrNull
        ?.value;
    expect(ring(1), isNull); // segunda: meta cumprida, círculo cheio
    expect(ring(2), 0); // terça: nada
    expect(ring(3), isNull); // quarta: meta cumprida
    expect(ring(4), closeTo(7 / 20, 0.001)); // hoje: 7 de 20 min
    expect(ring(5), 0); // sexta: futuro

    Text detail() => tester.widget<Text>(find.byKey(const Key('week-day-detail')));
    expect(detail().data, 'Hoje: 7 min de 20 min · faltam 13 min');
    await tester.tap(find.byKey(const Key('week-day-3')));
    await tester.pump();
    expect(detail().data, 'Quarta: meta cumprida! 20 min de 20 min 🎉');
    await tester.tap(find.byKey(const Key('week-day-5'))); // dia futuro não seleciona
    await tester.pump();
    expect(detail().data, startsWith('Quarta'));

    // Carrossel: o mais recente primeiro; a semana passada e o item removido ficam de fora.
    String title() => tester.widget<Text>(find.byKey(const Key('week-reads-title'))).data!;
    String info() => tester.widget<Text>(find.byKey(const Key('week-reads-detail'))).data!;
    expect(title(), 'Dom Casmurro');
    expect(info(), '30 min esta semana · lido hoje');
    expect(find.text('O Cortiço'), findsNothing);

    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(title(), 'Iracema');
    expect(info(), '20 min esta semana · lido ontem');

    // Arrastar além do último não passa dele (só 2 itens na semana).
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(title(), 'Iracema');

    // Celular pequeno: tudo cabe sem rolagem e sem estourar.
    tester.view.physicalSize = const Size(900, 1600);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollable).evaluate().where((e) => (e.widget as Scrollable).axis == Axis.vertical), isEmpty);
  });
}
