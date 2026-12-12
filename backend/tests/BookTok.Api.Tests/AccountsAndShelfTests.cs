using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using BookTok.Api.Features.Accounts;
using BookTok.Api.Features.Identify;
using Google.Apis.Auth;

namespace BookTok.Api.Tests;

internal sealed class FakeGoogleValidator(string subject, string email) : IGoogleTokenValidator
{
    public Task<GoogleJsonWebSignature.Payload> ValidateAsync(string idToken, IReadOnlyList<string> audiences) =>
        idToken == "valido"
            ? Task.FromResult(new GoogleJsonWebSignature.Payload { Subject = subject, Email = email, EmailVerified = true, Name = "Leitora Google" })
            : throw new InvalidJwtException("token inválido");
}

public class AccountsTests : IAsyncLifetime
{
    private readonly LidoDatabaseFixture _db = new();
    public Task InitializeAsync() => _db.InitializeAsync();
    public Task DisposeAsync() => _db.DisposeAsync();

    [PostgresFact]
    public async Task Register_login_and_me()
    {
        await using var factory = _db.CreateFactory();
        var (client, auth) = await LidoDatabaseFixture.SignUpAsync(factory, "Ana@Example.com");
        Assert.Equal("ana@example.com", auth.User.Email);
        Assert.Equal("Leitor", auth.User.Name);

        var me = await client.GetFromJsonAsync<UserDto>("/api/me");
        Assert.Equal(auth.User.Id, me!.Id);

        var anon = factory.CreateClient();
        var dup = await anon.PostAsJsonAsync("/api/auth/register", new { email = "ana@example.com", password = "outra-senha-1" });
        Assert.Equal(HttpStatusCode.Conflict, dup.StatusCode);

        var wrong = await anon.PostAsJsonAsync("/api/auth/login", new { email = "ana@example.com", password = "errada-123" });
        Assert.Equal(HttpStatusCode.Unauthorized, wrong.StatusCode);
        Assert.Contains("incorretos", await wrong.Content.ReadAsStringAsync());

        var ok = await anon.PostAsJsonAsync("/api/auth/login", new { email = " ANA@example.com ", password = "senha-forte-1" });
        ok.EnsureSuccessStatusCode();
    }

    [PostgresFact]
    public async Task Rejects_short_password_and_bad_email()
    {
        await using var factory = _db.CreateFactory();
        var client = factory.CreateClient();
        var shortPassword = await client.PostAsJsonAsync("/api/auth/register", new { email = "a@b.com", password = "123" });
        Assert.Equal(HttpStatusCode.BadRequest, shortPassword.StatusCode);
        var badEmail = await client.PostAsJsonAsync("/api/auth/register", new { email = "sem-arroba", password = "senha-forte-1" });
        Assert.Equal(HttpStatusCode.BadRequest, badEmail.StatusCode);
    }

    [PostgresFact]
    public async Task Me_requires_token()
    {
        await using var factory = _db.CreateFactory();
        var client = factory.CreateClient();
        var response = await client.GetAsync("/api/me");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", "lixo");
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/me")).StatusCode);
    }

    [PostgresFact]
    public async Task Google_is_off_until_configured()
    {
        await using var factory = _db.CreateFactory();
        var client = factory.CreateClient();
        var providers = await client.GetFromJsonAsync<JsonElement>("/api/auth/providers");
        Assert.False(providers.GetProperty("google").GetBoolean());
        var response = await client.PostAsJsonAsync("/api/auth/google", new { idToken = "valido" });
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
    }

