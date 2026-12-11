import '../../library/domain/book_format.dart';
import 'reading_session.dart';

/// Início do dia (meia-noite local) de [t].
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// Início da semana de [t]: domingo à meia-noite, como no calendário brasileiro.
DateTime weekStartOf(DateTime t) {
  final day = dayOf(t);
  return DateTime(day.year, day.month, day.day - day.weekday % 7);
}

/// Meta diária: tempo e páginas. Um valor zero desliga aquela parte da meta.
class DailyGoal {
  const DailyGoal({this.time = Duration.zero, this.pages = 0});

  final Duration time;
  final int pages;

  bool get isSet => time > Duration.zero || pages > 0;

  /// Se um dia com [read] de tempo e [pagesRead] páginas cumpriu a meta (as
  /// duas partes). Sem meta nenhuma, basta ter lido um pouco.
  bool metBy(Duration read, int pagesRead) {
    if (!isSet) return read >= ReadingStats.streakMinimum;
    return read >= time && pagesRead >= pages;
  }

  /// Progresso do tempo, de 0 a 1.
  double timeProgress(Duration read) =>
      time <= Duration.zero ? 0 : (read.inSeconds / time.inSeconds).clamp(0, 1).toDouble();

  /// Progresso das páginas, de 0 a 1.
  double pagesProgress(int pagesRead) => pages <= 0 ? 0 : (pagesRead / pages).clamp(0, 1).toDouble();
}

/// Tempo lido de um item num período.
class ItemReadingTime {
  const ItemReadingTime({
    required this.itemId,
    required this.title,
    required this.kind,
    required this.time,
    required this.lastRead,
  });

  final String itemId;
  final String title;
  final ContentKind kind;
  final Duration time;

  /// Fim da leitura mais recente do item dentro do período.
  final DateTime lastRead;
}

/// Estatísticas calculadas a partir das sessões de leitura. Tudo em horário
/// local; sessões que passam da meia-noite são divididas entre os dias.
class ReadingStats {
  ReadingStats(Iterable<ReadingSession> sessions)
    : sessions = List.unmodifiable([...sessions]..sort((a, b) => a.start.compareTo(b.start))) {
    for (final s in this.sessions) {
      if (s.pages > 0) {
        final day = dayOf(s.start);
        _pagesByDay[day] = (_pagesByDay[day] ?? 0) + s.pages;
      }
      var cursor = s.start;
      while (cursor.isBefore(s.end)) {
        final day = dayOf(cursor);
        final next = DateTime(day.year, day.month, day.day + 1);
        final segmentEnd = s.end.isBefore(next) ? s.end : next;
        _byDay[day] = (_byDay[day] ?? Duration.zero) + segmentEnd.difference(cursor);
        cursor = segmentEnd;
      }
    }
  }

  static final empty = ReadingStats(const []);

  /// Sessões ordenadas pelo início.
  final List<ReadingSession> sessions;
  final _byDay = <DateTime, Duration>{};
  final _pagesByDay = <DateTime, int>{};

  /// Menor tempo num dia para ele contar na sequência de dias lendo.
  static const streakMinimum = Duration(minutes: 1);

  Duration get total => _byDay.values.fold(Duration.zero, (a, b) => a + b);

  Duration onDay(DateTime day) => _byDay[dayOf(day)] ?? Duration.zero;

  /// Páginas lidas num dia (contadas no dia em que o trecho começou).
  int pagesOnDay(DateTime day) => _pagesByDay[dayOf(day)] ?? 0;

  /// Páginas lidas em `[from, to)` (pelo início de cada trecho).
  int pagesBetween(DateTime from, DateTime to) => sessions
      .where((s) => !s.start.isBefore(from) && s.start.isBefore(to))
      .fold(0, (a, s) => a + s.pages);

  /// Se o dia cumpriu a [goal].
  bool goalMetOn(DateTime day, DailyGoal goal) => goal.metBy(onDay(day), pagesOnDay(day));

  /// Tempo lido em `[from, to)`.
  Duration between(DateTime from, DateTime to) {
    var sum = Duration.zero;
    for (final s in sessions) {
      sum += _overlap(s, from, to);
    }
    return sum;
  }

  /// Tempo de cada dia do mês (índice 0 = dia 1).
  List<Duration> daysOfMonth(int year, int month) {
    final count = DateTime(year, month + 1, 0).day;
    return [for (var d = 1; d <= count; d++) onDay(DateTime(year, month, d))];
  }

  /// Tempo de cada mês do ano (índice 0 = janeiro).
  List<Duration> monthsOfYear(int year) => [
    for (var m = 1; m <= 12; m++) between(DateTime(year, m), DateTime(year, m + 1)),
  ];

