namespace BookTok.Api.Features.Catalog;

public interface ICatalogProvider
{
    /// <summary>Nome curto da fonte, também usado como prefixo do id.</summary>
    string Source { get; }

    /// <summary>Prefixo usado nos ids (ex.: <c>ol</c>).</summary>
    string IdPrefix { get; }

    bool Supports(CatalogKind kind);

    Task<IReadOnlyList<CatalogItem>> SearchAsync(string query, CatalogKind kind, int page, int pageSize, CancellationToken ct);

    /// <summary>Detalhes pelo id sem o prefixo. Retorna null se não existir.</summary>
    Task<CatalogItem?> GetAsync(string id, CancellationToken ct);
}
