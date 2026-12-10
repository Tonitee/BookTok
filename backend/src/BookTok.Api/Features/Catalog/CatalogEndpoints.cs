using BookTok.Api.Features.Catalog.Providers;
using Microsoft.Extensions.Options;

namespace BookTok.Api.Features.Catalog;

public static class CatalogEndpoints
{
    public static IServiceCollection AddCatalog(this IServiceCollection services, IConfiguration configuration)
    {
        services.Configure<CatalogOptions>(configuration.GetSection(CatalogOptions.Section));
        services.AddMemoryCache();

        void Client(string name, string baseUrl) =>
            services.AddHttpClient(name, (sp, http) =>
            {
                http.BaseAddress = new Uri(baseUrl);
                http.Timeout = TimeSpan.FromSeconds(15);
                http.DefaultRequestHeaders.UserAgent.ParseAdd(sp.GetRequiredService<IOptions<CatalogOptions>>().Value.UserAgent);
                http.DefaultRequestHeaders.Accept.ParseAdd("application/json");
            });

        Client(OpenLibraryProvider.HttpClientName, "https://openlibrary.org/");
        Client(GoogleBooksProvider.HttpClientName, "https://www.googleapis.com/books/v1/");
        Client(ComicVineProvider.HttpClientName, "https://comicvine.gamespot.com/api/");

        services.AddTransient<ICatalogProvider>(sp => new OpenLibraryProvider(
            sp.GetRequiredService<IHttpClientFactory>().CreateClient(OpenLibraryProvider.HttpClientName)));
        services.AddTransient<ICatalogProvider>(sp => new GoogleBooksProvider(
            sp.GetRequiredService<IHttpClientFactory>().CreateClient(GoogleBooksProvider.HttpClientName),
            sp.GetRequiredService<IOptions<CatalogOptions>>()));
        services.AddTransient<ICatalogProvider>(sp => new ComicVineProvider(
            sp.GetRequiredService<IHttpClientFactory>().CreateClient(ComicVineProvider.HttpClientName),
            sp.GetRequiredService<IOptions<CatalogOptions>>()));
        services.AddTransient<CatalogService>();
        return services;
    }

    public static IEndpointRouteBuilder MapCatalogEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/catalog");

        group.MapGet("/search", Search)
            .WithName("SearchCatalog")
            .WithSummary("Busca livros (Open Library, Google Books) ou quadrinhos (Comic Vine, Open Library, Google Books).");

        group.MapGet("/items/{id}", GetItem)
            .WithName("GetCatalogItem")
            .WithSummary("Detalhes de um item do catálogo pelo id retornado na busca.");

        group.MapGet("/sources", (CatalogService catalog, IOptions<CatalogOptions> options) => catalog.Providers.Select(p =>
            new
            {
                p.Source,
                p.IdPrefix,
                Books = p.Supports(CatalogKind.Book),
                Comics = p.Supports(CatalogKind.Comic),
                Configured = p.IdPrefix != "cv" || !string.IsNullOrWhiteSpace(options.Value.ComicVine.ApiKey),
            }));

        return routes;
    }

    internal static async Task<IResult> Search(
        string? q, string? kind, int? page, string? source, CatalogService catalog, CancellationToken ct)
    {
        var parsedKind = CatalogKind.Book;
        if (kind is not null && !Enum.TryParse(kind, ignoreCase: true, out parsedKind))
            return Results.Problem("'kind' deve ser 'book' ou 'comic'.", statusCode: StatusCodes.Status400BadRequest);
        if (string.IsNullOrWhiteSpace(q) || q.Trim().Length < 2)
            return Results.Problem("Informe pelo menos 2 caracteres em 'q'.", statusCode: StatusCodes.Status400BadRequest);
        var p = Math.Clamp(page ?? 1, 1, 50);
        return Results.Ok(await catalog.SearchAsync(q.Trim(), parsedKind, p, source, ct));
    }

    internal static async Task<IResult> GetItem(string id, CatalogService catalog, CancellationToken ct)
    {
        try
        {
            var item = await catalog.GetAsync(id, ct);
            return item is null ? Results.NotFound() : Results.Ok(item);
        }
        catch (CatalogSourceException ex)
        {
            return Results.Problem(ex.Message, statusCode: StatusCodes.Status502BadGateway);
        }
    }
}