  /// Tempo por item em `[from, to)`, do mais lido para o menos lido.
  List<ItemReadingTime> byItem(DateTime from, DateTime to) {
    final times = <String, Duration>{};
    final latest = <String, ReadingSession>{};
    final lastEnd = <String, DateTime>{};
    for (final s in sessions) {
      final t = _overlap(s, from, to);
      if (t <= Duration.zero) continue;
      times[s.itemId] = (times[s.itemId] ?? Duration.zero) + t;
      latest[s.itemId] = s;
      final end = s.end.isBefore(to) ? s.end : to;
      final previous = lastEnd[s.itemId];
      if (previous == null || end.isAfter(previous)) lastEnd[s.itemId] = end;
    }
    final list = [
      for (final e in times.entries)
        ItemReadingTime(
          itemId: e.key,
          title: latest[e.key]!.title,
          kind: latest[e.key]!.kind,
          time: e.value,
          lastRead: lastEnd[e.key]!,
        ),
    ]..sort((a, b) => b.time.compareTo(a.time));
    return list;
  }

  /// Itens lidos em `[from, to)`, do lido mais recentemente para o mais antigo.
  List<ItemReadingTime> recentItems(DateTime from, DateTime to) =>
      byItem(from, to)..sort((a, b) => b.lastRead.compareTo(a.lastRead));

  /// Tempo de cada um dos 7 dias a partir de [weekStart].
  List<Duration> daysOfWeek(DateTime weekStart) => [
    for (var d = 0; d < 7; d++) onDay(DateTime(weekStart.year, weekStart.month, weekStart.day + d)),
  ];

  /// Tempo total por item, desde sempre.
  Duration totalForItem(String itemId) =>
      sessions.where((s) => s.itemId == itemId).fold(Duration.zero, (a, s) => a + s.duration);

  /// Dias com leitura (início do dia, horário local).
  Iterable<DateTime> get readingDays => _byDay.keys;

  /// Primeiro dia com leitura, ou `null` sem sessões.
  DateTime? get firstDay => _byDay.keys.fold<DateTime?>(null, (a, d) => a == null || d.isBefore(a) ? d : a);

  /// Páginas lidas no item, desde sempre.
  int pagesForItem(String itemId) => sessions.where((s) => s.itemId == itemId).fold(0, (a, s) => a + s.pages);

  /// Ofensiva: dias seguidos cumprindo a [goal], terminando hoje. Se hoje a
  /// meta ainda não foi cumprida, a sequência que terminou ontem continua valendo.
  int currentStreak(DateTime now, DailyGoal goal) {
    var day = dayOf(now);
    if (!goalMetOn(day, goal)) day = DateTime(day.year, day.month, day.day - 1);
    var count = 0;
    while (goalMetOn(day, goal)) {
      count++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return count;
  }

  /// Maior ofensiva: mais dias seguidos cumprindo a [goal].
  int longestStreak(DailyGoal goal) {
    final days = {..._byDay.keys, ..._pagesByDay.keys}.where((d) => goalMetOn(d, goal)).toList()..sort();
    var best = 0;
    var run = 0;
    DateTime? previous;
    for (final d in days) {
      final expected = previous == null ? null : DateTime(previous.year, previous.month, previous.day + 1);
      run = d == expected ? run + 1 : 1;
      if (run > best) best = run;
      previous = d;
    }
    return best;
  }

  /// Quantos dias cumpriram a meta.
  int daysMeetingGoal(DailyGoal goal) =>
      goal.isSet ? {..._byDay.keys, ..._pagesByDay.keys}.where((d) => goalMetOn(d, goal)).length : 0;

  /// Número de dias com alguma leitura.
  int get daysRead => _byDay.values.where((t) => t >= streakMinimum).length;

  Duration get longestSession => sessions.fold(Duration.zero, (a, s) => s.duration > a ? s.duration : a);

  /// Se houve leitura em algum momento entre as horas [fromHour] e [toHour]
  /// (ex.: 0 e 5 para madrugada).
  bool readDuringHours(int fromHour, int toHour) {
    for (final s in sessions) {
      var day = dayOf(s.start);
      while (day.isBefore(s.end)) {
        final from = DateTime(day.year, day.month, day.day, fromHour);
        final to = DateTime(day.year, day.month, day.day, toHour);
        if (_overlap(s, from, to) >= streakMinimum) return true;
        day = DateTime(day.year, day.month, day.day + 1);
      }
    }
    return false;
  }

  /// Itens diferentes já lidos de cada tipo.
  int distinctItems(ContentKind kind) => sessions.where((s) => s.kind == kind).map((s) => s.itemId).toSet().length;

  static Duration _overlap(ReadingSession s, DateTime from, DateTime to) {
    final start = s.start.isAfter(from) ? s.start : from;
    final end = s.end.isBefore(to) ? s.end : to;
    return end.isAfter(start) ? end.difference(start) : Duration.zero;
  }
}

/// "1 h 05 min", "12 min", "40 s".
String formatDuration(Duration d, {bool seconds = false}) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h > 0) return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')} min';
  if (d.inMinutes > 0 || !seconds) return '${d.inMinutes} min';
  return '${d.inSeconds} s';
}
