using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Conversion;
using BookTok.Api.Features.Status;
using Microsoft.AspNetCore.Http.Features;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddOpenApi();
builder.Services.ConfigureHttpJsonOptions(o =>
    o.SerializerOptions.Converters.Add(new System.Text.Json.Serialization.JsonStringEnumConverter(System.Text.Json.JsonNamingPolicy.CamelCase)));
builder.Services.AddHealthChecks();
builder.Services.AddProblemDetails();
builder.Services.AddConversion();
builder.Services.AddCatalog(builder.Configuration);

// Uploads grandes (quadrinhos e PDFs).
builder.WebHost.ConfigureKestrel(o => o.Limits.MaxRequestBodySize = ConversionEndpoints.MaxUploadBytes);
builder.Services.Configure<FormOptions>(o => o.MultipartBodyLengthLimit = ConversionEndpoints.MaxUploadBytes);

// O app Flutter roda fora do navegador, mas liberamos CORS em desenvolvimento
// para facilitar testes com ferramentas web.
builder.Services.AddCors(options =>
    options.AddDefaultPolicy(policy => policy.AllowAnyOrigin().AllowAnyHeader().AllowAnyMethod()));

var app = builder.Build();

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

var api = app.MapGroup("/api");
api.MapStatusEndpoints();
api.MapConversionEndpoints();
api.MapCatalogEndpoints();

app.Run();

// Exposto para os testes de integração (WebApplicationFactory).
public partial class Program;