    [PostgresFact]
    public async Task Google_links_to_existing_email_account()
    {
        await using var factory = _db.CreateFactory(google: new FakeGoogleValidator("g-123", "bia@example.com"), googleClientIds: "web-client-id");
        var (_, created) = await LidoDatabaseFixture.SignUpAsync(factory, "bia@example.com");

        var client = factory.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PostAsJsonAsync("/api/auth/google", new { idToken = "falso" })).StatusCode);

        var response = await client.PostAsJsonAsync("/api/auth/google", new { idToken = "valido" });
        response.EnsureSuccessStatusCode();
        var auth = (await response.Content.ReadFromJsonAsync<AuthResponse>())!;
        Assert.Equal(created.User.Id, auth.User.Id);
        Assert.True(auth.User.HasGoogle);
        Assert.True(auth.User.HasPassword);
    }

    [PostgresFact]
    public async Task Delete_account_removes_it()
    {
        await using var factory = _db.CreateFactory();
        var (client, _) = await LidoDatabaseFixture.SignUpAsync(factory, "apagar@example.com");
        Assert.Equal(HttpStatusCode.NoContent, (await client.DeleteAsync("/api/me")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/me")).StatusCode);
    }
}

public class IdentifyAndShelfTests : IAsyncLifetime
{
    private readonly LidoDatabaseFixture _db = new();
    public Task InitializeAsync() => _db.InitializeAsync();
    public Task DisposeAsync() => _db.DisposeAsync();

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        Converters = { new System.Text.Json.Serialization.JsonStringEnumConverter(JsonNamingPolicy.CamelCase) },
    };

    private const string HpEdition = """
    {"key":"/books/OL22856696M","title":"Harry Potter and the Philosopher's Stone","publishers":["Bloomsbury"],"publish_date":"1997",
     "number_of_pages":223,"covers":[10521270],"works":[{"key":"/works/OL82563W"}],"languages":[{"key":"/languages/eng"}]}
    """;

    private const string HpWork = """
    {"title":"Harry Potter and the Philosopher's Stone","first_publish_date":"1997","covers":[10521270],
     "authors":[{"author":{"key":"/authors/OL23919A"}}],"subjects":["Magic","Fiction"]}
    """;

    private const string Rowling = """{"name":"J. K. Rowling"}""";

    private const string DomCasmurroSearch = """
    {"docs":[
      {"key":"/works/OL1W","title":"Dom Casmurro","author_name":["Machado de Assis"],"first_publish_year":1899,"cover_i":123},
      {"key":"/works/OL2W","title":"Dom Casmurro e os Discos Voadores","author_name":["Lúcio Manfredi"],"first_publish_year":2010}
    ]}
    """;

    private const string DomCasmurroWork = """
    {"title":"Dom Casmurro","first_publish_date":"1899","covers":[123],"authors":[{"author":{"key":"/authors/OL5A"}}]}
    """;

    private FakeApiHandler OpenLibrary() => new FakeApiHandler()
        .On("/isbn/9780747532699.json", HpEdition)
        .On("/works/OL82563W.json", HpWork)
        .On("/authors/OL23919A.json", Rowling)
        .On("/search.json", DomCasmurroSearch)
        .On("/works/OL1W.json", DomCasmurroWork)
        .On("/authors/OL5A.json", """{"name":"Machado de Assis"}""");

    [PostgresFact]
    public async Task Isbn_matches_and_is_cached_in_our_catalog()
    {
        var ol = OpenLibrary();
        await using var factory = _db.CreateFactory(ol);
        var client = factory.CreateClient();

        var first = await Identify(client, new { kind = "book", isbns = new[] { "0-7475-3269-9" }, title = "Harry Potter e a Pedra Filosofal" });
        Assert.Equal("isbn", first.MatchedBy);
        Assert.Equal(100, first.Score);
        Assert.Equal("Harry Potter and the Philosopher's Stone", first.Match!.WorkTitle);
        Assert.Equal(["J. K. Rowling"], first.Match.Authors);
        Assert.Equal("9780747532699", first.Match.Isbn);
        Assert.Equal(223, first.Match.PageCount);

        var calls = ol.Requests.Count;
        var second = await Identify(client, new { kind = "book", isbns = new[] { "9780747532699" } });
        Assert.Equal(first.Match.EditionId, second.Match!.EditionId);
        Assert.Equal(calls, ol.Requests.Count);
    }

    [PostgresFact]
    public async Task Unknown_isbn_falls_back_to_brasilapi()
    {
        var br = new FakeApiHandler().On("/api/isbn/v1/9788535910711",
            """{"isbn":"9788535910711","title":"Dom Casmurro","authors":["Machado de Assis"],"publisher":"Companhia das Letras","year":2008,"page_count":256}""");
        await using var factory = _db.CreateFactory(new FakeApiHandler(), br);
        var response = await Identify(factory.CreateClient(), new { kind = "book", isbns = new[] { "9788535910711" } });
        Assert.Equal("Dom Casmurro", response.Match!.Title);
        Assert.Equal("Companhia das Letras", response.Match.Publisher);
    }

    [PostgresFact]
    public async Task Title_and_author_auto_match_and_reuse_work()
    {
        await using var factory = _db.CreateFactory(OpenLibrary());
        var client = factory.CreateClient();
        var response = await Identify(client, new { kind = "book", title = "Dom Casmurro", author = "Machado de Assis" });
        Assert.NotNull(response.Match);
        Assert.Equal("Dom Casmurro", response.Match!.WorkTitle);
        Assert.True(response.Score >= IdentifyService.AutoMatchScore);

        // Outro arquivo do mesmo livro, achado pelo nome do arquivo: mesma obra e edição genérica.
        var again = await Identify(client, new { kind = "book", fileName = "Dom Casmurro - Machado de Assis.pdf" });
        Assert.Equal(response.Match.EditionId, again.Match!.EditionId);
    }

    [PostgresFact]
    public async Task Title_only_asks_the_user_then_confirm()
    {
        await using var factory = _db.CreateFactory(OpenLibrary());
        var client = factory.CreateClient();
        var response = await Identify(client, new { kind = "book", title = "Dom Casmurro" });
        Assert.Null(response.Match);
        Assert.Equal("ol:OL1W", response.Candidates[0].Id);

        var confirm = await client.PostAsJsonAsync("/api/identify/confirm", new { candidateId = "ol:OL1W", kind = "book", isbn = "9788535910711" });
        confirm.EnsureSuccessStatusCode();
        var match = (await confirm.Content.ReadFromJsonAsync<MatchedEdition>(Json))!;
        Assert.Equal("9788535910711", match.Isbn);
        Assert.Equal(["Machado de Assis"], match.Authors);
    }

    [PostgresFact]
    public async Task Shelf_and_sessions_sync()
    {
        await using var factory = _db.CreateFactory(OpenLibrary());
        var (client, _) = await LidoDatabaseFixture.SignUpAsync(factory);
        var edition = (await Identify(client, new { kind = "book", isbns = new[] { "9780747532699" } })).Match!.EditionId;

        var t0 = new DateTime(2026, 12, 12, 10, 0, 0, DateTimeKind.Utc);
        (await client.PutAsJsonAsync($"/api/me/books/{edition}", new { status = "reading", progress = 0.42, startedAt = t0, updatedAt = t0.AddHours(1) }, Json)).EnsureSuccessStatusCode();
        // Mudança mais velha chegando depois não sobrescreve.
        (await client.PutAsJsonAsync($"/api/me/books/{edition}", new { status = "reading", progress = 0.1, updatedAt = t0 }, Json)).EnsureSuccessStatusCode();

        var shelf = await client.GetFromJsonAsync<JsonElement>("/api/me/books");
        var entry = shelf.EnumerateArray().Single();
        Assert.Equal(0.42, entry.GetProperty("progress").GetDouble());
        Assert.Equal("reading", entry.GetProperty("status").GetString());
        Assert.Equal("Harry Potter and the Philosopher's Stone", entry.GetProperty("edition").GetProperty("workTitle").GetString());

        (await client.PutAsJsonAsync($"/api/me/books/{edition}", new { status = "read", progress = 1.0, updatedAt = t0.AddDays(2) }, Json)).EnsureSuccessStatusCode();
        shelf = await client.GetFromJsonAsync<JsonElement>("/api/me/books");
        Assert.Equal("read", shelf[0].GetProperty("status").GetString());
        Assert.NotEqual(JsonValueKind.Null, shelf[0].GetProperty("finishedAt").ValueKind);

        var sessions = new
        {
            sessions = new object[]
            {
                new { clientId = "item1|2026-12-12T10:00:00Z", editionId = edition, start = t0, end = t0.AddMinutes(20), pages = 12 },
                new { clientId = "item2|2026-12-12T11:00:00Z", editionId = (Guid?)null, start = t0.AddHours(1), end = t0.AddHours(1).AddMinutes(5), pages = 0 },
                new { clientId = "ruim", editionId = (Guid?)null, start = t0, end = t0, pages = 0 },
            },
        };
        var saved = await (await client.PostAsJsonAsync("/api/me/sessions", sessions)).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(2, saved.GetProperty("saved").GetInt32());
        // Reenvio (sessão cresceu) não duplica.
        var again = await (await client.PostAsJsonAsync("/api/me/sessions", sessions)).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(2, again.GetProperty("saved").GetInt32());

        Assert.Equal(HttpStatusCode.NotFound, (await client.PutAsJsonAsync($"/api/me/books/{Guid.NewGuid()}", new { status = "reading", progress = 0, updatedAt = t0 }, Json)).StatusCode);
    }

    [PostgresFact]
    public async Task User_can_submit_a_missing_book_and_others_find_it()
    {
        await using var factory = _db.CreateFactory(new FakeApiHandler());
        var anon = factory.CreateClient();
        var body = new { kind = "book", title = "Contos da Vila", authors = new[] { "Fulana de Tal" }, isbn = "978-0-7475-3269-9", publisher = "Editora Pequena", year = 2021, pageCount = 120 };
        Assert.Equal(HttpStatusCode.Unauthorized, (await anon.PostAsJsonAsync("/api/identify/submit", body)).StatusCode);

        var (client, _) = await LidoDatabaseFixture.SignUpAsync(factory);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/api/identify/submit", new { kind = "book", title = "Sem autor" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/api/identify/submit", new { kind = "book", title = "X", authors = new[] { "A" }, isbn = "123" })).StatusCode);

        var created = await (await client.PostAsJsonAsync("/api/identify/submit", body)).Content.ReadFromJsonAsync<JsonElement>();
        Assert.False(created.GetProperty("alreadyExisted").GetBoolean());
        var editionId = created.GetProperty("edition").GetProperty("editionId").GetGuid();

        // Mesmo ISBN de novo: não duplica.
        var again = await (await client.PostAsJsonAsync("/api/identify/submit", body)).Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(again.GetProperty("alreadyExisted").GetBoolean());
        Assert.Equal(editionId, again.GetProperty("edition").GetProperty("editionId").GetGuid());

        // Outra pessoa com o mesmo arquivo: acha pelo ISBN e pelo título sem chamar fonte externa.
        var byIsbn = await Identify(anon, new { kind = "book", isbns = new[] { "9780747532699" } });
        Assert.Equal(editionId, byIsbn.Match!.EditionId);
        var byTitle = await Identify(anon, new { kind = "book", title = "Contos da Vila", author = "Fulana de Tal" });
        Assert.Contains(byTitle.Candidates, c => c.Title == "Contos da Vila" && c.Id.StartsWith("lido:"));
    }

    private static async Task<IdentifyResponse> Identify(HttpClient client, object body)
    {
        var response = await client.PostAsJsonAsync("/api/identify", body);
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<IdentifyResponse>(Json))!;
    }

    private static async Task<JsonElement> GetEdition(Microsoft.AspNetCore.Mvc.Testing.WebApplicationFactory<Program> factory, Guid id) =>
        await factory.CreateClient().GetFromJsonAsync<JsonElement>($"/api/identify/editions/{id}");
}
