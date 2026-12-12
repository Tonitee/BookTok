using System.IdentityModel.Tokens.Jwt;
using System.Net.Mail;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Threading.RateLimiting;
using BookTok.Api.Features.Data;
using Google.Apis.Auth;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.Tokens;

namespace BookTok.Api.Features.Accounts;

public sealed record RegisterRequest(string? Email, string? Password, string? Name);
public sealed record LoginRequest(string? Email, string? Password);
public sealed record GoogleLoginRequest(string? IdToken);
public sealed record UserDto(Guid Id, string? Email, string Name, bool HasPassword, bool HasGoogle);
public sealed record AuthResponse(string Token, DateTime ExpiresAt, UserDto User);

/// <summary>Valida o token do Google. Interface para os testes não dependerem do Google.</summary>
public interface IGoogleTokenValidator
{
    Task<GoogleJsonWebSignature.Payload> ValidateAsync(string idToken, IReadOnlyList<string> audiences);
}

internal sealed class GoogleTokenValidator : IGoogleTokenValidator
{
    public Task<GoogleJsonWebSignature.Payload> ValidateAsync(string idToken, IReadOnlyList<string> audiences) =>
        GoogleJsonWebSignature.ValidateAsync(idToken, new GoogleJsonWebSignature.ValidationSettings { Audience = audiences });
}

public static class AccountEndpoints
{
    public const string AuthRateLimit = "auth";
    public const int MinPasswordLength = 8;

    public static IServiceCollection AddAccounts(this IServiceCollection services, IConfiguration configuration)
    {
        var section = configuration.GetSection(AuthOptions.Section);
        services.Configure<AuthOptions>(section);
        // Sem Auth:JwtKey, deriva da antiga chave de acesso Api:Key, se ainda existir no servidor
        // (estável entre reinícios do Render; assim ninguém perde o login).
        // Sem nenhuma das duas (desenvolvimento), os tokens valem só até o processo reiniciar.
        var configuredKey = section.GetValue<string>(nameof(AuthOptions.JwtKey));
        if (string.IsNullOrWhiteSpace(configuredKey) && configuration["Api:Key"] is { Length: > 0 } apiKey)
            configuredKey = "lido-jwt|" + apiKey;
        var key = new SymmetricSecurityKey(string.IsNullOrWhiteSpace(configuredKey)
            ? RandomNumberGenerator.GetBytes(64)
            : SHA256.HashData(Encoding.UTF8.GetBytes(configuredKey)));
        services.AddSingleton(new TokenIssuer(key));
        services.AddSingleton<IGoogleTokenValidator, GoogleTokenValidator>();
        services.AddSingleton<IPasswordHasher<User>, PasswordHasher<User>>();

        services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(o =>
        {
            o.MapInboundClaims = false;
            o.TokenValidationParameters = new TokenValidationParameters
            {
                ValidIssuer = AuthOptions.Issuer,
                ValidAudience = AuthOptions.Issuer,
                IssuerSigningKey = key,
                ClockSkew = TimeSpan.FromMinutes(2),
            };
            o.Events = new JwtBearerEvents
            {
                OnChallenge = async ctx =>
                {
                    ctx.HandleResponse();
                    await Results.Problem(
                        statusCode: StatusCodes.Status401Unauthorized,
                        title: "Sessão expirada",
                        detail: "Entre de novo na sua conta.").ExecuteAsync(ctx.HttpContext);
                },
            };
        });
        services.AddAuthorization();

        services.AddRateLimiter(o =>
        {
            o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
            o.AddPolicy(AuthRateLimit, http => RateLimitPartition.GetFixedWindowLimiter(
                http.Connection.RemoteIpAddress?.ToString() ?? "unknown",
                _ => new FixedWindowRateLimiterOptions { PermitLimit = 10, Window = TimeSpan.FromMinutes(1) }));
        });
        return services;
    }

    public static IEndpointRouteBuilder MapAccountEndpoints(this IEndpointRouteBuilder routes)
    {
        var auth = routes.MapGroup("/auth").RequireDatabase().RequireRateLimiting(AuthRateLimit);
        auth.MapPost("/register", Register).WithSummary("Cria conta com e-mail e senha e já devolve o token.");
        auth.MapPost("/login", Login).WithSummary("Entra com e-mail e senha.");
        auth.MapPost("/google", Google).WithSummary("Entra com o idToken do Google (cria a conta se for a primeira vez).");
        // O app usa o primeiro client ID (o "Web client") como serverClientId do Google Sign-In.
        auth.MapGet("/providers", (IOptions<AuthOptions> o) => new
        {
            Password = true,
            Google = o.Value.GoogleAudiences.Count > 0,
            GoogleClientId = o.Value.GoogleAudiences.FirstOrDefault(),
        });

        var me = routes.MapGroup("/me").RequireDatabase().RequireAuthorization();
        me.MapGet("", Me);
        me.MapDelete("", DeleteAccount).WithSummary("Apaga a conta e tudo que está nela (estante, sessões).");
        return routes;
    }

    public static Guid UserId(this ClaimsPrincipal user) =>
        Guid.Parse(user.FindFirstValue(JwtRegisteredClaimNames.Sub) ?? throw new InvalidOperationException("Token sem sub."));

