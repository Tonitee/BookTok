using System.Net.Http.Headers;
using System.Net.Http.Json;
using BookTok.Api.Features.Accounts;
using BookTok.Api.Features.Catalog.Providers;
using BookTok.Api.Features.Identify;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace BookTok.Api.Tests;

/// <summary>
/// Teste que precisa de Postgres. Roda quando <c>TEST_POSTGRES</c> tem uma connection
/// string (o CI sobe um Postgres); sem ela, aparece como ignorado.
/// </summary>
public sealed class PostgresFactAttribute : FactAttribute
{
    public PostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(LidoDatabaseFixture.BaseConnection))
            Skip = "Defina TEST_POSTGRES (ex.: Host=localhost;Username=postgres;Password=postgres) para rodar.";
    }
}

/// <summary>Cria um banco novo por classe de teste e apaga no fim.</summary>
internal sealed class LidoDatabaseFixture : IAsyncLifetime
{
    public static string? BaseConnection => Environment.GetEnvironmentVariable("TEST_POSTGRES");

    public string ConnectionString { get; private set; } = "";
    private string _database = "";

    public async Task InitializeAsync()
    {
        if (string.IsNullOrWhiteSpace(BaseConnection)) return;
        _database = $"lido_test_{Guid.NewGuid():N}";
        await using var conn = new NpgsqlConnection(BaseConnection);
        await conn.OpenAsync();
        await using (var cmd = new NpgsqlCommand($"CREATE DATABASE \"{_database}\"", conn)) await cmd.ExecuteNonQueryAsync();
        ConnectionString = new NpgsqlConnectionStringBuilder(BaseConnection) { Database = _database, Pooling = false }.ConnectionString;
    }

    public async Task DisposeAsync()
    {
        if (_database.Length == 0) return;
        await using var conn = new NpgsqlConnection(BaseConnection);
        await conn.OpenAsync();
        await using var cmd = new NpgsqlCommand($"DROP DATABASE IF EXISTS \"{_database}\" WITH (FORCE)", conn);
        await cmd.ExecuteNonQueryAsync();
    }

    /// <summary>API apontando para este banco, com Open Library/BrasilAPI falsas.</summary>
    public WebApplicationFactory<Program> CreateFactory(FakeApiHandler? openLibrary = null, FakeApiHandler? brasilApi = null,
        IGoogleTokenValidator? google = null, string? googleClientIds = null)
    {
        var ol = openLibrary ?? new FakeApiHandler();
        var br = brasilApi ?? new FakeApiHandler();
        return new WebApplicationFactory<Program>().WithWebHostBuilder(b =>
        {
            b.UseSetting("ConnectionStrings:Postgres", ConnectionString);
            b.UseSetting("Auth:JwtKey", "chave-de-teste-com-mais-de-32-caracteres!!");
            if (googleClientIds is not null) b.UseSetting("Auth:GoogleClientIds", googleClientIds);
            b.ConfigureTestServices(s =>
            {
                s.AddHttpClient(OpenLibraryProvider.HttpClientName).ConfigurePrimaryHttpMessageHandler(() => ol);
                s.AddHttpClient(BrasilApiIsbnClient.HttpClientName).ConfigurePrimaryHttpMessageHandler(() => br);
                if (google is not null) s.AddSingleton(google);
            });
        });
    }

    /// <summary>Cria uma conta e devolve um cliente já com o token.</summary>
    public static async Task<(HttpClient Client, AuthResponse Auth)> SignUpAsync(WebApplicationFactory<Program> factory, string email = "leitor@example.com")
    {
        var client = factory.CreateClient();
        var response = await client.PostAsJsonAsync("/api/auth/register", new { email, password = "senha-forte-1", name = "Leitor" });
        response.EnsureSuccessStatusCode();
        var auth = (await response.Content.ReadFromJsonAsync<AuthResponse>())!;
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", auth.Token);
        return (client, auth);
    }
}
