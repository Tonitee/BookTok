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
        group.MapPost("/submit", Submit)
            .RequireAuthorization()
            .RequireRateLimiting(Accounts.AccountEndpoints.AuthRateLimit)
            .WithSummary("Cadastra um livro ou HQ que nenhuma fonte tem (precisa de conta).");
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

    internal static async Task<IResult> Submit(SubmitBookRequest request, System.Security.Claims.ClaimsPrincipal user, IdentifyService service, CancellationToken ct)
    {
        var title = request.Title?.Trim() ?? "";
        if (title.Length < 1 || title.Length > 500) return Problem("Informe o título.");
        if (request.Kind == CatalogKind.Book && !request.Authors.Any(a => !string.IsNullOrWhiteSpace(a))) return Problem("Informe o autor.");
        if (!string.IsNullOrWhiteSpace(request.Isbn) && Isbn.ToIsbn13(request.Isbn) is null) return Problem("ISBN inválido. Confira os números.");
        if (request.Year is < 0 or > 2100) return Problem("Ano inválido.");
        return Results.Ok(await service.SubmitAsync(request, Accounts.AccountEndpoints.UserId(user), ct));
    }

    private static IResult Problem(string detail) => Results.Problem(detail, statusCode: StatusCodes.Status400BadRequest);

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
