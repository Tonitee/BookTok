using System.Net;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;

namespace BookTok.Api.Tests;

public class RateLimitTests(WebApplicationFactory<Program> baseFactory)
    : IClassFixture<WebApplicationFactory<Program>>
{
    [Fact]
    public async Task Api_nao_exige_chave_mesmo_com_Api_Key_antiga_no_servidor()
    {
        var factory = baseFactory.WithWebHostBuilder(b => b.UseSetting("Api:Key", "chave-antiga"));
        var response = await factory.CreateClient().GetAsync("/api/status");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task Pedidos_demais_do_mesmo_IP_recebem_429()
    {
        var factory = baseFactory.WithWebHostBuilder(b => b.UseSetting("RateLimits:ApiPerMinute", "2"));
        var client = factory.CreateClient();
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/status")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/status")).StatusCode);
        Assert.Equal(HttpStatusCode.TooManyRequests, (await client.GetAsync("/api/status")).StatusCode);
        // /health fica fora do limite (o Render confere o tempo todo).
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/health")).StatusCode);
    }

    [Fact]
    public async Task Conversoes_tem_limite_proprio()
    {
        var factory = baseFactory.WithWebHostBuilder(b => b.UseSetting("RateLimits:ConversionsPerMinute", "1"));
        var client = factory.CreateClient();
        var first = await client.PostAsync("/api/conversions/pdf-to-epub", new MultipartFormDataContent());
        Assert.NotEqual(HttpStatusCode.TooManyRequests, first.StatusCode);
        var second = await client.PostAsync("/api/conversions/pdf-to-epub", new MultipartFormDataContent());
        Assert.Equal(HttpStatusCode.TooManyRequests, second.StatusCode);
    }
}
