using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Options;

namespace BookTok.Api.Features.Catalog.Providers;

/// <summary>Google Books (googleapis.com/books/v1). Chave opcional, aumenta a cota.</summary>
public sealed partial class GoogleBooksProvider(HttpClient http, IOptions<CatalogOptions> options) : ICatalogProvider
{
    public const string HttpClientName = "googlebooks";
    public string Source => "Google Books";
    public string IdPrefix => "gb";

    public bool Supports(CatalogKind kind) => true;

    private string KeyParam => string.IsNullOrWhiteSpace(options.Value.GoogleBooks.ApiKey)
        ? ""
        : $"&key={Uri.EscapeDataString(options.Value.GoogleBooks.ApiKey!)}";

    public async Task<IReadOnlyList<CatalogItem>> SearchAsync(string query, CatalogKind kind, int page, int pageSize, CancellationToken ct)
    {
        var q = kind == CatalogKind.Comic ? $"{query} subject:comics" : query;
        var start = (page - 1) * pageSize;
        var url = $"volumes?q={Uri.EscapeDataString(q)}&startIndex={start}&maxResults={Math.Min(pageSize, 40)}&printType=books{KeyParam}";
        var response = await http.GetFromJsonSafeAsync<VolumesResponse>(url, Source, ct);
        return (response.Items ?? [])
            .Where(v => !string.IsNullOrWhiteSpace(v.VolumeInfo?.Title))
            .Select(v => Map(v, kind))
            .ToList();
    }

    public async Task<CatalogItem?> GetAsync(string id, CancellationToken ct)
    {
        if (!IdRegex().IsMatch(id)) return null;
        var volume = await http.GetFromJsonSafeAsync<Volume>($"volumes/{id}?{KeyParam.TrimStart('&')}", Source, ct, allowNotFound: true);
        if (volume?.VolumeInfo?.Title is null) return null;
        var categories = volume.VolumeInfo.Categories ?? [];
        var kind = categories.Any(c => c.Contains("Comics", StringComparison.OrdinalIgnoreCase)) ? CatalogKind.Comic : CatalogKind.Book;
        return Map(volume, kind);
    }

    private CatalogItem Map(Volume v, CatalogKind kind)
    {
        var info = v.VolumeInfo!;
        var thumb = Https(info.ImageLinks?.Thumbnail ?? info.ImageLinks?.SmallThumbnail);
        return new CatalogItem
        {
            Id = $"{IdPrefix}:{v.Id}",
            Source = Source,
            Kind = kind,
            Title = info.Title!,
            Subtitle = info.Subtitle,
            Authors = info.Authors ?? [],
            Year = info.PublishedDate is { Length: >= 4 } d && int.TryParse(d[..4], out var y) ? y : null,
            Publisher = info.Publisher,
            Description = info.Description,
            PageCount = info.PageCount is > 0 ? info.PageCount : null,
            Categories = info.Categories ?? [],
            Language = info.Language,
            Isbn = info.IndustryIdentifiers?.FirstOrDefault(i => i.Type == "ISBN_13")?.Identifier
                   ?? info.IndustryIdentifiers?.FirstOrDefault(i => i.Type == "ISBN_10")?.Identifier,
            // A miniatura "zoom=1" é pequena; zoom=0 costuma trazer a capa maior.
            CoverUrl = Https(info.ImageLinks?.Large ?? info.ImageLinks?.Medium) ?? thumb?.Replace("zoom=1", "zoom=0"),
            ThumbnailUrl = thumb,
            ExternalUrl = info.InfoLink ?? $"https://books.google.com/books?id={v.Id}",
        };
    }

    private static string? Https(string? url) =>
        url?.Replace("http://", "https://", StringComparison.Ordinal).Replace("&edge=curl", "", StringComparison.Ordinal);

    [GeneratedRegex("^[A-Za-z0-9_-]+$")]
    private static partial Regex IdRegex();

    private sealed record VolumesResponse([property: JsonPropertyName("items")] List<Volume>? Items);

    private sealed record Volume(
        [property: JsonPropertyName("id")] string Id,
        [property: JsonPropertyName("volumeInfo")] VolumeInfo? VolumeInfo);

    private sealed record VolumeInfo(
        [property: JsonPropertyName("title")] string? Title,
        [property: JsonPropertyName("subtitle")] string? Subtitle,
        [property: JsonPropertyName("authors")] List<string>? Authors,
        [property: JsonPropertyName("publisher")] string? Publisher,
        [property: JsonPropertyName("publishedDate")] string? PublishedDate,
        [property: JsonPropertyName("description")] string? Description,
        [property: JsonPropertyName("pageCount")] int? PageCount,
        [property: JsonPropertyName("categories")] List<string>? Categories,
        [property: JsonPropertyName("language")] string? Language,
        [property: JsonPropertyName("industryIdentifiers")] List<IndustryId>? IndustryIdentifiers,
        [property: JsonPropertyName("imageLinks")] ImageLinks? ImageLinks,
        [property: JsonPropertyName("infoLink")] string? InfoLink);

    private sealed record IndustryId(
        [property: JsonPropertyName("type")] string Type,
        [property: JsonPropertyName("identifier")] string Identifier);

    private sealed record ImageLinks(
        [property: JsonPropertyName("smallThumbnail")] string? SmallThumbnail,
        [property: JsonPropertyName("thumbnail")] string? Thumbnail,
        [property: JsonPropertyName("medium")] string? Medium,
        [property: JsonPropertyName("large")] string? Large);
}
