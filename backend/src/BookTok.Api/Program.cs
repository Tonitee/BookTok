using BookTok.Api.Features.Status;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddOpenApi();
builder.Services.AddHealthChecks();
builder.Services.AddProblemDetails();

// O app Flutter roda fora do navegador, mas liberamos CORS em desenvolvimento
// para facilitar testes com ferramentas web.
builder.Services.AddCors(options =>
    options.AddDefaultPolicy(policy => policy.AllowAnyOrigin().AllowAnyHeader().AllowAnyMethod()));

var app = builder.Build();

app.UseExceptionHandler();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
    app.UseCors();
}

app.MapHealthChecks("/health");

var api = app.MapGroup("/api");
api.MapStatusEndpoints();
// Próximas etapas:
// api.MapCatalogEndpoints();     // etapa 3: Open Library, Google Books, Comic Vine
// api.MapConversionEndpoints();  // etapa 4: PDF -> EPUB

app.Run();

// Exposto para os testes de integração (WebApplicationFactory).
public partial class Program;
