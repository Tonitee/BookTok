using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using BookTok.Api.Features.Social;

namespace BookTok.Api.Tests;

public class ReadingPulseTests
{
    private static readonly DateTime Now = new(2026, 12, 12, 15, 0, 0, DateTimeKind.Utc); // 12:00 em Brasília

    private static (DateTime, DateTime, int) Read(int daysAgo, int minutes, int pages, int hourUtc = 13) =>
        (Now.Date.AddDays(-daysAgo).AddHours(hourUtc), Now.Date.AddDays(-daysAgo).AddHours(hourUtc).AddMinutes(minutes), pages);

    [Fact]
    public void Streak_needs_both_goals_and_today_counts_only_when_met()
    {
        var goals = new ReadingPulse.Goals(20, 10, -180);
        var sessions = new[] { Read(1, 25, 12), Read(2, 30, 10), Read(3, 30, 3), Read(0, 10, 4) };
        var r = ReadingPulse.Compute(goals, sessions, Now);
        Assert.Equal(2, r.Streak); // ontem e anteontem; 3 dias atrás faltou página; hoje ainda não bateu
        Assert.Equal(10, r.Minutes);
        Assert.Equal(4, r.Pages);

        var withToday = ReadingPulse.Compute(goals, sessions.Append(Read(0, 15, 8)), Now);
        Assert.Equal(3, withToday.Streak);
    }

    [Fact]
    public void Without_goals_one_minute_is_enough()
    {
        var r = ReadingPulse.Compute(new ReadingPulse.Goals(0, 0, -180), [Read(0, 2, 0), Read(1, 1, 0)], Now);
        Assert.Equal(2, r.Streak);
    }

    [Fact]
    public void Session_across_local_midnight_splits_time()
    {
        // 02:30 a 03:30 UTC = 23:30 a 00:30 em Brasília.
        var start = Now.Date.AddHours(2.5);
        var r = ReadingPulse.Compute(new ReadingPulse.Goals(20, 0, -180), [(start, start.AddHours(1), 5)], Now);
        Assert.Equal(30, r.Minutes);
        Assert.Equal(0, r.Pages); // páginas ficam no dia em que a sessão começou (ontem)
        Assert.Equal(2, r.Streak); // 30 min ontem e 30 min hoje
    }
}

public class SocialTests : IAsyncLifetime
{
    private readonly LidoDatabaseFixture _db = new();
    public Task InitializeAsync() => _db.InitializeAsync();
    public Task DisposeAsync() => _db.DisposeAsync();

    private static object NewPost(string clientId = "p1") => new
    {
        clientId,
        bookKind = "book",
        bookTitle = "Dom Casmurro",
        bookAuthor = "Machado de Assis",
        text = "O problema nunca foi a Capitu.",
        quote = "Capitu, apesar daqueles olhos que o diabo lhe deu...",
        quoteNote = "O narrador já entrega o julgamento.",
        quoteLocation = "Cap. XXXII",
    };

