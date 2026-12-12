# Colocar a API do BookTok na internet (Render + Neon, grátis)

A API roda no plano grátis do **Render** (a partir do `Dockerfile` do
repositório) e o banco Postgres fica no plano grátis do **Neon**. Nenhum dos
dois pede cartão. Cada push na `main` que mexe no backend é publicado sozinho
depois que o CI passa.

```
celular ──HTTPS──> Render (booktok-api.onrender.com) ──> API ASP.NET Core (Docker)
                                                       └──> Neon (Postgres, quando o app usar banco)
```

O acervo fica no celular. O servidor só faz as buscas do catálogo e as
conversões (PDF para EPUB e CBR para CBZ).

## O que é grátis e o que muda no uso (conferido em dez/2026)

- **Render Free:** 512 MB de RAM e 0,1 CPU, 750 horas por mês (dá para o mês
  inteiro com um serviço só) e HTTPS incluído.
  **A API dorme depois de 15 minutos sem uso**, e o primeiro pedido depois disso
  leva **cerca de 1 minuto**. O app já espera até 90 s e avisa que o servidor
  está acordando. Conversões de arquivos grandes ficam mais lentas por causa da
  CPU pequena. [Fonte](https://render.com/docs/free)
- **Neon Free:** 1 GB por projeto e 100 horas de computação por mês. O banco
  dorme depois de 5 minutos e acorda sozinho em menos de um segundo. Não expira.
  [Fonte](https://neon.com/pricing)
- O Postgres do próprio Render **não** serve: no plano grátis ele é apagado
  depois de 30 dias. Por isso o banco fica no Neon.

---

## 1. Criar o banco no Neon (opcional por enquanto)

O app ainda não grava nada no banco. Dá para pular este passo agora e voltar
quando os recursos sociais chegarem.

1. Acesse <https://neon.com> > **Sign up** (dá para entrar com o GitHub).
2. Crie um projeto chamado `booktok`, com Postgres **17** e região
   **AWS US East 1 (N. Virginia)**, que fica ao lado da API no Render.
3. No painel do projeto, clique em **Connect** e copie a **connection string**
   (começa com `postgresql://`). Guarde, ela vai no passo 2.

## 2. Criar a API no Render

1. Acesse <https://render.com> > **Get Started** e entre **com o GitHub**.
   Autorize o Render a ver o repositório `booktok`.
2. No painel: **New** > **Blueprint** > escolha o repositório `booktok`. O
   Render lê o arquivo `render.yaml` e já mostra o serviço `booktok-api`
   (Docker, plano Free, região Virginia).
3. Ele pede os valores que só você tem (pode deixar vazio o que não tiver):
   - `ConnectionStrings__Postgres`: a connection string do Neon (passo 1).
   - `Catalog__ComicVine__ApiKey`: sua chave da Comic Vine
     (crie em <https://comicvine.gamespot.com/api/>).
   - `Catalog__GoogleBooks__ApiKey`: opcional.
4. Clique em **Apply** / **Deploy Blueprint**. O primeiro build leva uns
   5 minutos.
5. Quando ficar **Live**, o endereço aparece no topo do serviço, algo como
   `https://booktok-api.onrender.com` (o Render pode acrescentar letras no fim
   do nome). Abra `https://SEU-ENDERECO/health`: deve mostrar `Healthy`.
   Com o banco configurado, `https://SEU-ENDERECO/health/db` também mostra
   `Healthy`.

## 3. Pegar a chave de acesso

A API só responde ao app com a chave certa (cabeçalho `X-Api-Key`). O Render
gerou uma no passo 2.

No serviço `booktok-api` > **Environment** > `Api__Key` > clique no olho para
ver e copie. **Não publique essa chave em lugar nenhum.**

## 4. Apontar o app para o servidor

1. No GitHub: repositório > **Settings** > **Secrets and variables** >
   **Actions** > aba **Variables** > **New repository variable**:
   - Nome: `BACKEND_URL`
   - Valor: o endereço do passo 2 (ex.: `https://booktok-api.onrender.com`)
2. O próximo APK gerado depois de um merge na `main` já vem apontando para o
   servidor.
3. No celular: **Configurações** > cole a **Chave de acesso** do passo 3 >
   **Salvar e testar**. Se o servidor estiver dormindo, o teste demora até um
   minuto na primeira vez.

A chave não vai dentro do APK de propósito: os APKs gerados no Actions de um
repositório público podem ser baixados por qualquer pessoa logada no GitHub.

Enquanto não tiver um APK novo, dá para colar o endereço direto no campo
**Endereço do backend**, em Configurações.

## 5. (Opcional) Usar o seu domínio da Cloudflare

1. No Render: serviço > **Settings** > **Custom Domains** > **Add** >
   `api.seudominio.com`.
2. Na Cloudflare: **DNS** > **Add record**: tipo `CNAME`, nome `api`, destino
   o endereço `*.onrender.com` do serviço, **Proxy status: DNS only** (nuvem
   cinza). Com a nuvem laranja, a Cloudflare grátis limita uploads a 100 MB, o
   que atrapalha quadrinhos grandes.
3. Volte ao Render e clique em **Verify**. O certificado HTTPS sai sozinho.
4. Troque `BACKEND_URL` (passo 4) para `https://api.seudominio.com`.

---

## Dia a dia

- **Publicar mudanças:** é só fazer merge na `main`. O Render espera o CI passar
  e publica (veja em **Events** no serviço).
- **Logs:** serviço > **Logs**.
- **Trocar chave ou variáveis:** serviço > **Environment** > editar > **Save**
  (o Render reinicia a API).
- **Backup do banco:** no Neon, os planos grátis guardam um histórico curto
  para restaurar. Quando houver dados importantes, rode no seu PC:
  `pg_dump "CONNECTION_STRING_DO_NEON" | gzip > backup.sql.gz`.

## Problemas comuns

- **App diz que o servidor não respondeu:** ele estava dormindo. Tente de novo
  em um minuto.
- **"Chave de acesso inválida":** a chave em Configurações não bate com
  `Api__Key` no Render.
- **Build falhou no Render:** veja **Events** > o deploy com erro > **Logs**.
- **Upload grande falha:** o Render não documenta um limite de tamanho, mas a
  CPU do plano grátis é pequena. Se um quadrinho muito grande falhar, me avise.

## Alternativa: rodar no seu PC ou numa VPS

`deploy/docker-compose.yml` sobe a API, um Postgres e o Cloudflare Tunnel, sem
abrir portas. Copie `deploy/.env.example` para `deploy/.env`, preencha e rode
`docker compose up -d --build` dentro de `deploy/`.

## Contas e login com Google (opcional)

As contas do app (e-mail e senha) usam o banco do Neon e funcionam assim que
`ConnectionStrings__Postgres` estiver configurada. As tabelas são criadas
sozinhas quando a API sobe. Os tokens de login são assinados com
`Auth__JwtKey` (o Render gera); se ela não existir, a API usa uma derivada da
`Api__Key`.

O botão **Continuar com Google** só aparece no app quando o servidor tem um
client ID do Google:

1. No [Google Cloud Console](https://console.cloud.google.com/) crie um
   projeto e, em **APIs e serviços > Tela de consentimento OAuth**, configure
   o app como **Externo**.
2. Em **Credenciais > Criar credenciais > ID do cliente OAuth**, crie:
   - um do tipo **Aplicativo da Web** (é o que vai para o servidor);
   - um do tipo **Android**, com o pacote `io.github.tonitee.lido` e o SHA-1
     da chave que assina o APK (`keytool -list -v -keystore sua-chave.jks`).
3. No Render, em `booktok-api` > **Environment**, preencha
   `Auth__GoogleClientIds` com o client ID **da Web**
   (`xxxx.apps.googleusercontent.com`). Não precisa gerar outro APK.
