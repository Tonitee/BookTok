import 'package:flutter/foundation.dart';

import '../../core/app_settings.dart';
import '../library/domain/book_format.dart';
import '../library/library_controller.dart';
import 'data/reading_reminders.dart';
import 'data/sessions_repository.dart';
import 'domain/achievements.dart';
import 'domain/reading_session.dart';
import 'domain/reading_stats.dart';

typedef Clock = DateTime Function();

/// Estado do perfil: sessões de leitura, meta diária, conquistas e
/// lembretes.
class ProfileController extends ChangeNotifier {
  ProfileController({
    required this.repository,
    required this.settings,
    required this.library,
    this.reminders = const NoopReadingReminders(),
    Clock? clock,
  }) : clock = clock ?? DateTime.now {
    library.addListener(notifyListeners);
  }

  final SessionsRepository repository;
  final AppSettings settings;
  final LibraryController library;
  final ReadingReminders reminders;
  final Clock clock;

  ReadingStats _stats = ReadingStats.empty;
  bool _loading = true;

  bool get loading => _loading;
  ReadingStats get stats => _stats;

  Duration get dailyGoal => Duration(minutes: settings.dailyGoalMinutes);
  Duration get today => _stats.onDay(clock());
  bool get goalMetToday => dailyGoal > Duration.zero && today >= dailyGoal;

  /// Progresso da meta de hoje, de 0 a 1.
  double get goalProgress =>
      dailyGoal <= Duration.zero ? 0 : (today.inSeconds / dailyGoal.inSeconds).clamp(0, 1).toDouble();

  int get streak => _stats.currentStreak(clock());

  /// Domingo da semana atual.
  DateTime get weekStart => weekStartOf(clock());

  /// Itens lidos nesta semana, do mais recente para o mais antigo.
  List<ItemReadingTime> get readThisWeek {
    final start = weekStart;
    return _stats.recentItems(start, DateTime(start.year, start.month, start.day + 7));
  }

  /// Progresso da meta (0 a 1) num dia. Sem meta, qualquer leitura conta como dia cumprido.
  double goalProgressOn(DateTime day) {
    final read = _stats.onDay(day);
    if (dailyGoal <= Duration.zero) return read >= ReadingStats.streakMinimum ? 1 : 0;
    return (read.inSeconds / dailyGoal.inSeconds).clamp(0, 1).toDouble();
  }

  int finishedCount(ContentKind kind) =>
      library.items.where((i) => i.kind == kind && (i.progress?.finished ?? false)).length;

  List<AchievementStatus> get achievementStatuses => evaluateAchievements(
    AchievementContext(
      stats: _stats,
      dailyGoal: dailyGoal,
      finishedBooks: finishedCount(ContentKind.book),
      finishedComics: finishedCount(ContentKind.comic),
    ),
  );

  Future<void> load() async {
    _stats = ReadingStats(await repository.loadAll());
    _loading = false;
    notifyListeners();
    await syncReminders();
  }

  /// Registra um trecho de leitura vindo do leitor.
  Future<void> record(ReadingSession session) async {
    final wasMet = goalMetToday;
    _stats = ReadingStats(await repository.add(session));
    notifyListeners();
    if (!wasMet && goalMetToday) await syncReminders();
  }

  /// Conquistas desbloqueadas que ainda não foram anunciadas. Marca como
  /// anunciadas.
  Future<List<Achievement>> takeNewAchievements() async {
    final seen = settings.seenAchievements;
    final fresh = [
      for (final s in achievementStatuses)
        if (s.unlocked && !seen.contains(s.achievement.id)) s.achievement,
    ];
    if (fresh.isNotEmpty) {
      await settings.setSeenAchievements({...seen, ...fresh.map((a) => a.id)});
    }
    return fresh;
  }

  Future<void> setDailyGoal(int minutes) async {
    await settings.setDailyGoalMinutes(minutes);
    notifyListeners();
    await syncReminders();
  }

  /// Liga ou desliga os lembretes. Ao ligar, pede permissão; devolve `false`
  /// se ela foi negada.
  Future<bool> setRemindersEnabled(bool value) async {
    if (value && !await reminders.requestPermission()) return false;
    await settings.setRemindersEnabled(value);
    await syncReminders();
    notifyListeners();
    return true;
  }

  Future<void> setReminderTime(int hour, int minute) async {
    await settings.setReminderMinutes(hour * 60 + minute);
    await syncReminders();
    notifyListeners();
  }

  Future<void> setReminderSkipIfGoalMet(bool value) async {
    await settings.setReminderSkipIfGoalMet(value);
    await syncReminders();
    notifyListeners();
  }

  String get reminderBody => settings.dailyGoalMinutes > 0
      ? 'Que tal ler um pouco? Sua meta é de ${settings.dailyGoalMinutes} min por dia.'
      : 'Que tal ler um pouco hoje?';

  Future<void> testReminder() => reminders.showNow(reminderBody);

  /// Reagenda o lembrete conforme as preferências e a meta de hoje.
  Future<void> syncReminders() async {
    if (!reminders.supported) return;
    try {
      if (!settings.remindersEnabled) {
        await reminders.cancel();
        return;
      }
      final minutes = settings.reminderMinutes;
      await reminders.scheduleDaily(
        hour: minutes ~/ 60,
        minute: minutes % 60,
        skipToday: settings.reminderSkipIfGoalMet && goalMetToday,
        body: reminderBody,
      );
    } catch (e) {
      debugPrint('Falha ao agendar lembrete: $e');
    }
  }

  @override
  void dispose() {
    library.removeListener(notifyListeners);
    super.dispose();
  }
}
