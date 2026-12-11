import 'package:booktok/features/library/domain/book_format.dart';
import 'package:booktok/features/profile/domain/reading_session.dart';
import 'package:booktok/features/profile/domain/reading_stats.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingSession session(String id, DateTime start, Duration length, {ContentKind kind = ContentKind.book}) =>
    ReadingSession(itemId: id, title: 'Livro $id', kind: kind, start: start, end: start.add(length));

void main() {
  test('divide a sessão que passa da meia-noite entre os dois dias', () {
    final stats = ReadingStats([session('a', DateTime(2026, 12, 9, 23, 40), const Duration(minutes: 50))]);
    expect(stats.onDay(DateTime(2026, 12, 9)), const Duration(minutes: 20));
    expect(stats.onDay(DateTime(2026, 12, 10, 15)), const Duration(minutes: 30));
    expect(stats.total, const Duration(minutes: 50));
  });

  test('agrupa por dia do mês, mês do ano e item', () {
    final stats = ReadingStats([
      session('a', DateTime(2026, 12, 1, 10), const Duration(minutes: 10)),
      session('b', DateTime(2026, 12, 1, 20), const Duration(minutes: 30), kind: ContentKind.comic),
      session('a', DateTime(2026, 12, 3, 8), const Duration(minutes: 15)),
      session('a', DateTime(2026, 11, 30, 8), const Duration(minutes: 5)),
    ]);

    final days = stats.daysOfMonth(2026, 12);
    expect(days, hasLength(31));
    expect(days[0], const Duration(minutes: 40));
    expect(days[2], const Duration(minutes: 15));

    final months = stats.monthsOfYear(2026);
    expect(months[10], const Duration(minutes: 5));
    expect(months[11], const Duration(minutes: 55));

    final byItem = stats.byItem(DateTime(2026, 12), DateTime(2027));
    expect(byItem.map((e) => e.itemId), ['b', 'a']);
    expect(byItem.first.kind, ContentKind.comic);
    expect(byItem.last.time, const Duration(minutes: 25));
    expect(stats.totalForItem('a'), const Duration(minutes: 30));
    expect(stats.distinctItems(ContentKind.book), 1);
  });

  test('sequência de dias, recorde e dias com meta', () {
    final stats = ReadingStats([
      session('a', DateTime(2026, 12, 1, 10), const Duration(minutes: 30)),
      session('a', DateTime(2026, 12, 2, 10), const Duration(minutes: 5)),
      session('a', DateTime(2026, 12, 3, 10), const Duration(minutes: 25)),
      // Pula o dia 4.
      session('a', DateTime(2026, 12, 5, 10), const Duration(minutes: 10)),
      session('a', DateTime(2026, 12, 6, 10), const Duration(minutes: 10)),
      // Menos de 1 minuto não conta na sequência.
      session('a', DateTime(2026, 12, 7, 10), const Duration(seconds: 30)),
    ]);
    // Sem meta, qualquer dia com leitura conta.
    const noGoal = DailyGoal();
    expect(stats.longestStreak(noGoal), 3);
    expect(stats.currentStreak(DateTime(2026, 12, 6, 22), noGoal), 2);
    // Hoje ainda sem leitura: a sequência até ontem continua valendo.
    expect(stats.currentStreak(DateTime(2026, 12, 7, 9), noGoal), 2);
    expect(stats.currentStreak(DateTime(2026, 12, 8, 9), noGoal), 0);
    expect(stats.daysMeetingGoal(const DailyGoal(time: Duration(minutes: 20))), 2);
    expect(stats.daysRead, 5);
    expect(stats.longestSession, const Duration(minutes: 30));
  });

  test('a ofensiva só conta os dias com as duas metas cumpridas', () {
    ReadingSession read(int day, int minutes, int pages) =>
        session('a', DateTime(2026, 12, day, 10), Duration(minutes: minutes)).copyWith(pages: pages);
    final stats = ReadingStats([
      read(1, 30, 20),
      read(2, 30, 5), // tempo ok, páginas não
      read(3, 30, 25),
      read(4, 20, 12),
      read(4, 15, 10), // duas sessões somam no mesmo dia
      read(5, 10, 30), // páginas ok, tempo não
    ]);
    const goal = DailyGoal(time: Duration(minutes: 30), pages: 20);
    expect(stats.pagesOnDay(DateTime(2026, 12, 4, 23)), 22);
    expect(stats.goalMetOn(DateTime(2026, 12, 2), goal), isFalse);
    expect(stats.goalMetOn(DateTime(2026, 12, 4), goal), isTrue);
    expect(stats.longestStreak(goal), 2);
    // Dia 5 ainda sem a meta: a ofensiva até ontem (3 e 4) continua valendo.
    expect(stats.currentStreak(DateTime(2026, 12, 5, 22), goal), 2);
    expect(stats.currentStreak(DateTime(2026, 12, 6, 9), goal), 0);
    expect(stats.daysMeetingGoal(goal), 3);
  });

  test('detecta leitura de madrugada', () {
    final late = ReadingStats([session('a', DateTime(2026, 12, 9, 23, 50), const Duration(minutes: 30))]);
    expect(late.readDuringHours(0, 5), isTrue);
    expect(late.readDuringHours(5, 7), isFalse);
  });

  test('formata durações', () {
    expect(formatDuration(const Duration(minutes: 65)), '1 h 05 min');
    expect(formatDuration(const Duration(hours: 2)), '2 h');
    expect(formatDuration(const Duration(minutes: 12, seconds: 40)), '12 min');
    expect(formatDuration(const Duration(seconds: 40), seconds: true), '40 s');
  });
}
