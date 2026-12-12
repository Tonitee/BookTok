using System.Security.Claims;
using BookTok.Api.Features.Accounts;
using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Data;
using Microsoft.EntityFrameworkCore;

namespace BookTok.Api.Features.Social;

public static class SocialLimits
{
    public const int Text = 2000;
    public const int Quote = 3000;
    public const int Comment = 1000;

    /// <summary>Denúncias de pessoas diferentes que escondem o conteúdo até alguém revisar.</summary>
    public const int HideAfterReports = 3;

    public const int MaxAvatarBytes = 300 * 1024;
}

public sealed record AuthorDto(Guid Id, string Name, long? AvatarVersion, ReadingToday Reading);
public sealed record BookDto(Guid? EditionId, CatalogKind Kind, string Title, string? Author, string? CoverUrl);
public sealed record PostDto(Guid Id, string ClientId, AuthorDto Author, BookDto Book, string? Text, string? Quote, string? QuoteNote,
    string? QuoteLocation, int CommentCount, DateTime CreatedAt, bool Mine);
public sealed record CommentDto(Guid Id, Guid? ParentId, AuthorDto? Author, string? Text, DateTime CreatedAt, bool Deleted, bool Mine);
public sealed record FeedPage(IReadOnlyList<PostDto> Posts, DateTime? NextBefore);
public sealed record PostThread(PostDto Post, IReadOnlyList<CommentDto> Comments);
public sealed record ProfileDto(Guid Id, string Name, long? AvatarVersion, DateTime Since, ReadingToday Reading, int BooksRead, int ComicsRead,
    int TotalMinutes, int PostCount, IReadOnlyList<BookDto> ReadingNow, IReadOnlyList<DayTotal> Days, bool Mine);

public sealed record CreatePostRequest(string? ClientId, Guid? EditionId, CatalogKind? BookKind, string? BookTitle, string? BookAuthor,
    string? Text, string? Quote, string? QuoteNote, string? QuoteLocation);
public sealed record CreateCommentRequest(Guid? ParentId, string? Text);
public sealed record ReportRequest(ReportTarget TargetType, Guid TargetId, string? Reason);
public sealed record ProfileUpdate(string? Name, int? GoalMinutes, int? GoalPages, int? UtcOffsetMinutes);

/// <summary>Feed público, posts, comentários em thread, perfis públicos e denúncias.</summary>
public static class SocialEndpoints
{
    public const int PageSize = 20;
    public const int MaxComments = 500;

    public static IEndpointRouteBuilder MapSocialEndpoints(this IEndpointRouteBuilder routes)
    {
        // Ler é aberto (com a chave do app); escrever pede login.
        var open = routes.MapGroup("").RequireDatabase();
        open.MapGet("/feed", Feed).WithSummary("Posts de todo mundo, do mais novo para o mais antigo.");
        open.MapGet("/posts/{id:guid}", Thread).WithSummary("Post com todos os comentários (o app monta as threads por parentId).");
        open.MapGet("/users/{id:guid}", Profile).WithSummary("Perfil público.");
        open.MapGet("/users/{id:guid}/posts", UserPosts);
        open.MapGet("/users/{id:guid}/avatar", Avatar);

        var auth = routes.MapGroup("").RequireDatabase().RequireAuthorization();
        auth.MapPost("/posts", CreatePost).WithSummary("Publica um post (repetir o mesmo clientId não duplica).");
        auth.MapDelete("/posts/{id:guid}", DeletePost);
        auth.MapPost("/posts/{id:guid}/comments", CreateComment);
        auth.MapDelete("/comments/{id:guid}", DeleteComment);
        auth.MapPost("/reports", CreateReport).WithSummary("Denuncia post, comentário ou perfil.");
        auth.MapPut("/me/profile", UpdateProfile).WithSummary("Nome, metas diárias e fuso (a ofensiva pública sai daqui).");
        auth.MapPut("/me/avatar", UploadAvatar).WithSummary("Foto do perfil em JPEG (corpo da requisição).");
        auth.MapDelete("/me/avatar", DeleteAvatar);
        return routes;
    }

    private static Guid? OptionalUser(ClaimsPrincipal user) => user.Identity?.IsAuthenticated == true ? user.UserId() : null;

