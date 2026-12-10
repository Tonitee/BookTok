using System.Net;
using System.Text.Json;

namespace BookTok.Api.Features.Catalog.Providers;

internal static class HttpClientJsonExtensions
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    /// <summary>GET + JSON, convertendo falhas de rede e HTTP em <see cref="CatalogSourceException"/>.</summary>
    public static async Task<T> GetFromJsonSafeAsync<T>(this HttpClient http, string url, string source, CancellationToken ct, bool allowNotFound = false)
    {
        HttpResponseMessage response;
        try
        {
            response = await http.GetAsync(url, ct);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException && !ct.IsCancellationRequested)
        {
            throw new CatalogSourceException($"{source} não respondeu.");
        }

        using (response)
        {
            if (allowNotFound && response.StatusCode == HttpStatusCode.NotFound) return default!;
            if (response.StatusCode == HttpStatusCode.TooManyRequests)
                throw new CatalogSourceException($"{source}: limite de requisições atingido. Tente de novo mais tarde.");
            if (!response.IsSuccessStatusCode)
                throw new CatalogSourceException($"{source} respondeu com erro {(int)response.StatusCode}.");

            try
            {
                return await response.Content.ReadFromJsonAsync<T>(Json, ct)
                    ?? throw new CatalogSourceException($"{source} devolveu uma resposta vazia.");
            }
            catch (JsonException)
            {
                throw new CatalogSourceException($"{source} devolveu uma resposta inválida.");
            }
        }
    }
}