    [PostgresFact]
    public async Task Post_feed_comments_in_threads()
    {
        await using var factory = _db.CreateFactory();
        var (ana, anaAuth) = await LidoDatabaseFixture.SignUpAsync(factory, "ana@example.com");
        var (bia, biaAuth) = await LidoDatabaseFixture.SignUpAsync(factory, "bia@example.com");

        (await ana.PutAsJsonAsync("/api/me/profile", new { name = "Ana", goalMinutes = 1, goalPages = 0, utcOffsetMinutes = 0 })).EnsureSuccessStatusCode();
        var now = DateTime.UtcNow;
        (await ana.PostAsJsonAsync("/api/me/sessions", new { sessions = new[] { new { clientId = "s1", start = now.AddMinutes(-5), end = now, pages = 3 } } }))
            .EnsureSuccessStatusCode();

        var created = await ana.PostAsJsonAsync("/api/posts", NewPost());
        created.EnsureSuccessStatusCode();
        var post = (await created.Content.ReadFromJsonAsync<PostDto>(Json))!;
        Assert.True(post.Mine);
        Assert.Equal("Ana", post.Author.Name);
        Assert.Equal(1, post.Author.Reading.Streak);
        Assert.Equal(3, post.Author.Reading.Pages);

        // Reenviar o mesmo post não duplica.
        var again = (await (await ana.PostAsJsonAsync("/api/posts", NewPost())).Content.ReadFromJsonAsync<PostDto>(Json))!;
        Assert.Equal(post.Id, again.Id);

        // Feed aberto sem login.
        var anon = factory.CreateClient();
        var feed = (await anon.GetFromJsonAsync<FeedPage>("/api/feed", Json))!;
        var only = Assert.Single(feed.Posts);
        Assert.False(only.Mine);
        Assert.Equal("Capitu, apesar daqueles olhos que o diabo lhe deu...", only.Quote);

        var c1 = (await (await bia.PostAsJsonAsync($"/api/posts/{post.Id}/comments", new { text = "Concordo!" })).Content.ReadFromJsonAsync<CommentDto>(Json))!;
        var reply = await ana.PostAsJsonAsync($"/api/posts/{post.Id}/comments", new { parentId = c1.Id, text = "Né?" });
        reply.EnsureSuccessStatusCode();
        var badParent = await ana.PostAsJsonAsync($"/api/posts/{post.Id}/comments", new { parentId = Guid.NewGuid(), text = "x" });
        Assert.Equal(HttpStatusCode.BadRequest, badParent.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await anon.PostAsJsonAsync($"/api/posts/{post.Id}/comments", new { text = "oi" })).StatusCode);

        var thread = (await bia.GetFromJsonAsync<PostThread>($"/api/posts/{post.Id}", Json))!;
        Assert.Equal(2, thread.Post.CommentCount);
        Assert.Equal(2, thread.Comments.Count);
        Assert.Equal(c1.Id, thread.Comments[1].ParentId);
        Assert.True(thread.Comments[0].Mine);

        // Apagar o comentário mantém o lugar da resposta.
        Assert.Equal(HttpStatusCode.NotFound, (await ana.DeleteAsync($"/api/comments/{c1.Id}")).StatusCode);
        (await bia.DeleteAsync($"/api/comments/{c1.Id}")).EnsureSuccessStatusCode();
        thread = (await bia.GetFromJsonAsync<PostThread>($"/api/posts/{post.Id}", Json))!;
        Assert.True(thread.Comments[0].Deleted);
        Assert.Null(thread.Comments[0].Text);
        Assert.Null(thread.Comments[0].Author);
        Assert.Equal(1, thread.Post.CommentCount);

        // Perfil público.
        var profile = (await bia.GetFromJsonAsync<ProfileDto>($"/api/users/{anaAuth.User.Id}", Json))!;
        Assert.Equal("Ana", profile.Name);
        Assert.Equal(1, profile.PostCount);
        Assert.False(profile.Mine);
        Assert.Equal(5, profile.TotalMinutes);
        var day = Assert.Single(profile.Days);
        Assert.InRange(day.Seconds, 299, 300);
        Assert.Equal(3, day.Pages);
        var userPosts = (await bia.GetFromJsonAsync<FeedPage>($"/api/users/{anaAuth.User.Id}/posts", Json))!;
        Assert.Single(userPosts.Posts);