    internal static async Task<IResult> Register(RegisterRequest request, LidoDb db, IPasswordHasher<User> hasher, TokenIssuer tokens, IOptions<AuthOptions> options, CancellationToken ct)
    {
        var email = NormalizeEmail(request.Email);
        if (email is null) return Problem("Informe um e-mail válido.");
        if ((request.Password ?? "").Length < MinPasswordLength) return Problem($"A senha precisa ter pelo menos {MinPasswordLength} caracteres.");
        if (await db.Users.AnyAsync(u => u.Email == email, ct))
            return Problem("Já existe uma conta com este e-mail. Entre com ele.", StatusCodes.Status409Conflict);

        var user = new User { Email = email, DisplayName = CleanName(request.Name) ?? email.Split('@')[0] };
        user.PasswordHash = hasher.HashPassword(user, request.Password!);
        db.Users.Add(user);
        await db.SaveChangesAsync(ct);
        return Results.Ok(tokens.Issue(user, options.Value));
    }

    internal static async Task<IResult> Login(LoginRequest request, LidoDb db, IPasswordHasher<User> hasher, TokenIssuer tokens, IOptions<AuthOptions> options, CancellationToken ct)
    {
        var email = NormalizeEmail(request.Email);
        var user = email is null ? null : await db.Users.FirstOrDefaultAsync(u => u.Email == email, ct);
        if (user?.PasswordHash is null)
        {
            if (user?.GoogleSubject is not null)
                return Problem("Esta conta foi criada com o Google. Use \"Entrar com Google\".", StatusCodes.Status401Unauthorized);
            return Problem("E-mail ou senha incorretos.", StatusCodes.Status401Unauthorized);
        }
        var result = hasher.VerifyHashedPassword(user, user.PasswordHash, request.Password ?? "");
        if (result == PasswordVerificationResult.Failed) return Problem("E-mail ou senha incorretos.", StatusCodes.Status401Unauthorized);
        if (result == PasswordVerificationResult.SuccessRehashNeeded)
        {
            user.PasswordHash = hasher.HashPassword(user, request.Password!);
            await db.SaveChangesAsync(ct);
        }
        return Results.Ok(tokens.Issue(user, options.Value));
    }

    internal static async Task<IResult> Google(GoogleLoginRequest request, LidoDb db, IGoogleTokenValidator validator, TokenIssuer tokens, IOptions<AuthOptions> options, ILoggerFactory logs, CancellationToken ct)
    {
        var audiences = options.Value.GoogleAudiences;
        if (audiences.Count == 0)
            return Problem("O login com Google ainda não foi ativado no servidor.", StatusCodes.Status503ServiceUnavailable);
        if (string.IsNullOrWhiteSpace(request.IdToken)) return Problem("Token do Google ausente.");

        GoogleJsonWebSignature.Payload payload;
        try
        {
            payload = await validator.ValidateAsync(request.IdToken, audiences);
        }
        catch (InvalidJwtException ex)
        {
            logs.CreateLogger("Accounts").LogInformation(ex, "Token do Google recusado");
            return Problem("Não foi possível confirmar o login com o Google.", StatusCodes.Status401Unauthorized);
        }

        var user = await db.Users.FirstOrDefaultAsync(u => u.GoogleSubject == payload.Subject, ct);
        var email = payload.EmailVerified ? NormalizeEmail(payload.Email) : null;
        if (user is null && email is not null)
        {
            // Mesmo e-mail já cadastrado com senha: liga o Google à conta.
            user = await db.Users.FirstOrDefaultAsync(u => u.Email == email, ct);
            if (user is not null) user.GoogleSubject = payload.Subject;
        }
        if (user is null)
        {
            user = new User
            {
                Email = email,
                GoogleSubject = payload.Subject,
                DisplayName = CleanName(payload.Name) ?? email?.Split('@')[0] ?? "Leitor",
            };
            db.Users.Add(user);
        }
        await db.SaveChangesAsync(ct);
        return Results.Ok(tokens.Issue(user, options.Value));
    }

    internal static async Task<IResult> Me(ClaimsPrincipal principal, LidoDb db, CancellationToken ct)
    {
        var user = await db.Users.FindAsync([principal.UserId()], ct);
        return user is null ? Problem("Conta não encontrada.", StatusCodes.Status401Unauthorized) : Results.Ok(ToDto(user));
    }

    internal static async Task<IResult> DeleteAccount(ClaimsPrincipal principal, LidoDb db, CancellationToken ct)
    {
        await db.Users.Where(u => u.Id == principal.UserId()).ExecuteDeleteAsync(ct);
        return Results.NoContent();
    }

    internal static UserDto ToDto(User u) => new(u.Id, u.Email, u.DisplayName, u.PasswordHash is not null, u.GoogleSubject is not null);

    internal static string? NormalizeEmail(string? email)
    {
        var e = email?.Trim().ToLowerInvariant();
        if (string.IsNullOrEmpty(e) || e.Length > 254 || !e.Contains('@')) return null;
        return MailAddress.TryCreate(e, out var parsed) && parsed.Address == e ? e : null;
    }

    private static string? CleanName(string? name)
    {
        var n = name?.Trim();
        if (string.IsNullOrEmpty(n)) return null;
        return n.Length > 80 ? n[..80] : n;
    }

    private static IResult Problem(string detail, int status = StatusCodes.Status400BadRequest) =>
        Results.Problem(detail: detail, statusCode: status);
}

/// <summary>Gera os tokens (JWT) da conta.</summary>
public sealed class TokenIssuer(SymmetricSecurityKey key)
{
    public AuthResponse Issue(User user, AuthOptions options)
    {
        var expires = DateTime.UtcNow.AddDays(options.TokenDays);
        var token = new JwtSecurityToken(
            issuer: AuthOptions.Issuer,
            audience: AuthOptions.Issuer,
            claims: [new Claim(JwtRegisteredClaimNames.Sub, user.Id.ToString())],
            expires: expires,
            signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256));
        return new AuthResponse(new JwtSecurityTokenHandler().WriteToken(token), expires, AccountEndpoints.ToDto(user));
    }
}
