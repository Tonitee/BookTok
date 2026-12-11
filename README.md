# BookTok

App pessoal para ler livros e quadrinhos: leitor completo de PDF, EPUB e CBZ/CBR,
conversor de PDF para EPUB e catálogo de livros e quadrinhos via APIs gratuitas.

## Estrutura do repositório

```
app/      # app Flutter (Android, iOS, Windows, macOS, Linux)
backend/  # API ASP.NET Core (.NET 10)
deploy/   # produção: docker-compose (API + Postgres + Cloudflare Tunnel) e guia
```

## Roteiro

| Etapa | O quê | Onde | Status |
|---|---|---|---|
| 1 | Base do repositório e biblioteca local (importar PDF, EPUB, CBZ, CBR) | app + backend | ✅ |
| 2 | Leitor completo de PDF, EPUB e CBZ/CBR | app + backend (CBR→CBZ) | ✅ |
| 3 | Catálogo (Open Library, Google Books, Comic Vine), só informações e capas | backend + app | ✅ |
| 4 | Conversor de PDF para EPUB | backend + app | ✅ |
| 5 | Leitura guiada de quadrinhos, com zoom nos quadros e balões na ordem de leitura | app | ✅ |

## Começando

Requisitos: [Flutter](https://docs.flutter.dev/get-started/install) (stable) e
[.NET 10 SDK](https://dotnet.microsoft.com/download).

```bash
# App
cd app
flutter pub get
flutter run

# Backend
cd backend
dotnet run --project src/BookTok.Api   # http://localhost:5080
# Para usar no celular (mesma rede Wi-Fi), aceite conexões da rede:
dotnet run --project src/BookTok.Api --launch-profile lan   # http://0.0.0.0:5080
dotnet test
```

Endpoints atuais do backend:

- `GET /health`: verificação de saúde
- `GET /api/status`: versão da API e recursos disponíveis
- `POST /api/conversions/cbr-to-cbz`: converte CBR (RAR) em CBZ
- `POST /api/conversions/pdf-to-epub`: converte PDF com texto em EPUB
- `GET /api/catalog/search?q=...&kind=book|comic`: busca no catálogo
- `GET /api/catalog/items/{id}`: detalhes de um item

Para quadrinhos da Comic Vine, crie uma chave gratuita em
<https://comicvine.gamespot.com/api/> e configure no backend:

```bash
cd backend
dotnet user-secrets --project src/BookTok.Api set "Catalog:ComicVine:ApiKey" "SUA_CHAVE"
```
- `GET /openapi/v1.json`: especificação OpenAPI (só em desenvolvimento)

## Servidor na internet

A API roda na VM grátis do Google Cloud (e2-micro), com Postgres e Cloudflare Tunnel,
e é atualizada pelo GitHub Actions a cada push na `main`. Passo a passo em
[deploy/README.md](deploy/README.md). Quando o servidor tem `Api__Key` configurada,
as rotas `/api` exigem o cabeçalho `X-Api-Key` (o app manda a chave salva em Configurações).

Mais detalhes em [app/README.md](app/README.md) e [backend/README.md](backend/README.md).
