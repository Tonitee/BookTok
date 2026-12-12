using BookTok.Api.Features.Data;
using Microsoft.EntityFrameworkCore;

namespace BookTok.Api.Features.Social;

/// <summary>Leitura de hoje e ofensiva de alguém, como aparecem no cabeçalho dos posts e no perfil.</summary>
public sealed record ReadingToday(int Minutes, int Pages, int GoalMinutes, int GoalPages, int Streak);

/// <summary>Leitura de um dia, para o mapa de dias e os gráficos do perfil público.</summary>
public sealed record DayTotal(DateOnly Date, int Seconds, int Pages);

/// <summary>
/// Calcula a ofensiva e o anel de hoje a partir das sessões enviadas pelo app, com as
/// mesmas regras do celular (reading_stats.dart): o dia conta quando as duas metas foram
/// cumpridas; sem meta, basta 1 minuto; hoje só entra na ofensiva depois de cumprido.
/// </summary>
public static class ReadingPulse
{
    /// <summary>Até onde olhar para trás. Ofensivas maiores aparecem como esse limite.</summary>
    public const int MaxDays = 400;

    public sealed record Goals(int Minutes, int Pages, int UtcOffsetMinutes);

    public static async Task<Dictionary<Guid, ReadingToday>> ForUsersAsync(LidoDb db, ICollection<Guid> userIds, DateTime nowUtc, CancellationToken ct)
    {
        if (userIds.Count == 0) return [];
        var users = await db.Users.Where(u => userIds.Contains(u.Id))
            .Select(u => new { u.Id, u.GoalMinutes, u.GoalPages, u.UtcOffsetMinutes })
            .ToListAsync(ct);
        var since = nowUtc.AddDays(-MaxDays - 1);
        var sessions = await db.ReadingSessions
            .Where(s => userIds.Contains(s.UserId) && s.End >= since)
            .Select(s => new { s.UserId, s.Start, s.End, s.Pages })
            .ToListAsync(ct);
        var byUser = sessions.ToLookup(s => s.UserId);
        return users.ToDictionary(u => u.Id, u => Compute(
            new Goals(u.GoalMinutes, u.GoalPages, u.UtcOffsetMinutes),
            byUser[u.Id].Select(s => (s.Start, s.End, s.Pages)),
            nowUtc));
    }

    /// <summary>Tempo e páginas por dia (no fuso do usuário), do mais antigo ao mais novo, só dias com leitura.</summary>
    public static List<DayTotal> Days(Goals goals, IEnumerable<(DateTime Start, DateTime End, int Pages)> sessions)
    {
        var (seconds, pages) = Aggregate(goals, sessions);
        return seconds.Keys.Union(pages.Keys).Order()
            .Select(d => new DayTotal(d, (int)seconds.GetValueOrDefault(d), pages.GetValueOrDefault(d)))
            .Where(d => d.Seconds > 0 || d.Pages > 0)
            .ToList();
    }

    public static ReadingToday Compute(Goals goals, IEnumerable<(DateTime Start, DateTime End, int Pages)> sessions, DateTime nowUtc)
    {
        var offset = TimeSpan.FromMinutes(goals.UtcOffsetMinutes);
        var (seconds, pages) = Aggregate(goals, sessions);

        bool Met(DateOnly d)
        {
            var s = seconds.GetValueOrDefault(d);
            var p = pages.GetValueOrDefault(d);
            if (goals.Minutes <= 0 && goals.Pages <= 0) return s >= 60;
            return s >= goals.Minutes * 60 && p >= goals.Pages;
        }

        var today = DateOnly.FromDateTime(nowUtc + offset);
        var cursor = Met(today) ? today : today.AddDays(-1);
        var streak = 0;
        while (streak < MaxDays && Met(cursor))
        {
            streak++;
            cursor = cursor.AddDays(-1);
        }
        return new ReadingToday(
            (int)(seconds.GetValueOrDefault(today) / 60),
            pages.GetValueOrDefault(today),
            Math.Max(0, goals.Minutes),
            Math.Max(0, goals.Pages),
            streak);
    }

    private static (Dictionary<DateOnly, double> Seconds, Dictionary<DateOnly, int> Pages) Aggregate(
        Goals goals, IEnumerable<(DateTime Start, DateTime End, int Pages)> sessions)
    {
        var offset = TimeSpan.FromMinutes(goals.UtcOffsetMinutes);
        var seconds = new Dictionary<DateOnly, double>();
        var pages = new Dictionary<DateOnly, int>();
        foreach (var (start, end, p) in sessions)
        {
            var localStart = start + offset;
            var localEnd = end + offset;
            var startDay = DateOnly.FromDateTime(localStart);
            pages[startDay] = pages.GetValueOrDefault(startDay) + Math.Max(0, p);
            // Sessão que passa da meia-noite divide o tempo entre os dias.
            for (var day = startDay; day.ToDateTime(TimeOnly.MinValue) < localEnd; day = day.AddDays(1))
            {
                var from = Max(localStart, day.ToDateTime(TimeOnly.MinValue));
                var to = Min(localEnd, day.AddDays(1).ToDateTime(TimeOnly.MinValue));
                if (to > from) seconds[day] = seconds.GetValueOrDefault(day) + (to - from).TotalSeconds;
            }
        }

        return (seconds, pages);
    }

    private static DateTime Max(DateTime a, DateTime b) => a > b ? a : b;
    private static DateTime Min(DateTime a, DateTime b) => a < b ? a : b;
}
