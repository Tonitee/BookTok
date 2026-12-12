using System.Threading.RateLimiting;

namespace BookTok.Api.Features.Security;

/// <summary>
/// A API não usa mais uma chave compartilhada (ela ficaria dentro do APK, que qualquer um
/// pode extrair). Rotas de conta exigem o token de login (JWT); o resto é protegido por
/// limites de pedidos por IP. Os números ficam em <c>RateLimits:*</c>
/// (variáveis <c>RateLimits__ApiPerMinute</c>, <c>RateLimits__ConversionsPerMinute</c>).
/// </summary>
public static class RateLimits
{
    /// <summary>Política aplicada a todo o grupo <c>/api</c>.</summary>
    public const string Api = "api";

    /// <summary>Conversões (PDF→EPUB, CBR→CBZ) gastam muita CPU: limite bem menor.</summary>
    public const string Conversions = "conversions";

    public static IServiceCollection AddLidoRateLimits(this IServiceCollection services)
    {
        services.AddRateLimiter(o =>
        {
            o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
            o.AddPolicy(Api, http => PerIp(http, "RateLimits:ApiPerMinute", 300));
            o.AddPolicy(Conversions, http => PerIp(http, "RateLimits:ConversionsPerMinute", 6));
        });
        return services;
    }

    private static RateLimitPartition<string> PerIp(HttpContext http, string configKey, int fallback)
    {
        var perMinute = http.RequestServices.GetRequiredService<IConfiguration>().GetValue(configKey, fallback);
        return RateLimitPartition.GetFixedWindowLimiter(
            http.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions { PermitLimit = perMinute, Window = TimeSpan.FromMinutes(1) });
    }
}
