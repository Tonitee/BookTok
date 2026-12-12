using System.Text.Json;
using System.Text.Json.Serialization;

namespace BookTok.Api.Features.Catalog.Providers;

/// <summary>Open Library (openlibrary.org). Sem chave de API.</summary>
public sealed class OpenLibraryProvider(HttpClient http) : ICatalogProvider
{
    public const string HttpClientName = "openlibrary";
    public string Source => "Open Library";
    public string IdPrefix => "ol";

    private const string SearchFields =
        "key,title,subtitle,author_name,first_publish_year,cover_i,publisher,number_of_pages_median,subject,language,isbn,edition_count";

    public bool Supports(CatalogKind kind) => true;

    public async Task<IReadOnlyList<CatalogItem>> SearchAsync(string query, CatalogKind kind, int page, int pageSize, CancellationToken ct)
    {
        // Para quadrinhos, restringe a assuntos de HQ.
        var q = kind == CatalogKind.Comic ? $"{query} subject:(comics OR \"graphic novels\" OR manga)" : query;
        var url = $"search.json?q={Uri.EscapeDataString(q)}&fields={SearchFields}&limit={pageSize}&page={page}";
        var response = await http.GetFromJsonSafeAsync<SearchResponse>(url, Source, ct);
        return response.Docs.Where(d => !string.IsNullOrWhiteSpace(d.Title)).Select(d => Map(d, kind)).ToList();
    }

    public async Task<CatalogItem?> GetAsync(string id, CancellationToken ct)
    {
        if (!System.Text.RegularExpressions.Regex.IsMatch(id, "^OL\\d+[WM]$")) return null;
        var work = await http.GetFromJsonSafeAsync<Work>($"works/{id}.json", Source, ct, allowNotFound: true);
        if (work is null) return null;

        var authors = new List<string>();
        foreach (var authorKey in work.Authors.Select(a => a.Author?.Key).OfType<string>().Take(5))
        {
            var author = await http.GetFromJsonSafeAsync<Author>($"{authorKey.TrimStart('/')}.json", Source, ct, allowNotFound: true);
            if (!string.IsNullOrWhiteSpace(author?.Name)) authors.Add(author.Name);
        }

        var coverId = work.Covers.FirstOrDefault(c => c > 0);
        return new CatalogItem
        {
            Id = $"{IdPrefix}:{id}",
            Source = Source,
            Kind = work.Subjects.Any(IsComicSubject) ? CatalogKind.Comic : CatalogKind.Book,
            Title = work.Title ?? "(sem título)",
            Subtitle = work.Subtitle,
            Authors = authors,
            Year = ParseYear(work.FirstPublishDate),
            Description = work.Description?.Text,
            Categories = work.Subjects.Take(8).ToList(),
            CoverUrl = coverId > 0 ? CoverUrl(coverId, "L") : null,
            ThumbnailUrl = coverId > 0 ? CoverUrl(coverId, "M") : null,
            ExternalUrl = $"https://openlibrary.org/works/{id}",
        };
    }

    /// <summary>Edição pelo ISBN (<c>/isbn/{isbn}.json</c>), com o id da obra a que pertence. Null se não existir.</summary>
    public async Task<IsbnEdition?> GetEditionByIsbnAsync(string isbn13, CancellationToken ct)
    {
        var e = await http.GetFromJsonSafeAsync<EditionJson>($"isbn/{isbn13}.json", Source, ct, allowNotFound: true);
        if (e is null || string.IsNullOrWhiteSpace(e.Title)) return null;
        var workId = e.Works.Select(w => w.Key?.Split('/').Last()).FirstOrDefault(k => k is not null);
        var coverId = e.Covers.FirstOrDefault(c => c > 0);
        return new IsbnEdition(
            Title: e.Subtitle is { Length: > 0 } sub ? $"{e.Title}: {sub}" : e.Title,
            Publisher: e.Publishers.FirstOrDefault(),
            Year: ParseYear(e.PublishDate),
            PageCount: e.NumberOfPages,
            Language: e.Languages.Select(l => l.Key?.Split('/').Last()).FirstOrDefault(),
            CoverUrl: coverId > 0 ? CoverUrl(coverId, "L") : null,
            EditionId: e.Key?.Split('/').Last(),
            WorkId: workId);
    }

    public sealed record IsbnEdition(
        string Title, string? Publisher, int? Year, int? PageCount, string? Language, string? CoverUrl, string? EditionId, string? WorkId);

