# BookTok API (ASP.NET Core)

API do BookTok: conversões de arquivos e, nas próximas etapas, o catálogo.

| Endpoint | O quê |
|---|---|
| `GET /health` | verificação de saúde |
| `GET /api/status` | versão e recursos disponíveis |
| `POST /api/conversions/cbr-to-cbz` | recebe `file` (multipart) em RAR/ZIP/7z/TAR e devolve um CBZ só com as imagens e o `ComicInfo.xml` ([SharpCompress](https://github.com/adamhathcock/sharpcompress)) |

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
    Conversion/           # CBR -> CBZ (e PDF -> EPUB na etapa 4)
    (Catalog/)            # etapa 3: Open Library, Google Books, Comic Vine
tests/BookTok.Api.Tests/  # testes de integração com WebApplicationFactory
```

Cada recurso fica numa pasta em `Features/` com seus endpoints (minimal APIs),
modelos e serviços, e é registrado em `Program.cs` com um `Map...Endpoints()`.

Chaves de API (ex.: Comic Vine) vão em
[user secrets](https://learn.microsoft.com/aspnet/core/security/app-secrets)
no desenvolvimento, nunca no repositório.