    internal static async Task<IResult> Feed(DateTime? before, int? limit, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = OptionalUser(user);
        var take = Math.Clamp(limit ?? PageSize, 1, 50);
        var query = Visible(db, me);
        if (before is { } b) query = query.Where(p => p.CreatedAt < Utc(b));
        var posts = await query.OrderByDescending(p => p.CreatedAt).Take(take)
            .Include(p => p.User).Include(p => p.Edition).ThenInclude(e => e!.Work)
            .ToListAsync(ct);
        var dtos = await ToDtosAsync(db, posts, me, clock, ct);
        return Results.Ok(new FeedPage(dtos, posts.Count == take ? posts[^1].CreatedAt : null));
    }

    internal static async Task<IResult> UserPosts(Guid id, DateTime? before, int? limit, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = OptionalUser(user);
        var take = Math.Clamp(limit ?? PageSize, 1, 50);
        var query = Visible(db, me).Where(p => p.UserId == id);
        if (before is { } b) query = query.Where(p => p.CreatedAt < Utc(b));
        var posts = await query.OrderByDescending(p => p.CreatedAt).Take(take)
            .Include(p => p.User).Include(p => p.Edition).ThenInclude(e => e!.Work)
            .ToListAsync(ct);
        var dtos = await ToDtosAsync(db, posts, me, clock, ct);
        return Results.Ok(new FeedPage(dtos, posts.Count == take ? posts[^1].CreatedAt : null));
    }

    internal static async Task<IResult> Thread(Guid id, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = OptionalUser(user);
        var post = await Visible(db, me).Where(p => p.Id == id)
            .Include(p => p.User).Include(p => p.Edition).ThenInclude(e => e!.Work)
            .FirstOrDefaultAsync(ct);
        if (post is null) return Results.NotFound();
        var comments = await db.Comments.Where(c => c.PostId == id)
            .OrderBy(c => c.CreatedAt).Take(MaxComments)
            .Include(c => c.User)
            .ToListAsync(ct);
        var now = clock.GetUtcNow().UtcDateTime;
        var ids = comments.Select(c => c.UserId).Append(post.UserId).Distinct().ToList();
        var pulses = await ReadingPulse.ForUsersAsync(db, ids, now, ct);
        var avatars = await AvatarVersionsAsync(db, ids, ct);
        var postDto = ToDto(post, pulses, avatars, me);
        var commentDtos = comments.Select(c =>
        {
            // Apagado ou escondido: fica o lugar (as respostas continuam), sem autor nem texto.
            var gone = c.DeletedAt is not null || (c.HiddenAt is not null && c.UserId != me);
            return new CommentDto(c.Id, c.ParentId, gone ? null : Author(c.User, pulses, avatars), gone ? null : c.Text,
                c.CreatedAt, gone, !gone && c.UserId == me);
        }).ToList();
        return Results.Ok(new PostThread(postDto, commentDtos));
    }

    internal static async Task<IResult> CreatePost(CreatePostRequest request, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = user.UserId();
        var clientId = Clean(request.ClientId, 100);
        var title = Clean(request.BookTitle, 500);
        var text = Clean(request.Text, SocialLimits.Text);
        var quote = Clean(request.Quote, SocialLimits.Quote);
        var quoteNote = Clean(request.QuoteNote, SocialLimits.Text);
        if (clientId is null) return Problem("Falta o clientId.");
        if (title is null) return Problem("Escolha um livro da biblioteca.");
        if (text is null && quote is null) return Problem("Escreva um comentário ou adicione uma citação.");
        if (request.Text?.Trim().Length > SocialLimits.Text || request.Quote?.Trim().Length > SocialLimits.Quote || request.QuoteNote?.Trim().Length > SocialLimits.Text)
            return Problem("O texto está grande demais.");

        var existing = await db.Posts.Where(p => p.UserId == me && p.ClientId == clientId).Select(p => p.Id).FirstOrDefaultAsync(ct);
        if (existing == Guid.Empty)
        {
            Guid? editionId = request.EditionId is { } e && await db.Editions.AnyAsync(x => x.Id == e, ct) ? e : null;
            var post = new Post
            {
                UserId = me,
                ClientId = clientId,
                EditionId = editionId,
                BookKind = request.BookKind ?? CatalogKind.Book,
                BookTitle = title,
                BookAuthor = Clean(request.BookAuthor, 300),
                Text = text,
                Quote = quote,
                QuoteNote = quote is null ? null : quoteNote,
                QuoteLocation = quote is null ? null : Clean(request.QuoteLocation, 100),
                CreatedAt = clock.GetUtcNow().UtcDateTime,
            };
            db.Posts.Add(post);
            try
            {
                await db.SaveChangesAsync(ct);
                existing = post.Id;
            }
            catch (DbUpdateException)
            {
                // Dois envios do mesmo post ao mesmo tempo: o outro venceu.
                db.ChangeTracker.Clear();
                existing = await db.Posts.Where(p => p.UserId == me && p.ClientId == clientId).Select(p => p.Id).FirstAsync(ct);
            }
        }
        var saved = await db.Posts.Where(p => p.Id == existing)
            .Include(p => p.User).Include(p => p.Edition).ThenInclude(x => x!.Work)
            .FirstAsync(ct);
        return Results.Ok((await ToDtosAsync(db, [saved], me, clock, ct))[0]);
    }

