using BookTok.Api.Features.Accounts;
using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Conversion;
using BookTok.Api.Features.Data;
using BookTok.Api.Features.Database;
using BookTok.Api.Features.Identify;
using BookTok.Api.Features.Security;
using BookTok.Api.Features.Shelf;
using BookTok.Api.Features.Social;
using BookTok.Api.Features.Status;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.AspNetCore.Http.Features;
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddOpenApi();
builder.Services.ConfigureHttpJsonOptions(o =>
    o.SerializerOptions.Converters.Add(new System.Text.Json.Serialization.JsonStringEnumConverter(System.Text.Json.JsonNamingPolicy.CamelCase)));
var healthChecks = builder.Services.AddHealthChecks();
// Postgres (Neon em produção). Conferido só em /health/db, para que o banco
// dormindo ou fora do ar não derrube a API nem o health check do Render.
if (builder.Configuration.GetConnectionString("Postgres") is { Length: > 0 } postgres)
    healthChecks.AddNpgSql(PostgresConnectionString.Normalize(postgres), name: "postgres", tags: ["db"]);
builder.Services.AddProblemDetails();
builder.Services.AddConversion();
builder.Services.AddCatalog(builder.Configuration);
builder.Services.AddLidoData(builder.Configuration);
builder.Services.AddAccounts(builder.Configuration);
builder.Services.AddIdentify();
builder.Services.AddLidoRateLimits();
builder.Services.AddSingleton(TimeProvider.System);

// Uploads grandes (quadrinhos e PDFs).
builder.WebHost.ConfigureKestrel(o => o.Limits.MaxRequestBodySize = ConversionEndpoints.MaxUploadBytes);
builder.Services.Configure<FormOptions>(o => o.MultipartBodyLengthLimit = ConversionEndpoints.MaxUploadBytes);

// Em produção a API fica atrás do proxy do Render (ou de um túnel da Cloudflare).
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    o.KnownIPNetworks.Clear();
    o.KnownProxies.Clear();
});

// O app Flutter roda fora do navegador, mas liberamos CORS em desenvolvimento
// para facilitar testes com ferramentas web.
builder.Services.AddCors(options =>
    options.AddDefaultPolicy(policy => policy.AllowAnyOrigin().AllowAnyHeader().AllowAnyMethod()));

var app = builder.Build();

app.UseForwardedHeaders();

app.UseExceptionHandler(new ExceptionHandlerOptions
{
    // Requisições malformadas (ex.: upload sem arquivo) são erro do cliente.
    StatusCodeSelector = ex => ex is BadHttpRequestException bad ? bad.StatusCode : StatusCodes.Status500InternalServerError,
});

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
    app.UseCors();
}

app.UseAuthentication();
app.UseAuthorization();
app.UseRateLimiter();

app.MapHealthChecks("/health", new HealthCheckOptions { Predicate = check => !check.Tags.Contains("db") });
app.MapHealthChecks("/health/db", new HealthCheckOptions { Predicate = check => check.Tags.Contains("db") });

var api = app.MapGroup("/api").RequireRateLimiting(RateLimits.Api);
api.MapStatusEndpoints();
api.MapConversionEndpoints();
api.MapCatalogEndpoints();
api.MapIdentifyEndpoints();
api.MapAccountEndpoints();
api.MapShelfEndpoints();
api.MapSocialEndpoints();

await app.MigrateLidoDataAsync();

await app.RunAsync();

// Exposto para os testes de integração (WebApplicationFactory).
public partial class Program;
