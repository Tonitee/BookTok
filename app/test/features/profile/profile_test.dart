import 'dart:io';

import 'package:booktok/app/booktok_app.dart';
import 'package:booktok/core/app_settings.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/domain/book_format.dart';
import 'package:booktok/features/library/domain/library_item.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/library/ui/item_details_sheet.dart';
import 'package:booktok/features/profile/data/reading_reminders.dart';
import 'package:booktok/features/profile/data/sessions_repository.dart';
import 'package:booktok/features/profile/domain/reading_session.dart';
import 'package:booktok/features/profile/profile_controller.dart';
import 'package:booktok/features/profile/ui/profile_screen.dart';
import 'package:booktok/features/profile/ui/reading_heatmap.dart';
import 'package:booktok/features/profile/ui/reading_time_tracker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';
import 'reading_stats_test.dart' show session;

class FakeReminders implements ReadingReminders {
  final scheduled = <({int hour, int minute, bool skipToday})>[];
  int cancels = 0;
  bool grant = true;

  @override
  bool get supported => true;
  @override
  Future<bool> requestPermission() async => grant;
  @override
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required bool skipToday,
    required String body,
  }) async => scheduled.add((hour: hour, minute: minute, skipToday: skipToday));
  @override
  Future<void> cancel() async => cancels++;
  @override
  Future<void> showNow(String body) async {}
}

