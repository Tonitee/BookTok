using BookTok.Api.Features.Database;
using Microsoft.EntityFrameworkCore;

namespace BookTok.Api.Features.Data;

public static class DataSetup
{
    /// <summary>Registra o banco se houver <c>ConnectionStrings:Postgres</c>.</summary>
    public static IServiceCollection AddLidoData(this IServiceCollection services, IConfiguration configuration)
    {
        // Sem banco (desenvolvimento só com catálogo e conversões), o contexto
        // continua registrado para os endpoints resolverem, mas eles respondem 503.
        var postgres = configuration.GetConnectionString("Postgres");
        var configured = !string.IsNullOrWhiteSpace(postgres);
        services.AddSingleton(new DatabaseStatus(configured));
        var connection = configured ? PostgresConnectionString.Normalize(postgres!) : "Host=unconfigured";
        services.AddDbContext<LidoDb>(o => o.UseNpgsql(connection, npgsql => npgsql.EnableRetryOnFailure(3)));
        return services;
    }

    /// <summary>
    /// Aplica as migrations pendentes ao subir. Se o banco estiver fora do ar, a API sobe
    /// assim mesmo (catálogo e conversões não dependem dele) e tenta de novo em segundo plano.
    /// </summary>
    public static async Task MigrateLidoDataAsync(this WebApplication app)
    {
        if (!app.Services.GetRequiredService<DatabaseStatus>().Configured) return;
        if (await TryMigrateAsync(app.Services, app.Logger, CancellationToken.None)) return;
        _ = Task.Run(async () =>
        {
            var stopping = app.Lifetime.ApplicationStopping;
            while (!stopping.IsCancellationRequested)
            {
                try { await Task.Delay(TimeSpan.FromSeconds(30), stopping); }
                catch (OperationCanceledException) { return; }
                if (await TryMigrateAsync(app.Services, app.Logger, stopping)) return;
            }
        });
    }

    private static async Task<bool> TryMigrateAsync(IServiceProvider services, ILogger logger, CancellationToken ct)
    {
        try
        {
            using var scope = services.CreateScope();
            await scope.ServiceProvider.GetRequiredService<LidoDb>().Database.MigrateAsync(ct);
            return true;
        }
        catch (Exception ex) when (!ct.IsCancellationRequested)
        {
            logger.LogError(ex, "Não foi possível aplicar as migrations; nova tentativa em 30 s.");
            return false;
        }
    }

    /// <summary>Endpoint que precisa do banco devolve 503 claro quando ele não está configurado.</summary>
    public static TBuilder RequireDatabase<TBuilder>(this TBuilder builder) where TBuilder : IEndpointConventionBuilder =>
        builder.AddEndpointFilter(async (context, next) =>
            !context.HttpContext.RequestServices.GetRequiredService<DatabaseStatus>().Configured
                ? Results.Problem("O servidor está sem banco de dados configurado.", statusCode: StatusCodes.Status503ServiceUnavailable)
                : await next(context));
}

public sealed record DatabaseStatus(bool Configured);
