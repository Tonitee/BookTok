using System.Text.Json.Serialization;
using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Catalog.Providers;

namespace BookTok.Api.Features.Identify;

/// <summary>
/// ISBN de edições brasileiras pela BrasilAPI (que consulta CBL, Mercado Editorial,
/// Open Library e Google Books). Só é usada quando a Open Library não conhece o ISBN.
/// Termos de reuso dos dados da CBL/Mercado Editorial ainda a verificar antes dos planos pagos.
/// </summary>
public sealed class BrasilApiIsbnClient(HttpClient http)
{
    public const string HttpClientName = "brasilapi";
    private const string Source = "BrasilAPI";

    public async Task<BookByIsbn?> GetAsync(string isbn13, CancellationToken ct)
    {
        var r = await http.GetFromJsonSafeAsync<Response>($"api/isbn/v1/{isbn13}", Source, ct, allowNotFound: true);
        if (r is null || string.IsNullOrWhiteSpace(r.Title)) return null;
        return new BookByIsbn(
            Title: r.Subtitle is { Length: > 0 } sub ? $"{r.Title}: {sub}" : r.Title,
            Authors: r.Authors ?? [],
            Publisher: r.Publisher,
            Year: r.Year,
            PageCount: r.PageCount,
            CoverUrl: r.CoverUrl);
    }

    public sealed record BookByIsbn(string Title, IReadOnlyList<string> Authors, string? Publisher, int? Year, int? PageCount, string? CoverUrl);

    private sealed record Response(
        [property: JsonPropertyName("title")] string? Title,
        [property: JsonPropertyName("subtitle")] string? Subtitle,
        [property: JsonPropertyName("authors")] List<string>? Authors,
        [property: JsonPropertyName("publisher")] string? Publisher,
        [property: JsonPropertyName("year")] int? Year,
        [property: JsonPropertyName("page_count")] int? PageCount,
        [property: JsonPropertyName("cover_url")] string? CoverUrl);
}
