# BookTok API (ASP.NET Core)

API do BookTok: conversões de arquivos (CBR → CBZ, PDF → EPUB) e catálogo.

| Endpoint | O quê |
|---|---|
| `GET /health` | verificação de saúde |
| `GET /api/status` | versão e recursos disponíveis |
| `GET /api/catalog/search?q=&kind=book\|comic&page=&source=ol\|gb\|cv` | busca nas fontes em paralelo, junta e remove duplicados; `sources` diz quais falharam e por quê |
| `GET /api/catalog/items/{id}` | detalhes (descrição em texto, autores, capa grande) |
| `GET /api/catalog/sources` | fontes disponíveis e se estão configuradas |
| `POST /api/conversions/pdf-to-epub` | recebe `file` (PDF) e, opcionalmente, `title`, `author` e `language`; devolve um EPUB 3. Os cabeçalhos `X-BookTok-Pages`, `-Chapters` e `-Images` resumem o resultado |
| `POST /api/conversions/cbr-to-cbz` | recebe `file` (multipart) em RAR/ZIP/7z/TAR e devolve um CBZ só com as imagens e o `ComicInfo.xml` ([SharpCompress](https://github.com/adamhathcock/sharpcompress)) |

```bash
dotnet run --project src/BookTok.Api   # http://localhost:5080
# Para usar no celular (mesma rede Wi-Fi), aceite conexões da rede:
dotnet run --project src/BookTok.Api --launch-profile lan   # http://0.0.0.0:5080
dotnet test
```

## Estrutura

```
BookTok.slnx
src/BookTok.Api/
  Program.cs              # configuração e registro dos endpoints
  Features/
    Status/               # GET /api/status
    Conversion/           # CBR -> CBZ e PDF -> EPUB (Epub/ = gerador de EPUB)
    Catalog/              # busca e detalhes; Providers/ com uma classe por API
tests/BookTok.Api.Tests/  # testes de integração com WebApplicationFactory
```

Cada recurso fica numa pasta em `Features/` com seus endpoints (minimal APIs),
modelos e serviços, e é registrado em `Program.cs` com um `Map...Endpoints()`.

## PDF → EPUB

Feito com [PdfPig](https://github.com/UglyToad/PdfPig) (Apache 2.0) e um gerador
de EPUB próprio (`Features/Conversion/Epub`). O EPUB gerado passa no
[EPUBCheck](https://www.w3.org/publishing/epubcheck/) sem erros.

1. Extrai as palavras de cada página, agrupa em blocos (Docstrum) e ordena na ordem
   de leitura (funciona com colunas).
2. Remove cabeçalhos e rodapés que se repetem nas margens e os números de página.
3. Junta as linhas de cada bloco, desfazendo a hifenização de fim de linha, e junta
   parágrafos que continuam na página seguinte.
4. Títulos são blocos curtos com fonte bem maior que a do corpo (h1/h2).
5. Capítulos: usa os marcadores (sumário) do PDF. Sem eles, usa os títulos. Sem
   títulos, divide a cada 10 páginas.
6. Imagens maiores que 1 polegada entram no texto (JPEG direto, outras como PNG).
   Uma imagem grande na primeira página vira capa.

Limites: PDF escaneado (sem texto) retorna 422, porque precisaria de OCR. Tabelas,
notas de rodapé e layouts de revista ficam como parágrafos simples. PDF com
senha retorna 400.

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
