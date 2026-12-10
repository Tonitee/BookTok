using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Options;

namespace BookTok.Api.Features.Catalog.Providers;

/// <summary>
/// Comic Vine (comicvine.gamespot.com/api). Exige chave gratuita
/// (https://comicvine.gamespot.com/api/) e limita a cerca de 200 requisições
/// por hora por recurso.
/// </summary>
public sealed partial class ComicVineProvider(HttpClient http, IOptions<CatalogOptions> options) : ICatalogProvider
{
    public const string HttpClientName = "comicvine";
    public string Source => "Comic Vine";
    public string IdPrefix => "cv";

    private const string VolumeFields =
        "id,name,start_year,publisher,count_of_issues,deck,description,image,site_detail_url";

    public bool Supports(CatalogKind kind) => kind == CatalogKind.Comic;

    private string ApiKey => string.IsNullOrWhiteSpace(options.Value.ComicVine.ApiKey)
        ? throw new CatalogSourceException(
            "Comic Vine precisa de uma chave de API gratuita. Configure Catalog:ComicVine:ApiKey no backend.")
        : options.Value.ComicVine.ApiKey!;

    public async Task<IReadOnlyList<CatalogItem>> SearchAsync(string query, CatalogKind kind, int page, int pageSize, CancellationToken ct)
    {
        var url = $"search/?api_key={ApiKey}&format=json&resources=volume&query={Uri.EscapeDataString(query)}" +
                  $"&field_list={VolumeFields}&limit={pageSize}&page={page}";
        var response = await http.GetFromJsonSafeAsync<ListResponse>(url, Source, ct);
        EnsureOk(response.StatusCode, response.Error);
        return (response.Results ?? []).Where(r => !string.IsNullOrWhiteSpace(r.Name)).Select(Map).ToList();
    }

    public async Task<CatalogItem?> GetAsync(string id, CancellationToken ct)
    {
        // Formato do id: "volume:4050".
        var match = IdRegex().Match(id);
        if (!match.Success) return null;
        var url = $"volume/4050-{match.Groups[1].Value}/?api_key={ApiKey}&format=json&field_list={VolumeFields}";
        var response = await http.GetFromJsonSafeAsync<SingleResponse>(url, Source, ct, allowNotFound: true);
        if (response is null || response.StatusCode == 101) return null;
        EnsureOk(response.StatusCode, response.Error);
        return response.Results is null ? null : Map(response.Results);
    }

    private void EnsureOk(int statusCode, string? error)
    {
        switch (statusCode)
        {
            case 1:
                return;
            case 100:
                throw new CatalogSourceException("Comic Vine recusou a chave de API.");
            case 107:
                throw new CatalogSourceException("Comic Vine: limite de requisições atingido. Tente de novo mais tarde.");
            default:
                throw new CatalogSourceException($"Comic Vine: {error ?? "erro desconhecido"}.");
        }
    }

    private CatalogItem Map(VolumeResult r) => new()
    {
        Id = $"{IdPrefix}:volume:{r.Id}",
        Source = Source,
        Kind = CatalogKind.Comic,
        Title = r.Name!,
        Year = int.TryParse(r.StartYear, out var y) ? y : null,
        Publisher = r.Publisher?.Name,
        Description = string.IsNullOrWhiteSpace(r.Description) ? r.Deck : r.Description,
        IssueCount = r.CountOfIssues,
        CoverUrl = r.Image?.SuperUrl ?? r.Image?.OriginalUrl ?? r.Image?.MediumUrl,
        ThumbnailUrl = r.Image?.MediumUrl ?? r.Image?.ThumbUrl,
        ExternalUrl = r.SiteDetailUrl,
    };

    [GeneratedRegex("^volume:(\\d+)$")]
    private static partial Regex IdRegex();

    private sealed record ListResponse(
        [property: JsonPropertyName("status_code")] int StatusCode,
        [property: JsonPropertyName("error")] string? Error,
        [property: JsonPropertyName("results")] List<VolumeResult>? Results);

    private sealed record SingleResponse(
        [property: JsonPropertyName("status_code")] int StatusCode,
        [property: JsonPropertyName("error")] string? Error,
        [property: JsonPropertyName("results")] VolumeResult? Results);

    private sealed record VolumeResult(
        [property: JsonPropertyName("id")] long Id,
        [property: JsonPropertyName("name")] string? Name,
        [property: JsonPropertyName("start_year")] string? StartYear,
        [property: JsonPropertyName("publisher")] NamedRef? Publisher,
        [property: JsonPropertyName("count_of_issues")] int? CountOfIssues,
        [property: JsonPropertyName("deck")] string? Deck,
        [property: JsonPropertyName("description")] string? Description,
        [property: JsonPropertyName("image")] ImageRef? Image,
        [property: JsonPropertyName("site_detail_url")] string? SiteDetailUrl);

    private sealed record NamedRef([property: JsonPropertyName("name")] string? Name);

    private sealed record ImageRef(
        [property: JsonPropertyName("thumb_url")] string? ThumbUrl,
        [property: JsonPropertyName("medium_url")] string? MediumUrl,
        [property: JsonPropertyName("super_url")] string? SuperUrl,
        [property: JsonPropertyName("original_url")] string? OriginalUrl);
}
