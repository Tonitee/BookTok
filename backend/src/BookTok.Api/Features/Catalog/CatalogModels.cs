using System.Text.Json.Serialization;

namespace BookTok.Api.Features.Catalog;

public enum CatalogKind
{
    Book,
    Comic,
}

/// <summary>Item do catálogo, já normalizado entre as fontes. Só informações e capa.</summary>
public sealed record CatalogItem
{
    /// <summary>Identificador com prefixo da fonte: <c>ol:OL45883W</c>, <c>gb:abc123</c>, <c>cv:volume:4050</c>.</summary>
    public required string Id { get; init; }
    public required string Source { get; init; }
    public required CatalogKind Kind { get; init; }
    public required string Title { get; init; }
    public string? Subtitle { get; init; }
    public IReadOnlyList<string> Authors { get; init; } = [];
    public int? Year { get; init; }
    public string? Publisher { get; init; }
    public string? Description { get; init; }
    public int? PageCount { get; init; }
    public int? IssueCount { get; init; }
    public IReadOnlyList<string> Categories { get; init; } = [];
    public string? Language { get; init; }
    public string? Isbn { get; init; }
    public string? CoverUrl { get; init; }
    public string? ThumbnailUrl { get; init; }
    public string? ExternalUrl { get; init; }
}

/// <summary>Situação de cada fonte numa busca (ex.: sem chave de API, fora do ar).</summary>
public sealed record CatalogSourceStatus(string Source, bool Ok, string? Message = null);

public sealed record CatalogSearchResponse(
    string Query,
    CatalogKind Kind,
    int Page,
    IReadOnlyList<CatalogItem> Items,
    IReadOnlyList<CatalogSourceStatus> Sources);

/// <summary>Erro esperado de uma fonte (chave ausente, limite, resposta inválida).</summary>
public sealed class CatalogSourceException(string message) : Exception(message);
