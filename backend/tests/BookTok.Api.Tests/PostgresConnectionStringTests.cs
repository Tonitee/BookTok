using BookTok.Api.Features.Database;
using Microsoft.AspNetCore.Hosting;
using Npgsql;

namespace BookTok.Api.Tests;

public class PostgresConnectionStringTests
{
    [Fact]
    public void Url_do_Neon_vira_connection_string_do_Npgsql()
    {
        var result = PostgresConnectionString.Normalize(
            "postgresql://booktok_owner:s3nh%40forte@ep-cool-1234.us-east-1.aws.neon.tech/booktok?sslmode=require&channel_binding=require");

        var cs = new NpgsqlConnectionStringBuilder(result);
        Assert.Equal("ep-cool-1234.us-east-1.aws.neon.tech", cs.Host);
        Assert.Equal(5432, cs.Port);
        Assert.Equal("booktok", cs.Database);
        Assert.Equal("booktok_owner", cs.Username);
        Assert.Equal("s3nh@forte", cs.Password);
        Assert.Equal(SslMode.Require, cs.SslMode);
    }

    [Fact]
    public void Connection_string_do_Npgsql_fica_igual()
    {
        const string value = "Host=db;Database=booktok;Username=booktok;Password=x";
        Assert.Equal(value, PostgresConnectionString.Normalize(value));
    }
}

public class HealthWithDatabaseTests(Microsoft.AspNetCore.Mvc.Testing.WebApplicationFactory<Program> baseFactory)
    : IClassFixture<Microsoft.AspNetCore.Mvc.Testing.WebApplicationFactory<Program>>
{
    [Fact]
    public async Task Banco_fora_do_ar_nao_derruba_health_so_health_db()
    {
        var factory = baseFactory.WithWebHostBuilder(b =>
            b.UseSetting("ConnectionStrings:Postgres", "postgresql://u:p@127.0.0.1:1/x?sslmode=disable"));
        var client = factory.CreateClient();

        Assert.Equal(System.Net.HttpStatusCode.OK, (await client.GetAsync("/health")).StatusCode);
        Assert.Equal(System.Net.HttpStatusCode.ServiceUnavailable, (await client.GetAsync("/health/db")).StatusCode);
    }
}