void main() {
  late Directory dir;
  late AppSettings settings;
  late LibraryController library;
  late FakeReminders reminders;
  var now = DateTime(2026, 12, 10, 19);

  ProfileController controller() => ProfileController(
    repository: SessionsRepository(Directory('${dir.path}/profile')),
    settings: settings,
    library: library,
    reminders: reminders,
    clock: () => now,
  );

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('booktok_profile_');
    addTearDown(() => dir.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    settings = await AppSettings.load();
    library = LibraryController(LibraryRepository(Directory('${dir.path}/library')));
    reminders = FakeReminders();
    now = DateTime(2026, 12, 10, 19);
  });

  test('meta diária, conquistas novas e lembrete pulando o dia da meta', () async {
    final profile = controller();
    await profile.load();
    expect(profile.today, Duration.zero);
    expect(profile.goalMetToday, isFalse);

    await profile.setRemindersEnabled(true);
    expect(reminders.scheduled.last, (hour: 20, minute: 0, skipToday: false));

    await profile.record(session('a', DateTime(2026, 12, 10, 18), const Duration(minutes: 12)));
    expect(profile.goalProgress, closeTo(0.6, 0.001));
    expect((await profile.takeNewAchievements()).map((a) => a.id), ['first_session']);
    expect(await profile.takeNewAchievements(), isEmpty);

    // Tempo cumprido, mas a meta de páginas ainda não.
    await profile.record(session('a', DateTime(2026, 12, 10, 18, 30), const Duration(minutes: 10)));
    expect(profile.goalMetToday, isFalse);
    expect(profile.streak, 0);

    await profile.record(session('a', DateTime(2026, 12, 10, 18, 45), const Duration(minutes: 2)).copyWith(pages: 20));
    expect(profile.pagesToday, 20);
    expect(profile.goalMetToday, isTrue);
    expect(profile.streak, 1);
    expect(reminders.scheduled.last.skipToday, isTrue);
    expect((await profile.takeNewAchievements()).map((a) => a.id), ['goal_1']);

    await profile.setReminderTime(7, 30);
    expect(reminders.scheduled.last, (hour: 7, minute: 30, skipToday: true));

    final cancelsBefore = reminders.cancels;
    await profile.setRemindersEnabled(false);
    expect(reminders.cancels, cancelsBefore + 1);

    reminders.grant = false;
    expect(await profile.setRemindersEnabled(true), isFalse);
    expect(settings.remindersEnabled, isFalse);
  });

  testWidgets('o rastreador conta o tempo, ignora inatividade e segundo plano', (tester) async {
    final sessions = <ReadingSession>[];
    final item = LibraryItem(
      id: 'x',
      title: 'Dom Casmurro',
      format: BookFormat.epub,
      fileName: 'x.epub',
      originalName: 'x.epub',
      sizeBytes: 1,
      addedAt: DateTime(2026),
    );
    var t = DateTime(2026, 12, 10, 20);
    final show = ValueNotifier(true);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: show,
          builder: (_, visible, _) => visible
              ? ReadingTimeTracker(
                  item: item,
                  clock: () => t,
                  onSession: sessions.add,
                  child: const SizedBox.expand(child: Text('lendo')),
                )
              : const SizedBox(),
        ),
      ),
    );

    // 2 minutos lendo, tocando na tela: salva a cada minuto.
    for (var i = 0; i < 8; i++) {
      t = t.add(const Duration(seconds: 15));
      await tester.tap(find.text('lendo'));
      await tester.pump(const Duration(seconds: 15));
    }
    expect(sessions, isNotEmpty);
    expect(sessions.first.title, 'Dom Casmurro');

    // App vai para segundo plano por 10 minutos: não conta.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t = t.add(const Duration(minutes: 10));
    await tester.pump(const Duration(seconds: 15));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    // Esquece o aparelho aberto por 30 minutos: conta só a tolerância (5 min).
    t = t.add(const Duration(minutes: 30));
    await tester.pump(const Duration(seconds: 15));

    // Volta, lê mais 1 minuto com o teclado e fecha o leitor.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    t = t.add(const Duration(minutes: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    show.value = false;
    await tester.pump();

    final total = sessions.fold(Duration.zero, (a, s) => a + s.duration);
    expect(total, const Duration(minutes: 2 + 5 + 1));
    for (final s in sessions) {
      expect(s.itemId, 'x');
    }
  });

  testWidgets('o rastreador conta as páginas novas mostradas pelo leitor', (tester) async {
    final sessions = <ReadingSession>[];
    final item = LibraryItem(
      id: 'x',
      title: 'Dom Casmurro',
      format: BookFormat.pdf,
      fileName: 'x.pdf',
      originalName: 'x.pdf',
      sizeBytes: 1,
      addedAt: DateTime(2026),
    );
    var t = DateTime(2026, 12, 10, 20);
    late BuildContext readerContext;
    final show = ValueNotifier(true);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: show,
          builder: (_, visible, _) => visible
              ? ReadingTimeTracker(
                  item: item,
                  clock: () => t,
                  onSession: sessions.add,
                  child: Builder(builder: (context) {
                    readerContext = context;
                    return const SizedBox.expand();
                  }),
                )
              : const SizedBox(),
        ),
      ),
    );
    // Avança 5, 6, 7, volta para 6 (já vista) e vai para 8.
    for (final page in [5, 6, 7, 6, 8]) {
      t = t.add(const Duration(seconds: 20));
      ReaderPageNotification(page).dispatch(readerContext);
    }
    show.value = false;
    await tester.pump();
    expect(sessions.fold(0, (a, s) => a + s.pages), 4);
  });

  testWidgets('perfil: cartão com nome, foto, resumo, último livro e mapa de dias lidos', (tester) async {
    late final ProfileController profile;
    late final String bookId;
    await tester.runAsync(() async {
      await library.load();
      await library.importPaths([(path: writeEpub(dir, 'dom.epub').path, name: 'dom.epub')]);
      bookId = library.items.single.id;
      profile = controller();
      await profile.load();
      await settings.setDailyGoalMinutes(20);
      await settings.setDailyGoalPages(0);
      await profile.record(session(bookId, DateTime(2026, 12, 10, 8), const Duration(minutes: 25)));
      await profile.record(session(bookId, DateTime(2026, 12, 9, 8), const Duration(minutes: 8)));
      await profile.record(session('apagado', DateTime(2026, 11, 2, 8), const Duration(minutes: 40)));
    });
    expect(profile.lastRead?.item.id, bookId);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: profile),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-card')), findsOneWidget);
    expect(find.text('Seu nome'), findsOneWidget);
    expect(find.text('Lendo desde novembro de 2026'), findsOneWidget);
    expect(find.text('25/20'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('profile-streak')), matching: find.text('1')), findsOneWidget);
    expect(find.text('Dom Casmurro'), findsWidgets);
    expect(find.textContaining('hoje às 08:25'), findsOneWidget);

    // Nome: abre o diálogo, salva e mostra as iniciais no lugar da foto.
    await tester.tap(find.byKey(const Key('profile-name')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Antonio Silva');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Antonio Silva'), findsOneWidget);
    expect(find.text('AS'), findsOneWidget);
    expect(settings.profileName, 'Antonio Silva');

    // Mapa: 3 dias lidos, 2 com a meta; tocar no dia mostra o resumo.
    expect(find.text('3 dias no último ano'), findsOneWidget);
    expect(find.text('2 com a meta batida'), findsOneWidget);
    final map = tester.getRect(find.byKey(const Key('reading-heatmap')));
    // Hoje (quinta) é a última coluna; linha 4 (dom = 0).
    const step = ReadingHeatmap.cell + ReadingHeatmap.gap;
    await tester.tapAt(Offset(map.right - ReadingHeatmap.cell / 2, map.top + 16 + 4 * step + ReadingHeatmap.cell / 2));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('heatmap-detail'))).data,
      'Qui., 10 de dezembro · 25 min · meta batida',
    );
  });

  testWidgets('detalhes do livro na biblioteca mostram o tempo de leitura gravado', (tester) async {
    late final ProfileController profile;
    await tester.runAsync(() async {
      profile = controller();
      await library.load();
      await profile.load();
      await profile.record(session('a', DateTime(2026, 12, 9, 8), const Duration(minutes: 50)).copyWith(pages: 12));
      await profile.record(session('a', DateTime(2026, 12, 10, 8), const Duration(minutes: 25)).copyWith(pages: 8));
      await profile.record(session('b', DateTime(2026, 12, 10, 9), const Duration(minutes: 5)));
    });
    LibraryItem item(String id) => LibraryItem(
      id: id,
      title: 'Livro $id',
      format: BookFormat.epub,
      fileName: '$id.epub',
      originalName: '$id.epub',
      sizeBytes: 1,
      addedAt: DateTime(2026),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: profile),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(onPressed: () => showItemDetails(context, item('a')), child: const Text('a')),
                  TextButton(onPressed: () => showItemDetails(context, item('c')), child: const Text('c')),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('a'));
    await tester.pumpAndSettle();
    expect(find.text('1 h 15 min de leitura · 20 páginas'), findsOneWidget);

    Navigator.of(tester.element(find.byKey(const Key('item-reading-time')))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('c'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhum tempo de leitura ainda'), findsOneWidget);
  });

  testWidgets('tela inicial mostra a meta e o perfil mostra as leituras', (tester) async {
    // Criado fora da zona falsa do teste: a fila de gravação do repositório
    // precisa de microtasks reais.
    late final ProfileController profile;
    await tester.runAsync(() async {
      profile = controller();
      await library.load();
      await profile.load();
      await profile.record(session('a', DateTime(2026, 12, 10, 8), const Duration(minutes: 25)));
      await profile.record(session('b', DateTime(2026, 12, 9, 8), const Duration(minutes: 8)));
    });

    // Tela de celular.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: profile),
        ],
        child: const BookTokApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('week-goal-card')), findsOneWidget);
    expect(find.text('25/20 min', findRichText: true), findsOneWidget);

    await tester.tap(find.byTooltip('Perfil'));
    await tester.pumpAndSettle();
    expect(find.text('Perfil'), findsWidgets);
    expect(find.text('Hoje'), findsWidgets);
    expect(find.text('Livro a'), findsOneWidget);
    expect(find.text('25 min'), findsWidgets);

    await tester.tap(find.text('Mês'));
    await tester.pumpAndSettle();
    expect(find.text('Dezembro de 2026'), findsOneWidget);
    expect(find.text('Livro b'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('period-total'))).data, '33 min');

    await tester.tap(find.text('Ano'));
    await tester.pumpAndSettle();
    expect(find.text('2026'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Conquistas'),
      300,
      scrollable: find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('Primeira página'), findsOneWidget);
  });
}
