namespace BookTok.Api.Features.Catalog;

/// <summary>
/// Configuração do catálogo (seção <c>Catalog</c>). Chaves vão em user-secrets ou
/// variáveis de ambiente, ex.: <c>Catalog__ComicVine__ApiKey</c>.
/// </summary>
public sealed class CatalogOptions
{
    public const string Section = "Catalog";

    /// <summary>User-Agent enviado às APIs (a Comic Vine exige um próprio).</summary>
    public string UserAgent { get; set; } = "BookTok/0.1 (app pessoal de leitura)";

    public int CacheMinutes { get; set; } = 30;

    public ApiKeyOptions GoogleBooks { get; set; } = new();
    public ApiKeyOptions ComicVine { get; set; } = new();

    public sealed class ApiKeyOptions
    {
        public string? ApiKey { get; set; }
    }
}
