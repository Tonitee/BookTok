# BookTok API (ASP.NET Core)

API do BookTok: conversões de arquivos e, nas próximas etapas, o catálogo.

| Endpoint | O quê |
|---|---|
| `GET /health` | verificação de saúde |
| `GET /api/status` | versão e recursos disponíveis |
| `GET /api/catalog/search?q=&kind=book\|comic&page=&source=ol\|gb\|cv` | busca nas fontes em paralelo, junta e remove duplicados; `sources` diz quais falharam e por quê |
| `GET /api/catalog/items/{id}` | detalhes (descrição em texto, autores, capa grande) |
| `GET /api/catalog/sources` | fontes disponíveis e se estão configuradas |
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
    Catalog/              # busca e detalhes; Providers/ com uma classe por API
tests/BookTok.Api.Tests/  # testes de integração com WebApplicationFactory
```

Cada recurso fica numa pasta em `Features/` com seus endpoints (minimal APIs),
modelos e serviços, e é registrado em `Program.cs` com um `Map...Endpoints()`.

## Catálogo

| Fonte | Livros | Quadrinhos | Chave |
|---|---|---|---|
| [Open Library](https://openlibrary.org/developers/api) | ✅ | ✅ (assuntos de HQ/mangá) | não precisa |
| [Google Books](https://developers.google.com/books) | ✅ | ✅ (`subject:comics`) | opcional (`Catalog:GoogleBooks:ApiKey`), aumenta a cota |
| [Comic Vine](https://comicvine.gamespot.com/api/) | | ✅ (volumes/séries) | obrigatória e gratuita (`Catalog:ComicVine:ApiKey`) |

Só informações e capas: o backend não baixa nem serve livros. As respostas ficam
em cache por 30 minutos (`Catalog:CacheMinutes`), o que ajuda com o limite da
Comic Vine (cerca de 200 requisições por hora). Sem a chave da Comic Vine, a busca
de quadrinhos segue com as outras fontes e avisa no campo `sources`.

Chaves de API vão em
[user secrets](https://learn.microsoft.com/aspnet/core/security/app-secrets)
no desenvolvimento, nunca no repositório.
