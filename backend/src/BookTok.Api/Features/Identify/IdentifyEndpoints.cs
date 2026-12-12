using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Catalog.Providers;
using BookTok.Api.Features.Data;
using Microsoft.Extensions.Options;

namespace BookTok.Api.Features.Identify;

public static class IdentifyEndpoints
{
    public static IServiceCollection AddIdentify(this IServiceCollection services)
    {
        services.AddHttpClient(BrasilApiIsbnClient.HttpClientName, (sp, http) =>
        {
            http.BaseAddress = new Uri("https://brasilapi.com.br/");
            http.Timeout = TimeSpan.FromSeconds(15);
            http.DefaultRequestHeaders.UserAgent.ParseAdd(sp.GetRequiredService<IOptions<CatalogOptions>>().Value.UserAgent);
        });
        services.AddTransient(sp => new BrasilApiIsbnClient(
            sp.GetRequiredService<IHttpClientFactory>().CreateClient(BrasilApiIsbnClient.HttpClientName)));
        services.AddTransient(sp => new OpenLibraryProvider(
            sp.GetRequiredService<IHttpClientFactory>().CreateClient(OpenLibraryProvider.HttpClientName)));
        services.AddScoped<IdentifyService>();
        return services;
    }

    public static IEndpointRouteBuilder MapIdentifyEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/identify").RequireDatabase();
        group.MapPost("", Identify)
            .WithSummary("Recebe pistas do arquivo (ISBN, título, autor, série/número) e devolve a edição do catálogo ou palpites.");
        group.MapPost("/confirm", Confirm)
            .WithSummary("Confirma um palpite (ou ISBN) e devolve a edição do catálogo do Lido.");
        group.MapGet("/editions/{id:guid}", async (Guid id, IdentifyService service, CancellationToken ct) =>
            await service.GetEditionAsync(id, ct) is { } e ? Results.Ok(e) : Results.NotFound());
        return routes;
    }

    internal static async Task<IResult> Identify(IdentifyRequest request, IdentifyService service, CancellationToken ct)
    {
        if (request.Isbns.Count == 0 && string.IsNullOrWhiteSpace(request.Title) && string.IsNullOrWhiteSpace(request.Series) && string.IsNullOrWhiteSpace(request.FileName))
            return Results.Problem("Envie ao menos ISBN, título ou nome do arquivo.", statusCode: StatusCodes.Status400BadRequest);
        try
        {
            return Results.Ok(await service.IdentifyAsync(request, ct));
        }
        catch (CatalogSourceException ex)
        {
            return Results.Problem(ex.Message, statusCode: StatusCodes.Status502BadGateway);
        }
    }

    internal static async Task<IResult> Confirm(ConfirmRequest request, IdentifyService service, CancellationToken ct)
    {
        try
        {
            var match = await service.ConfirmAsync(request, ct);
            return match is null ? Results.NotFound() : Results.Ok(match);
        }
        catch (CatalogSourceException ex)
        {
            return Results.Problem(ex.Message, statusCode: StatusCodes.Status502BadGateway);
        }
    }
}