    internal static async Task<IResult> DeletePost(Guid id, ClaimsPrincipal user, LidoDb db, CancellationToken ct)
    {
        var me = user.UserId();
        var deleted = await db.Posts.Where(p => p.Id == id && p.UserId == me).ExecuteDeleteAsync(ct);
        return deleted > 0 ? Results.NoContent() : Results.NotFound();
    }

    internal static async Task<IResult> CreateComment(Guid id, CreateCommentRequest request, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = user.UserId();
        var text = Clean(request.Text, SocialLimits.Comment);
        if (text is null) return Problem("Escreva o comentário.");
        if (request.Text!.Trim().Length > SocialLimits.Comment) return Problem($"O comentário pode ter até {SocialLimits.Comment} caracteres.");
        if (!await Visible(db, me).AnyAsync(p => p.Id == id, ct)) return Results.NotFound();
        if (request.ParentId is { } parent && !await db.Comments.AnyAsync(c => c.Id == parent && c.PostId == id, ct))
            return Problem("O comentário respondido não existe mais.");
        if (await db.Comments.CountAsync(c => c.PostId == id, ct) >= MaxComments)
            return Problem("Este post chegou ao limite de comentários.");

        var comment = new PostComment { PostId = id, UserId = me, ParentId = request.ParentId, Text = text, CreatedAt = clock.GetUtcNow().UtcDateTime };
        db.Comments.Add(comment);
        await db.SaveChangesAsync(ct);
        await db.Posts.Where(p => p.Id == id).ExecuteUpdateAsync(s => s.SetProperty(p => p.CommentCount, p => p.CommentCount + 1), ct);

        var author = await db.Users.FirstAsync(u => u.Id == me, ct);
        var pulses = await ReadingPulse.ForUsersAsync(db, [me], clock.GetUtcNow().UtcDateTime, ct);
        var avatars = await AvatarVersionsAsync(db, [me], ct);
        return Results.Ok(new CommentDto(comment.Id, comment.ParentId, Author(author, pulses, avatars), comment.Text, comment.CreatedAt, false, true));
    }

    internal static async Task<IResult> DeleteComment(Guid id, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = user.UserId();
        var comment = await db.Comments.FirstOrDefaultAsync(c => c.Id == id && c.UserId == me, ct);
        if (comment is null) return Results.NotFound();
        if (comment.DeletedAt is null)
        {
            comment.DeletedAt = clock.GetUtcNow().UtcDateTime;
            comment.Text = "";
            await db.SaveChangesAsync(ct);
            await db.Posts.Where(p => p.Id == comment.PostId && p.CommentCount > 0)
                .ExecuteUpdateAsync(s => s.SetProperty(p => p.CommentCount, p => p.CommentCount - 1), ct);
        }
        return Results.NoContent();
    }

    internal static async Task<IResult> CreateReport(ReportRequest request, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = user.UserId();
        var exists = request.TargetType switch
        {
            ReportTarget.Post => await db.Posts.AnyAsync(p => p.Id == request.TargetId && p.UserId != me, ct),
            ReportTarget.Comment => await db.Comments.AnyAsync(c => c.Id == request.TargetId && c.UserId != me, ct),
            ReportTarget.User => await db.Users.AnyAsync(u => u.Id == request.TargetId && u.Id != me, ct),
            _ => false,
        };
        if (!exists) return Results.NotFound();
        if (!await db.Reports.AnyAsync(r => r.ReporterId == me && r.TargetType == request.TargetType && r.TargetId == request.TargetId, ct))
        {
            db.Reports.Add(new Report
            {
                ReporterId = me,
                TargetType = request.TargetType,
                TargetId = request.TargetId,
                Reason = Clean(request.Reason, 500),
                CreatedAt = clock.GetUtcNow().UtcDateTime,
            });
            try { await db.SaveChangesAsync(ct); }
            catch (DbUpdateException) { db.ChangeTracker.Clear(); }
        }

        var count = await db.Reports.CountAsync(r => r.TargetType == request.TargetType && r.TargetId == request.TargetId, ct);
        if (count >= SocialLimits.HideAfterReports)
        {
            var now = clock.GetUtcNow().UtcDateTime;
            if (request.TargetType == ReportTarget.Post)
                await db.Posts.Where(p => p.Id == request.TargetId && p.HiddenAt == null).ExecuteUpdateAsync(s => s.SetProperty(p => p.HiddenAt, now), ct);
            else if (request.TargetType == ReportTarget.Comment)
                await db.Comments.Where(c => c.Id == request.TargetId && c.HiddenAt == null).ExecuteUpdateAsync(s => s.SetProperty(c => c.HiddenAt, now), ct);
        }
        return Results.NoContent();
    }

