using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace BookTok.Api.Features.Catalog;

/// <summary>Consulta as fontes em paralelo, junta e remove duplicados, com cache.</summary>
public sealed partial class CatalogService(
    IEnumerable<ICatalogProvider> providers,
    IMemoryCache cache,
    IOptions<CatalogOptions> options,
    ILogger<CatalogService> logger)
{
    public const int PageSize = 20;

    public IReadOnlyList<ICatalogProvider> Providers { get; } = providers.ToList();

    public async Task<CatalogSearchResponse> SearchAsync(string query, CatalogKind kind, int page, string? source, CancellationToken ct)
    {
        var selected = Providers
            .Where(p => p.Supports(kind))
            .Where(p => source is null || p.IdPrefix.Equals(source, StringComparison.OrdinalIgnoreCase))
            .ToList();

        var tasks = selected.Select(async p =>
        {
            var key = $"search:{p.IdPrefix}:{kind}:{page}:{query.Trim().ToLowerInvariant()}";
            try
            {
                var items = await cache.GetOrCreateAsync(key, async entry =>
                {
                    entry.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(options.Value.CacheMinutes);
                    return await p.SearchAsync(query, kind, page, PageSize, ct);
                });
                return (Items: items ?? [], Status: new CatalogSourceStatus(p.Source, true));
            }
            catch (CatalogSourceException ex)
            {
                return (Items: (IReadOnlyList<CatalogItem>)[], Status: new CatalogSourceStatus(p.Source, false, ex.Message));
            }
            catch (Exception ex) when (!ct.IsCancellationRequested)
            {
                logger.LogWarning(ex, "Falha ao buscar em {Source}", p.Source);
                return (Items: (IReadOnlyList<CatalogItem>)[], Status: new CatalogSourceStatus(p.Source, false, $"{p.Source} falhou."));
            }
        }).ToList();

        var results = await Task.WhenAll(tasks);
        var merged = Interleave(results.Select(r => r.Items).ToList());
        var items = Deduplicate(merged).Select(i => i with { Description = CleanDescription(i.Description) }).ToList();
        return new CatalogSearchResponse(query, kind, page, items, results.Select(r => r.Status).ToList());
    }

    public async Task<CatalogItem?> GetAsync(string id, CancellationToken ct)
    {
        var separator = id.IndexOf(':');
        if (separator <= 0) return null;
        var provider = Providers.FirstOrDefault(p => p.IdPrefix == id[..separator]);
        if (provider is null) return null;

        var item = await cache.GetOrCreateAsync($"item:{id}", async entry =>
        {
            entry.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(options.Value.CacheMinutes);
            return await provider.GetAsync(id[(separator + 1)..], ct);
        });
        return item is null ? null : item with { Description = CleanDescription(item.Description) };
    }

    /// <summary>Alterna os resultados das fontes para que nenhuma domine o topo.</summary>
    internal static List<CatalogItem> Interleave(IReadOnlyList<IReadOnlyList<CatalogItem>> lists)
    {
        var result = new List<CatalogItem>();
        var max = lists.Count == 0 ? 0 : lists.Max(l => l.Count);
        for (var i = 0; i < max; i++)
            foreach (var list in lists)
                if (i < list.Count) result.Add(list[i]);
        return result;
    }

    /// <summary>Mesmo título e primeiro autor = mesmo livro; fica o que tem capa.</summary>
    internal static List<CatalogItem> Deduplicate(IEnumerable<CatalogItem> items)
    {
        var seen = new Dictionary<string, int>();
        var result = new List<CatalogItem>();
        foreach (var item in items)
        {
            var key = $"{item.Kind}|{Normalize(item.Title)}|{Normalize(item.Authors.FirstOrDefault() ?? "")}";
            if (seen.TryGetValue(key, out var index))
            {
                if (result[index].CoverUrl is null && item.CoverUrl is not null) result[index] = item;
                continue;
            }
            seen[key] = result.Count;
            result.Add(item);
        }
        return result;
    }

    private static string Normalize(string s)
    {
        var decomposed = s.ToLowerInvariant().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(decomposed.Length);
        foreach (var c in decomposed)
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark && char.IsLetterOrDigit(c))
                sb.Append(c);
        return sb.ToString();
    }

    /// <summary>Descrições da Comic Vine e Google Books vêm em HTML; o app mostra texto.</summary>
    internal static string? CleanDescription(string? html)
    {
        if (string.IsNullOrWhiteSpace(html)) return null;
        var text = ParagraphEndRegex().Replace(html, "\n\n");
        text = BlockTagRegex().Replace(text, "\n");
        text = TagRegex().Replace(text, "");
        text = System.Net.WebUtility.HtmlDecode(text);
        text = MultiNewlineRegex().Replace(text, "\n\n");
        return text.Trim();
    }

    [GeneratedRegex("<\\s*/(p|div|h[1-6])\\s*>", RegexOptions.IgnoreCase)]
    private static partial Regex ParagraphEndRegex();

    [GeneratedRegex("<\\s*(br|/li)\\s*/?>", RegexOptions.IgnoreCase)]
    private static partial Regex BlockTagRegex();

    [GeneratedRegex("<[^>]+>")]
    private static partial Regex TagRegex();

    [GeneratedRegex("\\n\\s*\\n+")]
    private static partial Regex MultiNewlineRegex();
}