    private sealed record EditionJson(
        [property: JsonPropertyName("key")] string? Key,
        [property: JsonPropertyName("title")] string? Title,
        [property: JsonPropertyName("subtitle")] string? Subtitle,
        [property: JsonPropertyName("publish_date")] string? PublishDate,
        [property: JsonPropertyName("number_of_pages")] int? NumberOfPages)
    {
        [JsonPropertyName("publishers")] public List<string> Publishers { get; init; } = [];
        [JsonPropertyName("covers")] public List<long> Covers { get; init; } = [];
        [JsonPropertyName("works")] public List<KeyRef> Works { get; init; } = [];
        [JsonPropertyName("languages")] public List<KeyRef> Languages { get; init; } = [];
    }

    private CatalogItem Map(Doc d, CatalogKind kind) => new()
    {
        Id = $"{IdPrefix}:{d.Key?.Split('/').Last()}",
        Source = Source,
        Kind = kind,
        Title = d.Title!,
        Subtitle = d.Subtitle,
        Authors = d.AuthorName ?? [],
        Year = d.FirstPublishYear,
        Publisher = d.Publisher?.FirstOrDefault(),
        PageCount = d.NumberOfPagesMedian,
        Categories = d.Subject?.Take(5).ToList() ?? [],
        Language = d.Language?.FirstOrDefault(),
        Isbn = d.Isbn?.FirstOrDefault(i => i.Length == 13) ?? d.Isbn?.FirstOrDefault(),
        CoverUrl = d.CoverI is > 0 ? CoverUrl(d.CoverI.Value, "L") : null,
        ThumbnailUrl = d.CoverI is > 0 ? CoverUrl(d.CoverI.Value, "M") : null,
        ExternalUrl = d.Key is null ? null : $"https://openlibrary.org{d.Key}",
    };

    private static string CoverUrl(long id, string size) => $"https://covers.openlibrary.org/b/id/{id}-{size}.jpg";

    private static bool IsComicSubject(string s) =>
        s.Contains("comic", StringComparison.OrdinalIgnoreCase) ||
        s.Contains("graphic novel", StringComparison.OrdinalIgnoreCase) ||
        s.Contains("manga", StringComparison.OrdinalIgnoreCase);

    private static int? ParseYear(string? date)
    {
        if (date is null) return null;
        var m = System.Text.RegularExpressions.Regex.Match(date, "\\d{4}");
        return m.Success ? int.Parse(m.Value) : null;
    }

    private sealed record SearchResponse([property: JsonPropertyName("docs")] List<Doc> Docs);

    private sealed record Doc(
        [property: JsonPropertyName("key")] string? Key,
        [property: JsonPropertyName("title")] string? Title,
        [property: JsonPropertyName("subtitle")] string? Subtitle,
        [property: JsonPropertyName("author_name")] List<string>? AuthorName,
        [property: JsonPropertyName("first_publish_year")] int? FirstPublishYear,
        [property: JsonPropertyName("cover_i")] long? CoverI,
        [property: JsonPropertyName("publisher")] List<string>? Publisher,
        [property: JsonPropertyName("number_of_pages_median")] int? NumberOfPagesMedian,
        [property: JsonPropertyName("subject")] List<string>? Subject,
        [property: JsonPropertyName("language")] List<string>? Language,
        [property: JsonPropertyName("isbn")] List<string>? Isbn);

    private sealed record Work(
        [property: JsonPropertyName("title")] string? Title,
        [property: JsonPropertyName("subtitle")] string? Subtitle,
        [property: JsonPropertyName("description")] TextOrValue? Description,
        [property: JsonPropertyName("first_publish_date")] string? FirstPublishDate)
    {
        [JsonPropertyName("covers")] public List<long> Covers { get; init; } = [];
        [JsonPropertyName("subjects")] public List<string> Subjects { get; init; } = [];
        [JsonPropertyName("authors")] public List<WorkAuthor> Authors { get; init; } = [];
    }

    private sealed record WorkAuthor([property: JsonPropertyName("author")] KeyRef? Author);
    private sealed record KeyRef([property: JsonPropertyName("key")] string? Key);
    private sealed record Author([property: JsonPropertyName("name")] string? Name);

    /// <summary>A Open Library usa ora string, ora <c>{"type": ..., "value": ...}</c>.</summary>
    [JsonConverter(typeof(TextOrValueConverter))]
    private sealed record TextOrValue(string? Text);

    private sealed class TextOrValueConverter : JsonConverter<TextOrValue>
    {
        public override TextOrValue? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
        {
            using var doc = JsonDocument.ParseValue(ref reader);
            return doc.RootElement.ValueKind switch
            {
                JsonValueKind.String => new TextOrValue(doc.RootElement.GetString()),
                JsonValueKind.Object when doc.RootElement.TryGetProperty("value", out var v) => new TextOrValue(v.GetString()),
                _ => null,
            };
        }

        public override void Write(Utf8JsonWriter writer, TextOrValue value, JsonSerializerOptions options) =>
            writer.WriteStringValue(value.Text);
    }
}
