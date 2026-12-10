using System.Net;
using System.Net.Http.Json;
using BookTok.Api.Features.Status;
using Microsoft.AspNetCore.Mvc.Testing;

namespace BookTok.Api.Tests;

public class StatusEndpointTests(WebApplicationFactory<Program> factory)
    : IClassFixture<WebApplicationFactory<Program>>
{
    [Fact]
    public async Task Health_retorna_ok()
    {
        var client = factory.CreateClient();
        var response = await client.GetAsync("/health");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task Status_informa_nome_versao_e_recursos()
    {
        var client = factory.CreateClient();
        var status = await client.GetFromJsonAsync<StatusResponse>("/api/status");

        Assert.NotNull(status);
        Assert.Equal("BookTok API", status.Name);
        Assert.Equal("0.1.0", status.Version);
        Assert.True(status.Features["catalog"]);
        Assert.True(status.Features["cbrToCbz"]);
    }
}
