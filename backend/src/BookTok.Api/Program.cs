using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Conversion;
using BookTok.Api.Features.Security;
using BookTok.Api.Features.Status;
using Microsoft.AspNetCore.Http.Features;
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddOpenApi();
builder.Services.ConfigureHttpJsonOptions(o =>
    o.SerializerOptions.Converters.Add(new System.Text.Json.Serialization.JsonStringEnumConverter(System.Text.Json.JsonNamingPolicy.CamelCase)));
var healthChecks = builder.Services.AddHealthChecks();
// Em produção o Postgres roda ao lado da API (deploy/docker-compose.yml).
if (builder.Configuration.GetConnectionString("Postgres") is { Length: > 0 } postgres)
    healthChecks.AddNpgSql(postgres, name: "postgres");
builder.Services.AddProblemDetails();
builder.Services.AddConversion();
builder.Services.AddCatalog(builder.Configuration);

// Uploads grandes (quadrinhos e PDFs).
builder.WebHost.ConfigureKestrel(o => o.Limits.MaxRequestBodySize = ConversionEndpoints.MaxUploadBytes);
builder.Services.Configure<FormOptions>(o => o.MultipartBodyLengthLimit = ConversionEndpoints.MaxUploadBytes);

// Em produção a API fica atrás do Cloudflare Tunnel (proxy na mesma rede Docker).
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

app.MapHealthChecks("/health");

var api = app.MapGroup("/api").AddEndpointFilter<ApiKeyEndpointFilter>();
api.MapStatusEndpoints();
api.MapConversionEndpoints();
api.MapCatalogEndpoints();

app.Run();

// Exposto para os testes de integração (WebApplicationFactory).
public partial class Program;
