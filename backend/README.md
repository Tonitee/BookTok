# BookTok API (ASP.NET Core)

API que vai servir o catálogo (etapa 3) e o conversor de PDF para EPUB (etapa 4).
Por enquanto expõe só saúde e status.

```bash
dotnet run --project src/BookTok.Api   # http://localhost:5080
dotnet test
```

## Estrutura

```
BookTok.slnx
src/BookTok.Api/
  Program.cs              # configuração e registro dos endpoints
  Features/
    Status/               # GET /api/status
    (Catalog/)            # etapa 3: Open Library, Google Books, Comic Vine
    (Conversion/)         # etapa 4: PDF -> EPUB
tests/BookTok.Api.Tests/  # testes de integração com WebApplicationFactory
```

Cada recurso fica numa pasta em `Features/` com seus endpoints (minimal APIs),
modelos e serviços, e é registrado em `Program.cs` com um `Map...Endpoints()`.

Chaves de API (ex.: Comic Vine) vão em
[user secrets](https://learn.microsoft.com/aspnet/core/security/app-secrets)
no desenvolvimento, nunca no repositório.
