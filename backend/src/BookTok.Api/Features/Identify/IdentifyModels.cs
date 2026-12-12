using BookTok.Api.Features.Catalog;

namespace BookTok.Api.Features.Identify;

/// <summary>Pistas que o app tirou do arquivo. Nada do conteúdo do livro vem junto.</summary>
public sealed record IdentifyRequest
{
    public CatalogKind Kind { get; init; } = CatalogKind.Book;
    public IReadOnlyList<string> Isbns { get; init; } = [];
    public string? Title { get; init; }
    public string? Author { get; init; }
    public string? Series { get; init; }
    public string? Number { get; init; }
    public string? Publisher { get; init; }
    public int? Year { get; init; }
    public int? PageCount { get; init; }
    public string? Language { get; init; }
    public string? FileName { get; init; }
}

/// <summary>Uma edição do catálogo do Lido, com a obra a que pertence.</summary>
public sealed record MatchedEdition
{
    public required Guid EditionId { get; init; }
    public required Guid WorkId { get; init; }
    public required CatalogKind Kind { get; init; }
    public required string Title { get; init; }
    public required string WorkTitle { get; init; }
    public IReadOnlyList<string> Authors { get; init; } = [];
    public int? Year { get; init; }
    public string? Publisher { get; init; }
    public string? Isbn { get; init; }
    public string? IssueNumber { get; init; }
    public int? PageCount { get; init; }
    public string? CoverUrl { get; init; }
}

/// <summary>Um palpite. <see cref="Id"/> vai de volta em <c>/api/identify/confirm</c>.</summary>
public sealed record IdentifyCandidate
{
    /// <summary><c>lido:{workId}</c> (já no nosso catálogo) ou o id da fonte (<c>ol:OL82563W</c>, <c>cv:volume:4050</c>).</summary>
    public required string Id { get; init; }
    public required string Title { get; init; }
    public IReadOnlyList<string> Authors { get; init; } = [];
    public int? Year { get; init; }
    public string? Publisher { get; init; }
    public string? CoverUrl { get; init; }
    public required int Score { get; init; }
    public required string MatchedBy { get; init; }
}

/// <summary>
/// <see cref="Match"/> vem preenchido quando a confiança é alta (ISBN ou nota ≥ <see cref="IdentifyService.AutoMatchScore"/>).
/// Senão o app mostra <see cref="Candidates"/> e pergunta "É este livro?".
/// </summary>
public sealed record IdentifyResponse(MatchedEdition? Match, int Score, string? MatchedBy, IReadOnlyList<IdentifyCandidate> Candidates);

public sealed record ConfirmRequest
{
    public string? CandidateId { get; init; }
    public CatalogKind Kind { get; init; } = CatalogKind.Book;
    public string? Isbn { get; init; }
    public string? Number { get; init; }
    public int? PageCount { get; init; }
    public string? Language { get; init; }
}

/// <summary>Livro ou HQ cadastrado pelo usuário quando nenhuma fonte tem (como no Skoob).</summary>
public sealed record SubmitBookRequest
{
    public CatalogKind Kind { get; init; } = CatalogKind.Book;
    public string? Title { get; init; }
    public IReadOnlyList<string> Authors { get; init; } = [];
    public string? Isbn { get; init; }
    public string? Publisher { get; init; }
    public int? Year { get; init; }
    public int? PageCount { get; init; }
    public string? Language { get; init; }

    /// <summary>HQs: número da edição (a série vai em <see cref="Title"/>).</summary>
    public string? Number { get; init; }
}

public sealed record SubmitBookResponse(MatchedEdition Edition, bool AlreadyExisted);
