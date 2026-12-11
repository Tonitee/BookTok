using System.Security.Cryptography;
using System.Text;

namespace BookTok.Api.Features.Security;

/// <summary>
/// Chave de acesso simples para quando a API fica na internet. Se <c>Api:Key</c>
/// (variável <c>Api__Key</c>) estiver configurada, toda rota em <c>/api</c> exige o
/// cabeçalho <c>X-Api-Key</c> com o mesmo valor. Sem chave configurada (desenvolvimento),
/// nada muda.
/// </summary>
public sealed class ApiKeyEndpointFilter(IConfiguration configuration) : IEndpointFilter
{
    public const string HeaderName = "X-Api-Key";
    public const string ConfigKey = "Api:Key";

    public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext context, EndpointFilterDelegate next)
    {
        var expected = configuration[ConfigKey];
        if (string.IsNullOrEmpty(expected)) return await next(context);

        var provided = context.HttpContext.Request.Headers[HeaderName].ToString();
        if (!FixedTimeEquals(provided, expected))
        {
            return Results.Problem(
                statusCode: StatusCodes.Status401Unauthorized,
                title: "Chave de acesso inválida",
                detail: "Configure a chave de acesso do servidor nas Configurações do app.");
        }
        return await next(context);
    }

    private static bool FixedTimeEquals(string a, string b) =>
        CryptographicOperations.FixedTimeEquals(
            SHA256.HashData(Encoding.UTF8.GetBytes(a)),
            SHA256.HashData(Encoding.UTF8.GetBytes(b)));
}