    internal static async Task<IResult> Profile(Guid id, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        var me = OptionalUser(user);
        var u = await db.Users.FirstOrDefaultAsync(x => x.Id == id, ct);
        if (u is null) return Results.NotFound();
        var pulses = await ReadingPulse.ForUsersAsync(db, [id], clock.GetUtcNow().UtcDateTime, ct);
        var avatars = await AvatarVersionsAsync(db, [id], ct);
        var finished = await db.UserBooks.Where(b => b.UserId == id && b.Status == ShelfStatus.Read)
            .GroupBy(b => b.Edition.Work.Kind).Select(g => new { Kind = g.Key, Count = g.Count() })
            .ToListAsync(ct);
        var seconds = await db.ReadingSessions.Where(s => s.UserId == id)
            .SumAsync(s => (double?)(s.End - s.Start).TotalSeconds, ct) ?? 0;
        var since = clock.GetUtcNow().UtcDateTime.AddDays(-ReadingPulse.MaxDays);
        var recent = await db.ReadingSessions.Where(s => s.UserId == id && s.End >= since)
            .Select(s => new { s.Start, s.End, s.Pages }).ToListAsync(ct);
        var days = ReadingPulse.Days(new ReadingPulse.Goals(u.GoalMinutes, u.GoalPages, u.UtcOffsetMinutes),
            recent.Select(s => (s.Start, s.End, s.Pages)));
        var posts = await Visible(db, me).CountAsync(p => p.UserId == id, ct);
        var reading = await db.UserBooks.Where(b => b.UserId == id && b.Status == ShelfStatus.Reading)
            .OrderByDescending(b => b.UpdatedAt).Take(10)
            .Include(b => b.Edition).ThenInclude(e => e.Work)
            .ToListAsync(ct);
        return Results.Ok(new ProfileDto(u.Id, u.DisplayName, avatars.GetValueOrDefault(id), u.CreatedAt, pulses[id],
            finished.FirstOrDefault(f => f.Kind == CatalogKind.Book)?.Count ?? 0,
            finished.FirstOrDefault(f => f.Kind == CatalogKind.Comic)?.Count ?? 0,
            (int)(seconds / 60), posts, reading.Select(b => Book(b.Edition)).ToList(), days, me == id));
    }

    internal static async Task<IResult> UpdateProfile(ProfileUpdate update, ClaimsPrincipal user, LidoDb db, CancellationToken ct)
    {
        var u = await db.Users.FirstOrDefaultAsync(x => x.Id == user.UserId(), ct);
        if (u is null) return Results.NotFound();
        if (Clean(update.Name, 80) is { } name) u.DisplayName = name;
        if (update.GoalMinutes is { } m) u.GoalMinutes = Math.Clamp(m, 0, 24 * 60);
        if (update.GoalPages is { } p) u.GoalPages = Math.Clamp(p, 0, 5000);
        if (update.UtcOffsetMinutes is { } o) u.UtcOffsetMinutes = Math.Clamp(o, -14 * 60, 14 * 60);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    internal static async Task<IResult> UploadAvatar(HttpRequest request, ClaimsPrincipal user, LidoDb db, TimeProvider clock, CancellationToken ct)
    {
        if (request.ContentLength > SocialLimits.MaxAvatarBytes) return Problem("A foto está grande demais.");
        using var buffer = new MemoryStream();
        await request.Body.CopyToAsync(buffer, ct);
        var bytes = buffer.ToArray();
        if (bytes.Length > SocialLimits.MaxAvatarBytes) return Problem("A foto está grande demais.");
        // JPEG começa com FF D8 FF.
        if (bytes.Length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8 || bytes[2] != 0xFF) return Problem("Envie a foto em JPEG.");
        var me = user.UserId();
        var avatar = await db.Avatars.FindAsync([me], ct);
        if (avatar is null)
        {
            avatar = new UserAvatar { UserId = me };
            db.Avatars.Add(avatar);
        }
        avatar.Jpeg = bytes;
        avatar.UpdatedAt = clock.GetUtcNow().UtcDateTime;
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { avatarVersion = avatar.UpdatedAt.Ticks });
    }

