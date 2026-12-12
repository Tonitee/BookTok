using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Catalog.Providers;
using BookTok.Api.Features.Data;
using Microsoft.EntityFrameworkCore;

namespace BookTok.Api.Features.Identify;

/// <summary>
/// Liga um arquivo da biblioteca a uma edição do catálogo do Lido. Ordem das pistas:
/// ISBN (nosso banco → Open Library → BrasilAPI), depois título/autor (nosso banco +
/// busca nas fontes), com nota de 0 a 100. Tudo que é confirmado fica no nosso banco,
/// então o segundo leitor do mesmo livro não depende de API externa.
/// </summary>
public sealed class IdentifyService(
    LidoDb db,
    CatalogService catalog,
    OpenLibraryProvider openLibrary,
    BrasilApiIsbnClient brasilApi,
    ILogger<IdentifyService> logger)
{
    public const int AutoMatchScore = 85;
    public const int MaxCandidates = 5;
    private const string LidoPrefix = "lido:";

    public async Task<IdentifyResponse> IdentifyAsync(IdentifyRequest request, CancellationToken ct)
    {
        foreach (var isbn in request.Isbns.Select(Isbn.ToIsbn13).OfType<string>().Distinct().Take(3))
        {
            var byIsbn = await FindByIsbnAsync(isbn, request, ct);
            if (byIsbn is not null) return new IdentifyResponse(byIsbn, 100, "isbn", []);
        }

        var (title, author) = Clues(request);
        if (title.Length < 2) return new IdentifyResponse(null, 0, null, []);

        var candidates = new List<IdentifyCandidate>();
        candidates.AddRange(await LocalCandidatesAsync(request.Kind, title, author, request, ct));
        candidates.AddRange(await SourceCandidatesAsync(request.Kind, title, author, request, ct));

        // A mesma obra pode vir do nosso banco e da fonte: fica a de maior nota.
        var ranked = candidates
            .GroupBy(c => TextMatch.WorkKey(c.Title, c.Authors.FirstOrDefault()))
            .Select(g => g.OrderByDescending(c => c.Score).ThenBy(c => c.Id.StartsWith(LidoPrefix) ? 0 : 1).First())
            .OrderByDescending(c => c.Score)
            .Take(MaxCandidates)
            .ToList();

        var best = ranked.FirstOrDefault();
        var clearWinner = best is not null && best.Score >= AutoMatchScore && (ranked.Count < 2 || ranked[1].Score < best.Score || ranked[1].Id == best.Id);
        if (clearWinner)
        {
            var match = await ConfirmAsync(new ConfirmRequest
            {
                CandidateId = best!.Id,
                Kind = request.Kind,
                Number = request.Number,
                PageCount = request.PageCount,
                Language = request.Language,
            }, ct);
            if (match is not null) return new IdentifyResponse(match, best.Score, best.MatchedBy, ranked);
        }
        return new IdentifyResponse(null, best?.Score ?? 0, best?.MatchedBy, ranked);
    }

    /// <summary>O usuário escolheu (ou o servidor escolheu sozinho): grava obra e edição no nosso catálogo.</summary>
    public async Task<MatchedEdition?> ConfirmAsync(ConfirmRequest request, CancellationToken ct)
    {
        var isbn = Isbn.ToIsbn13(request.Isbn);
        if (isbn is not null)
        {
            var existing = await EditionByIsbnAsync(isbn, ct);
            if (existing is not null) return ToMatch(existing);
        }
        if (string.IsNullOrWhiteSpace(request.CandidateId)) return null;

        Work? work;
        if (request.CandidateId.StartsWith(LidoPrefix, StringComparison.Ordinal))
        {
            if (!Guid.TryParse(request.CandidateId[LidoPrefix.Length..], out var workId)) return null;
            work = await db.Works.FindAsync([workId], ct);
        }
        else
        {
            var item = await catalog.GetAsync(request.CandidateId, ct);
            if (item is null) return null;
            work = await UpsertWorkAsync(item, request.Kind, ct);
        }
        if (work is null) return null;

        var edition = await EditionForWorkAsync(work, isbn, NormalizeNumber(request.Number), ct);
        if (edition.PageCount is null && request.PageCount is > 0) edition.PageCount = request.PageCount;
        edition.Language ??= request.Language;
        await db.SaveChangesAsync(ct);
        return ToMatch(edition);
    }

    /// <summary>
    /// Cadastro manual. Se o ISBN (ou a mesma obra e número) já existe, devolve o que
    /// já está no catálogo em vez de duplicar.
    /// </summary>
    public async Task<SubmitBookResponse> SubmitAsync(SubmitBookRequest request, Guid userId, CancellationToken ct)
    {
        var isbn = Isbn.ToIsbn13(request.Isbn);
        if (isbn is not null && await EditionByIsbnAsync(isbn, ct) is { } byIsbn) return new SubmitBookResponse(ToMatch(byIsbn), true);

        var title = request.Title!.Trim();
        var authors = request.Authors.Select(a => a.Trim()).Where(a => a.Length > 0).Distinct().Take(10).ToList();
        var key = TextMatch.WorkKey(title, authors.FirstOrDefault());
        var work = await db.Works.FirstOrDefaultAsync(w => w.Kind == request.Kind && w.MatchKey == key, ct);
        var number = NormalizeNumber(request.Number);
        if (work is not null && isbn is null)
        {
            var same = await db.Editions.Include(e => e.Work)
                .FirstOrDefaultAsync(e => e.WorkId == work.Id && e.Isbn13 == null && e.IssueNumber == number, ct);
            if (same is not null) return new SubmitBookResponse(ToMatch(same), true);
        }

        work ??= db.Works.Add(new Work
        {
            Kind = request.Kind,
            Title = Truncate(title, 500),
            Authors = authors,
            Year = request.Year,
            Publisher = Clean(request.Publisher, 200),
            MatchKey = key,
            CreatedByUserId = userId,
        }).Entity;
        var edition = NewEdition(work, isbn, number is null ? work.Title : $"{work.Title} #{number}", number,
            Clean(request.Publisher, 200), request.Year, request.PageCount is > 0 and < 100_000 ? request.PageCount : null, Clean(request.Language, 20), null);
        edition.CreatedByUserId = userId;
        await db.SaveChangesAsync(ct);
        return new SubmitBookResponse(ToMatch(edition), false);
    }

    private static string? Clean(string? s, int max) => string.IsNullOrWhiteSpace(s) ? null : Truncate(s.Trim(), max);

    public async Task<MatchedEdition?> GetEditionAsync(Guid editionId, CancellationToken ct)
    {
        var edition = await db.Editions.Include(e => e.Work).FirstOrDefaultAsync(e => e.Id == editionId, ct);
        return edition is null ? null : ToMatch(edition);
    }

    private async Task<MatchedEdition?> FindByIsbnAsync(string isbn, IdentifyRequest request, CancellationToken ct)
    {
        var existing = await EditionByIsbnAsync(isbn, ct);
        if (existing is not null) return ToMatch(existing);

        try
        {
            var ol = await openLibrary.GetEditionByIsbnAsync(isbn, ct);
            if (ol is not null)
            {
                Work? work = null;
                if (ol.WorkId is not null)
                {
                    work = await WorkByExternalIdAsync("ol", ol.WorkId, ct);
                    if (work is null)
                    {
                        var item = await openLibrary.GetAsync(ol.WorkId, ct);
                        if (item is not null) work = await UpsertWorkAsync(item, request.Kind, ct);
                    }
                }
                work ??= await UpsertWorkAsync(ol.Title, request.Author is null ? [] : [request.Author], ol.Year, ol.Publisher, ol.CoverUrl, request.Kind, null, ct);
                var edition = NewEdition(work, isbn, ol.Title, NormalizeNumber(request.Number), ol.Publisher, ol.Year, ol.PageCount ?? request.PageCount, ol.Language ?? request.Language, ol.CoverUrl);
                if (ol.EditionId is not null) db.ExternalIds.Add(new ExternalId { Source = "ol-edition", Value = ol.EditionId, EditionId = edition.Id });
                await db.SaveChangesAsync(ct);
                return ToMatch(edition);
            }
        }
        catch (CatalogSourceException ex)
        {
            logger.LogInformation("Open Library sem resposta para ISBN {Isbn}: {Message}", isbn, ex.Message);
        }

        try
        {
            var br = await brasilApi.GetAsync(isbn, ct);
            if (br is not null)
            {
                var work = await UpsertWorkAsync(br.Title, br.Authors, br.Year, br.Publisher, br.CoverUrl, request.Kind, null, ct);
                var edition = NewEdition(work, isbn, br.Title, NormalizeNumber(request.Number), br.Publisher, br.Year, br.PageCount ?? request.PageCount, request.Language ?? "por", br.CoverUrl);
                await db.SaveChangesAsync(ct);
                return ToMatch(edition);
            }
        }
        catch (CatalogSourceException ex)
        {
            logger.LogInformation("BrasilAPI sem resposta para ISBN {Isbn}: {Message}", isbn, ex.Message);
        }
        return null;
    }

    private async Task<List<IdentifyCandidate>> LocalCandidatesAsync(CatalogKind kind, string title, string? author, IdentifyRequest request, CancellationToken ct)
    {
        var prefix = string.Join(' ', TextMatch.Tokens(title));
        if (prefix.Length == 0) return [];
        var works = await db.Works
            .Where(w => w.Kind == kind && w.MatchKey.StartsWith(prefix))
            .OrderBy(w => w.CreatedAt)
            .Take(MaxCandidates)
            .ToListAsync(ct);
        return works.Select(w => new IdentifyCandidate
        {
            Id = LidoPrefix + w.Id,
            Title = w.Title,
            Authors = w.Authors,
            Year = w.Year,
            Publisher = w.Publisher,
            CoverUrl = w.CoverUrl,
            Score = Score(title, author, request, w.Title, w.Authors, w.Year, null, isTopResult: false),
            MatchedBy = "title",
        }).ToList();
    }

    private async Task<List<IdentifyCandidate>> SourceCandidatesAsync(CatalogKind kind, string title, string? author, IdentifyRequest request, CancellationToken ct)
    {
        // Livros: só Open Library (dados CC0, podemos guardar). HQs: a fonte de quadrinhos configurada.
        var source = kind == CatalogKind.Comic && catalog.Providers.Any(p => p.IdPrefix == "cv") ? "cv" : "ol";
        var query = author is null || kind == CatalogKind.Comic ? title : $"{title} {author}";
        var result = await catalog.SearchAsync(query, kind, 1, source, ct);
        if (result.Items.Count == 0 && author is not null && kind == CatalogKind.Book)
            result = await catalog.SearchAsync(title, kind, 1, source, ct);
        return result.Items.Take(8).Select((item, index) => new IdentifyCandidate
        {
            Id = item.Id,
            Title = item.Title,
            Authors = item.Authors,
            Year = item.Year,
            Publisher = item.Publisher,
            CoverUrl = item.ThumbnailUrl ?? item.CoverUrl,
            Score = Score(title, author, request, item.Title, item.Authors, item.Year, item.PageCount, isTopResult: index == 0, item.Subtitle),
            MatchedBy = "title",
        }).ToList();
    }

    /// <summary>
    /// Com autor: 55 título + 35 autor + 10 se é o primeiro resultado da fonte.
    /// Sem autor: no máximo 80, para sempre perguntar ao usuário.
    /// </summary>
    internal static int Score(string title, string? author, IdentifyRequest request, string candidateTitle, IReadOnlyList<string> candidateAuthors,
        int? candidateYear, int? candidatePages, bool isTopResult, string? candidateSubtitle = null)
    {
        var t = TextMatch.TitleSimilarity(title, candidateTitle);
        if (candidateSubtitle is not null) t = Math.Max(t, TextMatch.TitleSimilarity(title, $"{candidateTitle} {candidateSubtitle}"));
        double score;
        if (author is not null && candidateAuthors.Count > 0)
            score = 55 * t + 35 * TextMatch.AuthorSimilarity([author], candidateAuthors) + (isTopResult ? 10 : 0);
        else
            score = Math.Min(80, 75 * t + (isTopResult ? 5 : 0));
        if (request.Year is { } y && candidateYear is { } cy && Math.Abs(y - cy) <= 1 && request.Kind == CatalogKind.Comic) score += 5;
        if (request.PageCount is > 0 and var p && candidatePages is > 0 and var cp && Math.Abs(p - cp) > 0.25 * Math.Max(p, cp)) score -= 10;
        return (int)Math.Round(Math.Clamp(score, 0, 100));
    }

    private static (string Title, string? Author) Clues(IdentifyRequest r)
    {
        var (fileTitle, fileAuthor) = r.FileName is null ? ("", null) : TextMatch.FromFileName(r.FileName);
        var title = r.Kind == CatalogKind.Comic && !string.IsNullOrWhiteSpace(r.Series) ? r.Series! : r.Title;
        if (string.IsNullOrWhiteSpace(title)) title = fileTitle;
        var author = string.IsNullOrWhiteSpace(r.Author) ? fileAuthor : r.Author;
        return (title!.Trim(), string.IsNullOrWhiteSpace(author) ? null : author.Trim());
    }

    private Task<Edition?> EditionByIsbnAsync(string isbn, CancellationToken ct) =>
        db.Editions.Include(e => e.Work).FirstOrDefaultAsync(e => e.Isbn13 == isbn, ct);

    private async Task<Work?> WorkByExternalIdAsync(string source, string value, CancellationToken ct)
    {
        var workId = await db.ExternalIds.Where(x => x.Source == source && x.Value == value && x.WorkId != null).Select(x => x.WorkId).FirstOrDefaultAsync(ct);
        return workId is null ? null : await db.Works.FindAsync([workId], ct);
    }

    private async Task<Work> UpsertWorkAsync(CatalogItem item, CatalogKind kind, CancellationToken ct)
    {
        var separator = item.Id.IndexOf(':');
        var source = item.Id[..separator];
        var value = item.Id[(separator + 1)..];
        var work = await WorkByExternalIdAsync(source, value, ct);
        if (work is not null) return work;
        return await UpsertWorkAsync(item.Title, item.Authors, item.Year, item.Publisher, item.CoverUrl, kind, (source, value), ct);
    }

    private async Task<Work> UpsertWorkAsync(string title, IReadOnlyList<string> authors, int? year, string? publisher, string? coverUrl,
        CatalogKind kind, (string Source, string Value)? external, CancellationToken ct)
    {
        var key = TextMatch.WorkKey(title, authors.FirstOrDefault());
        var work = await db.Works.FirstOrDefaultAsync(w => w.Kind == kind && w.MatchKey == key, ct);
        if (work is null)
        {
            work = new Work
            {
                Kind = kind,
                Title = Truncate(title, 500),
                Authors = authors.Take(10).ToList(),
                Year = year,
                Publisher = publisher,
                CoverUrl = coverUrl,
                MatchKey = key,
            };
            db.Works.Add(work);
        }
        else
        {
            work.CoverUrl ??= coverUrl;
            work.Year ??= year;
        }
        if (external is { } ext && !await db.ExternalIds.AnyAsync(x => x.Source == ext.Source && x.Value == ext.Value, ct))
            db.ExternalIds.Add(new ExternalId { Source = ext.Source, Value = ext.Value, WorkId = work.Id });
        return work;
    }

    private async Task<Edition> EditionForWorkAsync(Work work, string? isbn, string? number, CancellationToken ct)
    {
        // Sem ISBN, cada obra (ou número de HQ) tem uma edição "genérica" compartilhada.
        if (isbn is null)
        {
            var generic = await db.Editions.Include(e => e.Work)
                .FirstOrDefaultAsync(e => e.WorkId == work.Id && e.Isbn13 == null && e.IssueNumber == number, ct);
            if (generic is not null) return generic;
        }
        return NewEdition(work, isbn, number is null ? work.Title : $"{work.Title} #{number}", number, work.Publisher, work.Year, null, null, work.CoverUrl);
    }

    private Edition NewEdition(Work work, string? isbn, string title, string? number, string? publisher, int? year, int? pages, string? language, string? coverUrl)
    {
        var edition = new Edition
        {
            Work = work,
            WorkId = work.Id,
            Isbn13 = isbn,
            Title = Truncate(title, 500),
            IssueNumber = number,
            Publisher = publisher,
            Year = year,
            PageCount = pages,
            Language = language,
            CoverUrl = coverUrl ?? work.CoverUrl,
        };
        work.CoverUrl ??= coverUrl;
        db.Editions.Add(edition);
        return edition;
    }

    private static string? NormalizeNumber(string? number)
    {
        var n = number?.Trim().TrimStart('#').TrimStart('0');
        if (number is not null && n == "" && number.Contains('0')) n = "0";
        return string.IsNullOrEmpty(n) ? null : Truncate(n, 20);
    }

    private static string Truncate(string s, int max) => s.Length > max ? s[..max] : s;

    internal static MatchedEdition ToMatch(Edition e) => new()
    {
        EditionId = e.Id,
        WorkId = e.WorkId,
        Kind = e.Work.Kind,
        Title = e.Title,
        WorkTitle = e.Work.Title,
        Authors = e.Work.Authors,
        Year = e.Year ?? e.Work.Year,
        Publisher = e.Publisher ?? e.Work.Publisher,
        Isbn = e.Isbn13,
        IssueNumber = e.IssueNumber,
        PageCount = e.PageCount,
        CoverUrl = e.CoverUrl ?? e.Work.CoverUrl,
    };
}
