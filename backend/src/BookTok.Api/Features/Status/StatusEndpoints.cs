using System.Reflection;

namespace BookTok.Api.Features.Status;

public sealed record StatusResponse(string Name, string Version, IReadOnlyDictionary<string, bool> Features);

public static class StatusEndpoints
{
    public static IEndpointRouteBuilder MapStatusEndpoints(this IEndpointRouteBuilder routes)
    {
        routes.MapGet("/status", GetStatus)
            .WithName("GetStatus")
            .WithSummary("Versão da API e quais recursos já estão disponíveis.");
        return routes;
    }

    internal static StatusResponse GetStatus()
    {
        var version = Assembly.GetExecutingAssembly()
            .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion
            ?.Split('+')[0] ?? "0.0.0";

        return new StatusResponse(
            Name: "BookTok API",
            Version: version,
            Features: new Dictionary<string, bool>
            {
                ["catalog"] = false,
                ["cbrToCbz"] = true,
                ["pdfToEpub"] = false,
            });
    }
}