    internal static async Task<IResult> DeleteAvatar(ClaimsPrincipal user, LidoDb db, CancellationToken ct)
    {
        var me = user.UserId();
        await db.Avatars.Where(a => a.UserId == me).ExecuteDeleteAsync(ct);
        return Results.NoContent();
    }

    internal static async Task<IResult> Avatar(Guid id, HttpResponse response, LidoDb db, CancellationToken ct)
    {
        var avatar = await db.Avatars.AsNoTracking().FirstOrDefaultAsync(a => a.UserId == id, ct);
        if (avatar is null) return Results.NotFound();
        // O app pede com ?v=<versão>, então pode guardar em cache à vontade.
        response.Headers.CacheControl = "public, max-age=31536000, immutable";
        return Results.File(avatar.Jpeg, "image/jpeg");
    }

    /// <summary>Posts que [me] pode ver: tira os escondidos por denúncias (menos os seus) e os que ele mesmo denunciou.</summary>
    private static IQueryable<Post> Visible(LidoDb db, Guid? me) =>
        db.Posts.Where(p => (p.HiddenAt == null || p.UserId == me) &&
            (me == null || !db.Reports.Any(r => r.ReporterId == me && r.TargetType == ReportTarget.Post && r.TargetId == p.Id)));

    private static async Task<List<PostDto>> ToDtosAsync(LidoDb db, List<Post> posts, Guid? me, TimeProvider clock, CancellationToken ct)
    {
        var ids = posts.Select(p => p.UserId).Distinct().ToList();
        var pulses = await ReadingPulse.ForUsersAsync(db, ids, clock.GetUtcNow().UtcDateTime, ct);
        var avatars = await AvatarVersionsAsync(db, ids, ct);
        return posts.Select(p => ToDto(p, pulses, avatars, me)).ToList();
    }

    private static PostDto ToDto(Post p, Dictionary<Guid, ReadingToday> pulses, Dictionary<Guid, long> avatars, Guid? me) =>
        new(p.Id, p.ClientId, Author(p.User, pulses, avatars), PostBook(p), p.Text, p.Quote, p.QuoteNote, p.QuoteLocation,
            p.CommentCount, p.CreatedAt, p.UserId == me);

    private static AuthorDto Author(User u, Dictionary<Guid, ReadingToday> pulses, Dictionary<Guid, long> avatars) =>
        new(u.Id, u.DisplayName, avatars.TryGetValue(u.Id, out var v) ? v : null,
            pulses.GetValueOrDefault(u.Id) ?? new ReadingToday(0, 0, u.GoalMinutes, u.GoalPages, 0));

    private static BookDto PostBook(Post p) =>
        new(p.EditionId, p.BookKind, p.BookTitle, p.BookAuthor, p.Edition is { } e ? e.CoverUrl ?? e.Work.CoverUrl : null);

    private static BookDto Book(Edition e) =>
        new(e.Id, e.Work.Kind, string.IsNullOrWhiteSpace(e.Title) ? e.Work.Title : e.Title, e.Work.Authors.FirstOrDefault(), e.CoverUrl ?? e.Work.CoverUrl);

    private static async Task<Dictionary<Guid, long>> AvatarVersionsAsync(LidoDb db, ICollection<Guid> ids, CancellationToken ct) =>
        (await db.Avatars.Where(a => ids.Contains(a.UserId)).Select(a => new { a.UserId, a.UpdatedAt }).ToListAsync(ct))
            .ToDictionary(a => a.UserId, a => a.UpdatedAt.Ticks);

    private static string? Clean(string? s, int max)
    {
        var t = s?.Trim();
        if (string.IsNullOrEmpty(t)) return null;
        return t.Length > max ? t[..max] : t;
    }

    private static IResult Problem(string detail) => Results.Problem(detail: detail, statusCode: StatusCodes.Status400BadRequest);

    private static DateTime Utc(DateTime d) => d.Kind switch
    {
        DateTimeKind.Utc => d,
        DateTimeKind.Local => d.ToUniversalTime(),
        _ => DateTime.SpecifyKind(d, DateTimeKind.Utc),
    };
}