        // Só o autor apaga o post.
        Assert.Equal(HttpStatusCode.NotFound, (await bia.DeleteAsync($"/api/posts/{post.Id}")).StatusCode);
        (await ana.DeleteAsync($"/api/posts/{post.Id}")).EnsureSuccessStatusCode();
        Assert.Empty((await anon.GetFromJsonAsync<FeedPage>("/api/feed", Json))!.Posts);
        _ = biaAuth;
    }

    [PostgresFact]
    public async Task Rejects_empty_posts_and_requires_login()
    {
        await using var factory = _db.CreateFactory();
        var (ana, _) = await LidoDatabaseFixture.SignUpAsync(factory, "ana@example.com");
        var empty = await ana.PostAsJsonAsync("/api/posts", new { clientId = "x", bookTitle = "Livro" });
        Assert.Equal(HttpStatusCode.BadRequest, empty.StatusCode);
        var noBook = await ana.PostAsJsonAsync("/api/posts", new { clientId = "x", text = "oi" });
        Assert.Equal(HttpStatusCode.BadRequest, noBook.StatusCode);
        var anon = await factory.CreateClient().PostAsJsonAsync("/api/posts", NewPost());
        Assert.Equal(HttpStatusCode.Unauthorized, anon.StatusCode);
    }

    [PostgresFact]
    public async Task Three_reports_hide_a_post_except_for_its_author()
    {
        await using var factory = _db.CreateFactory();
        var (ana, _) = await LidoDatabaseFixture.SignUpAsync(factory, "ana@example.com");
        var post = (await (await ana.PostAsJsonAsync("/api/posts", NewPost())).Content.ReadFromJsonAsync<PostDto>(Json))!;

        // A própria autora não denuncia o próprio post.
        Assert.Equal(HttpStatusCode.NotFound, (await ana.PostAsJsonAsync("/api/reports", new { targetType = "post", targetId = post.Id })).StatusCode);

        HttpClient? last = null;
        for (var i = 0; i < SocialLimits.HideAfterReports; i++)
        {
            var (c, _) = await LidoDatabaseFixture.SignUpAsync(factory, $"r{i}@example.com");
            (await c.PostAsJsonAsync("/api/reports", new { targetType = "post", targetId = post.Id, reason = "spam" })).EnsureSuccessStatusCode();
            // Denunciar de novo não conta duas vezes.
            (await c.PostAsJsonAsync("/api/reports", new { targetType = "post", targetId = post.Id })).EnsureSuccessStatusCode();
            // Quem denunciou para de ver o post na hora.
            Assert.Empty((await c.GetFromJsonAsync<FeedPage>("/api/feed", Json))!.Posts);
            last = c;
        }
        // Escondido para todo mundo (inclusive quem não denunciou)...
        var (other, _) = await LidoDatabaseFixture.SignUpAsync(factory, "outra@example.com");
        Assert.Empty((await other.GetFromJsonAsync<FeedPage>("/api/feed", Json))!.Posts);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"/api/posts/{post.Id}")).StatusCode);
        Assert.Empty((await factory.CreateClient().GetFromJsonAsync<FeedPage>("/api/feed", Json))!.Posts);
        _ = last;
        // ...menos para a autora.
        Assert.Single((await ana.GetFromJsonAsync<FeedPage>("/api/feed", Json))!.Posts);
    }

    [PostgresFact]
    public async Task Avatar_upload_and_download()
    {
        await using var factory = _db.CreateFactory();
        var (ana, auth) = await LidoDatabaseFixture.SignUpAsync(factory, "ana@example.com");
        var notJpeg = await ana.PutAsync("/api/me/avatar", new ByteArrayContent([1, 2, 3, 4]));
        Assert.Equal(HttpStatusCode.BadRequest, notJpeg.StatusCode);

        byte[] jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3];
        var content = new ByteArrayContent(jpeg);
        content.Headers.ContentType = new MediaTypeHeaderValue("image/jpeg");
        (await ana.PutAsync("/api/me/avatar", content)).EnsureSuccessStatusCode();

        var profile = (await ana.GetFromJsonAsync<ProfileDto>($"/api/users/{auth.User.Id}", Json))!;
        Assert.NotNull(profile.AvatarVersion);
        Assert.True(profile.Mine);
        var bytes = await factory.CreateClient().GetByteArrayAsync($"/api/users/{auth.User.Id}/avatar?v={profile.AvatarVersion}");
        Assert.Equal(jpeg, bytes);

        (await ana.DeleteAsync("/api/me/avatar")).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.NotFound, (await ana.GetAsync($"/api/users/{auth.User.Id}/avatar")).StatusCode);
    }

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        Converters = { new System.Text.Json.Serialization.JsonStringEnumConverter(JsonNamingPolicy.CamelCase) },
    };
}
