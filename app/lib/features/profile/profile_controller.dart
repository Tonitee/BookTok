import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../core/app_settings.dart';
import '../library/domain/book_format.dart';
import '../library/domain/library_item.dart';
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

  /// Perfil do próprio usuário (editável). O perfil público de outra pessoa
  /// reaproveita as mesmas telas com uma subclasse só de leitura.
  bool get isOwn => true;

  /// Foto vinda do servidor (perfil de outra pessoa); null usa [avatar].
  ImageProvider? get remoteAvatar => null;

  /// Troca as sessões mostradas (perfil público montado com dados do servidor).
  @protected
  void showStats(ReadingStats stats) {
    _stats = stats;
    _loading = false;
    notifyListeners();
  }
  ReadingStats get stats => _stats;

  Duration get dailyGoal => Duration(minutes: settings.dailyGoalMinutes);
  int get dailyGoalPages => settings.dailyGoalPages;

  /// Meta do dia completa: tempo e páginas.
  DailyGoal get goal => DailyGoal(time: dailyGoal, pages: dailyGoalPages);

  Duration get today => _stats.onDay(clock());
  int get pagesToday => _stats.pagesOnDay(clock());
  bool get goalMetToday => goal.isSet && _stats.goalMetOn(clock(), goal);

  /// Progresso da meta de tempo de hoje, de 0 a 1.
  double get goalProgress => goal.timeProgress(today);

  /// Progresso da meta de páginas de hoje, de 0 a 1.
  double get pagesProgress => goal.pagesProgress(pagesToday);

  /// Ofensiva: dias seguidos batendo a meta (tempo e páginas).
  int get streak => _stats.currentStreak(clock(), goal);

  /// Domingo da semana atual.
  DateTime get weekStart => weekStartOf(clock());

  /// Itens lidos nesta semana, do mais recente para o mais antigo.
  List<ItemReadingTime> get readThisWeek {
    final start = weekStart;
    return _stats.recentItems(start, DateTime(start.year, start.month, start.day + 7));
  }

  /// Progresso da meta de tempo (0 a 1) num dia. Sem meta, qualquer leitura conta como dia cumprido.
  double goalProgressOn(DateTime day) {
    final read = _stats.onDay(day);
    if (dailyGoal <= Duration.zero) return read >= ReadingStats.streakMinimum ? 1 : 0;
    return goal.timeProgress(read);
  }

  /// Progresso da meta de páginas (0 a 1) num dia.
  double pagesProgressOn(DateTime day) => goal.pagesProgress(_stats.pagesOnDay(day));

  /// Nome do cartão do Perfil.
  String get name => settings.profileName;

  Future<void> setName(String value) async {
    await settings.setProfileName(value);
    notifyListeners();
  }

  /// Foto do perfil, guardada ao lado das sessões. `null` sem foto.
  File? get avatar => _avatarFile.existsSync() ? _avatarFile : null;

  /// Muda a cada troca de foto, para a imagem ser recarregada.
  int get avatarVersion => _avatarVersion;
  int _avatarVersion = 0;

  File get _avatarFile => File(p.join(repository.root.path, 'avatar'));

  /// Arquivo da foto (pode não existir), para enviar ao perfil público.
  File get avatarFile => _avatarFile;

  /// Copia a imagem em [path] como foto do perfil.
  Future<void> setAvatar(String path) async {
    await repository.root.create(recursive: true);
    await File(path).copy(_avatarFile.path);
    await _avatarChanged();
  }

  Future<void> removeAvatar() async {
    if (_avatarFile.existsSync()) await _avatarFile.delete();
    await _avatarChanged();
  }

  Future<void> _avatarChanged() async {
    await FileImage(_avatarFile).evict();
    _avatarVersion++;
    notifyListeners();
  }

  /// Último livro ou quadrinho lido que ainda está na biblioteca.
  ({LibraryItem item, DateTime when})? get lastRead {
    final sorted = [..._stats.sessions]..sort((a, b) => b.end.compareTo(a.end));
    for (final s in sorted) {
      final item = library.items.where((i) => i.id == s.itemId).firstOrNull;
      if (item != null) return (item: item, when: s.end);
    }
    return null;
  }

  int finishedCount(ContentKind kind) =>
      library.items.where((i) => i.kind == kind && (i.progress?.finished ?? false)).length;

  List<AchievementStatus> get achievementStatuses => evaluateAchievements(
    AchievementContext(
      stats: _stats,
      dailyGoal: goal,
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

  Future<void> setDailyGoalPages(int pages) async {
    await settings.setDailyGoalPages(pages);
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

  String get reminderBody {
    final parts = [
      if (settings.dailyGoalMinutes > 0) '${settings.dailyGoalMinutes} min',
      if (settings.dailyGoalPages > 0) '${settings.dailyGoalPages} páginas',
    ];
    return parts.isEmpty ? 'Que tal ler um pouco hoje?' : 'Que tal ler um pouco? Sua meta é de ${parts.join(' e ')} por dia.';
  }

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
