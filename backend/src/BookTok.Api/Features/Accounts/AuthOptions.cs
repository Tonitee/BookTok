namespace BookTok.Api.Features.Accounts;

/// <summary>
/// Seção <c>Auth</c>. Em produção: <c>Auth__JwtKey</c> (gerada pelo Render) e, quando o
/// login com Google existir, <c>Auth__GoogleClientIds</c> com os client IDs do OAuth
/// separados por vírgula (o "Web client" usado pelo app como serverClientId).
/// </summary>
public sealed class AuthOptions
{
    public const string Section = "Auth";
    public const string Issuer = "lido-api";

    /// <summary>Segredo de assinatura dos tokens (32+ caracteres). Sem ele, um aleatório por processo.</summary>
    public string? JwtKey { get; set; }

    public int TokenDays { get; set; } = 180;

    public string? GoogleClientIds { get; set; }

    public IReadOnlyList<string> GoogleAudiences =>
        (GoogleClientIds ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
}
