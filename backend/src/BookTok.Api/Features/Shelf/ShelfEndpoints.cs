using System.Security.Claims;
using BookTok.Api.Features.Accounts;
using BookTok.Api.Features.Data;
using BookTok.Api.Features.Identify;
using Microsoft.EntityFrameworkCore;

namespace BookTok.Api.Features.Shelf;

public sealed record ShelfUpdate(ShelfStatus Status, double Progress, DateTime? StartedAt, DateTime? FinishedAt, DateTime UpdatedAt);
public sealed record ShelfEntry(MatchedEdition Edition, ShelfStatus Status, double Progress, DateTime? StartedAt, DateTime? FinishedAt, DateTime UpdatedAt);
public sealed record SessionUpload(string ClientId, Guid? EditionId, DateTime Start, DateTime End, int Pages);
public sealed record SessionsUpload(IReadOnlyList<SessionUpload> Sessions);
public sealed record SessionsUploadResult(int Saved);

/// <summary>Estante do usuário no servidor: o que está lendo, quanto leu, o que terminou, e as sessões de leitura.</summary>
public static class ShelfEndpoints
{
    public const int MaxSessionsPerUpload = 500;

    public static IEndpointRouteBuilder MapShelfEndpoints(this IEndpointRouteBuilder routes)
    {
        var me = routes.MapGroup("/me").RequireDatabase().RequireAuthorization();
        me.MapGet("/books", List).WithSummary("Estante do usuário.");
        me.MapPut("/books/{editionId:guid}", Upsert).WithSummary("Atualiza status e progresso de um livro (a mudança mais nova vence).");
        me.MapDelete("/books/{editionId:guid}", Remove);
        me.MapPost("/sessions", UploadSessions).WithSummary("Envia sessões de leitura (repetir o envio não duplica).");
        return routes;
    }

    internal static async Task<IResult> List(ClaimsPrincipal user, LidoDb db, CancellationToken ct)
    {
        var userId = user.UserId();
        var books = await db.UserBooks.Where(b => b.UserId == userId)
            .Include(b => b.Edition).ThenInclude(e => e.Work)
            .OrderByDescending(b => b.UpdatedAt)
            .ToListAsync(ct);
        return Results.Ok(books.Select(b => new ShelfEntry(IdentifyService.ToMatch(b.Edition), b.Status, b.Progress, b.StartedAt, b.FinishedAt, b.UpdatedAt)));
    }

    internal static async Task<IResult> Upsert(Guid editionId, ShelfUpdate update, ClaimsPrincipal user, LidoDb db, CancellationToken ct)
    {
        if (!await db.Editions.AnyAsync(e => e.Id == editionId, ct)) return Results.NotFound();
        var userId = user.UserId();
        var updatedAt = Utc(update.UpdatedAt);
        var book = await db.UserBooks.FindAsync([userId, editionId], ct);
        if (book is null)
        {
            book = new UserBook { UserId = userId, EditionId = editionId };
            db.UserBooks.Add(book);
        }
        else if (book.UpdatedAt >= updatedAt)
        {
            // Mudança velha chegando depois (outro celular ou reenvio): ignora.
            return Results.Ok(new { applied = false });
        }
        book.Status = update.Status;
        book.Progress = double.IsFinite(update.Progress) ? Math.Clamp(update.Progress, 0, 1) : 0;
        book.StartedAt = update.StartedAt is { } s ? Utc(s) : book.StartedAt;
        book.FinishedAt = update.Status == ShelfStatus.Read ? Utc(update.FinishedAt ?? updatedAt) : null;
        book.UpdatedAt = updatedAt;
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { applied = true });
    }

    internal static async Task<IResult> Remove(Guid editionId, ClaimsPrincipal user, LidoDb db, CancellationToken ct)
    {
        var userId = user.UserId();
        await db.UserBooks.Where(b => b.UserId == userId && b.EditionId == editionId).ExecuteDeleteAsync(ct);
        return Results.NoContent();
    }

    internal static async Task<IResult> UploadSessions(SessionsUpload upload, ClaimsPrincipal user, LidoDb db, CancellationToken ct)
    {
        if (upload.Sessions.Count > MaxSessionsPerUpload)
            return Results.Problem($"Envie no máximo {MaxSessionsPerUpload} sessões por vez.", statusCode: StatusCodes.Status400BadRequest);
        var userId = user.UserId();
        var valid = upload.Sessions
            .Where(s => !string.IsNullOrWhiteSpace(s.ClientId) && s.ClientId.Length <= 100 && s.End > s.Start && s.End - s.Start < TimeSpan.FromDays(1))
            .GroupBy(s => s.ClientId).Select(g => g.Last())
            .ToList();
        var ids = valid.Select(s => s.ClientId).ToList();
        var existing = await db.ReadingSessions.Where(r => r.UserId == userId && ids.Contains(r.ClientId)).ToDictionaryAsync(r => r.ClientId, ct);
        var editionIds = valid.Select(s => s.EditionId).OfType<Guid>().Distinct().ToList();
        var knownEditions = (await db.Editions.Where(e => editionIds.Contains(e.Id)).Select(e => e.Id).ToListAsync(ct)).ToHashSet();

        foreach (var s in valid)
        {
            if (!existing.TryGetValue(s.ClientId, out var record))
            {
                record = new ReadingSessionRecord { UserId = userId, ClientId = s.ClientId };
                db.ReadingSessions.Add(record);
            }
            // O celular junta trechos próximos numa sessão só, então ela pode crescer depois de enviada.
            record.EditionId = s.EditionId is { } e && knownEditions.Contains(e) ? e : null;
            record.Start = Utc(s.Start);
            record.End = Utc(s.End);
            record.Pages = Math.Max(0, s.Pages);
        }
        await db.SaveChangesAsync(ct);
        return Results.Ok(new SessionsUploadResult(valid.Count));
    }

    private static DateTime Utc(DateTime d) => d.Kind switch
    {
        DateTimeKind.Utc => d,
        DateTimeKind.Local => d.ToUniversalTime(),
        _ => DateTime.SpecifyKind(d, DateTimeKind.Utc),
    };
}
