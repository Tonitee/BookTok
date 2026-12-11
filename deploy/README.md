# Colocar a API do BookTok na internet (Google Cloud grátis + Cloudflare)

Este guia leva a API do seu computador para a VM gratuita do Google Cloud
(e2-micro), com o Postgres na mesma máquina e a Cloudflare na frente (HTTPS e
domínio próprio). Nenhuma porta web fica aberta na VM: o **Cloudflare Tunnel**
sai da VM até a Cloudflare e as requisições voltam por ele.

```
celular ──HTTPS──> Cloudflare (api.seudominio.com) ──túnel──> VM Google (e2-micro, EUA)
                                                             ├─ cloudflared
                                                             ├─ api  (ASP.NET Core, :8080 interno)
                                                             └─ db   (Postgres 17, volume pgdata)
```

Depois de pronto, cada push na `main` que mexe em `backend/` ou `deploy/` gera a
imagem no GitHub Actions e atualiza a VM sozinha.

> Troque `seudominio.com` pelo seu domínio em todos os passos.

## O que o Google dá de graça (conferido em dez/2026)

- **1 VM e2-micro** (2 vCPU compartilhadas, 1 GB de RAM) ligada o mês todo,
  **só** nas regiões `us-east1` (Carolina do Sul, a mais perto do Brasil),
  `us-central1` ou `us-west1`.
- **30 GB de disco "Standard"** (o console sugere "Balanced", que é pago).
- **1 GB/mês de tráfego de saída**. O acervo fica no celular; o servidor só
  devolve buscas do catálogo (texto) e conversões que você pedir, então sobra.
- **O que pode ser cobrado:** o IP público da VM (IPv4) custa cerca de
  **US$ 3,65/mês** pela tabela do Google, e o plano grátis não diz que ele está
  incluído. Nos primeiros 90 dias isso sai dos US$ 300 de crédito de boas-vindas.
  Depois, confira em **Faturamento > Relatórios** quanto está vindo.

Fonte: [Free Google Cloud features](https://docs.cloud.google.com/free).

A API e o Postgres juntos usam ~120 MB de RAM parados; o resto fica para as
conversões, com uma folga de swap (passo 5).

---

## 1. Criar a conta no Google Cloud

1. Acesse <https://console.cloud.google.com/freetrial> com sua conta Google.
2. Tipo de conta: **Pessoa física / Individual**, com seu CPF, endereço e cartão.
3. Crie um projeto chamado `booktok` (o console pede na primeira vez; se não
   pedir, use o seletor de projetos no topo > **Novo projeto**).

## 2. Ativar a conta completa e criar um alerta de gasto

Ao fim dos 90 dias do teste grátis, se a conta não for ativada, **a VM é
desligada e apagada depois de 30 dias**. Ativar não gasta nada além do que
passar dos limites grátis (e o crédito de US$ 300 continua valendo).

1. No topo do console, clique em **Ativar** (ou ☰ > **Faturamento** > **Visão
   geral** > **Fazer upgrade**).
2. ☰ > **Faturamento** > **Orçamentos e alertas** > **Criar orçamento**: valor
   **US$ 5**, alertas em 50%, 90% e 100%. Assim você fica sabendo se algo
   começar a cobrar.

## 3. Criar uma chave SSH no seu computador

No terminal (PowerShell no Windows, Terminal no Mac/Linux):

```bash
ssh-keygen -t ed25519 -C booktok -f ~/.ssh/booktok_vm
```

Isso cria `~/.ssh/booktok_vm` (privada, **nunca compartilhe**) e
`~/.ssh/booktok_vm.pub` (pública). Mostre a pública e copie a linha inteira:

```bash
cat ~/.ssh/booktok_vm.pub
```

## 4. Criar a VM (pelo Cloud Shell, para não errar nenhuma opção)

No console, clique no ícone **>_** (Ativar o Cloud Shell) no canto de cima.
No terminal que abre, rode (troque `COLE_AQUI` pela linha do passo 3, entre as
aspas simples):

```bash
gcloud services enable compute.googleapis.com

gcloud compute instances create booktok \
  --zone=us-east1-b \
  --machine-type=e2-micro \
  --image-family=ubuntu-2404-lts-amd64 --image-project=ubuntu-os-cloud \
  --boot-disk-size=30GB --boot-disk-type=pd-standard \
  --network-tier=STANDARD \
  --metadata=ssh-keys='booktok:COLE_AQUI'
```

O que cada opção garante: região e máquina grátis (`us-east1`, `e2-micro`),
disco Standard de 30 GB (grátis) e rede Standard (tráfego mais barato que a
Premium). O usuário de SSH fica `booktok`.

No fim aparece a tabela com `EXTERNAL_IP`: é o **IP da VM**. Guarde.

> Não precisa abrir porta: a rede padrão já libera o SSH (22) e o túnel da
> Cloudflare não precisa de porta de entrada.

## 5. Entrar na VM, criar swap e instalar o Docker

```bash
ssh -i ~/.ssh/booktok_vm booktok@IP_DA_VM
```

Já dentro da VM:

```bash
# 2 GB de swap: folga para conversões grandes com 1 GB de RAM.
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile
sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab

sudo apt-get update && sudo apt-get -y upgrade
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker booktok
mkdir -p ~/booktok
exit
```

Entre de novo (`ssh ...`) para o grupo `docker` valer, e teste com `docker ps`.

## 6. Cloudflare Tunnel

Pré-requisito: o domínio já está na sua conta da Cloudflare.

1. No painel da Cloudflare: **Networking** > **Tunnels** > **Create a tunnel**
   (tipo *Cloudflared*), nome `booktok`.
2. Na tela de instalação escolha **Docker**. O comando mostrado termina em
   `--token eyJ...`. Copie **só o token** (o texto longo depois de `--token`).
   Não precisa rodar o comando: o `docker-compose.yml` já sobe o cloudflared.
3. Abra o túnel > aba **Routes** > **Add route** > **Published application**:
   - Subdomain: `api`
   - Domain: `seudominio.com`
   - Service URL: `http://api:8080`
4. Salve. A Cloudflare cria o DNS `api.seudominio.com` sozinha e cuida do HTTPS.

## 7. Arquivo de segredos na VM

Do seu computador, mande o modelo para a VM:

```bash
scp -i ~/.ssh/booktok_vm deploy/.env.example booktok@IP_DA_VM:booktok/.env
```

Na VM, gere duas senhas e edite o arquivo:

```bash
openssl rand -hex 24   # use para API_KEY
openssl rand -hex 24   # use para POSTGRES_PASSWORD
nano ~/booktok/.env
chmod 600 ~/booktok/.env
```

Preencha `API_KEY`, `POSTGRES_PASSWORD`, `CLOUDFLARE_TUNNEL_TOKEN` (passo 6) e,
se tiver, `COMICVINE_API_KEY` (crie em <https://comicvine.gamespot.com/api/>).
**Guarde a `API_KEY`**: ela vai no app.

## 8. Ligar o deploy automático no GitHub

Crie uma chave só para o GitHub entrar na VM (no seu computador):

```bash
ssh-keygen -t ed25519 -C "github-deploy" -f ~/.ssh/booktok_deploy -N ""
ssh-copy-id -i ~/.ssh/booktok_deploy.pub -o "IdentityFile ~/.ssh/booktok_vm" booktok@IP_DA_VM
```

(No Windows sem `ssh-copy-id`: copie o conteúdo de `booktok_deploy.pub` e cole
numa linha nova de `~/.ssh/authorized_keys` dentro da VM.)

No GitHub: repositório > **Settings** > **Secrets and variables** > **Actions**.

Aba **Secrets** > **New repository secret**:

| Nome | Valor |
|---|---|
| `VM_HOST` | IP da VM |
| `VM_USER` | `booktok` |
| `VM_SSH_KEY` | conteúdo inteiro de `~/.ssh/booktok_deploy` (a privada, com as linhas BEGIN/END) |

Aba **Variables** > **New repository variable**:

| Nome | Valor |
|---|---|
| `DEPLOY_ENABLED` | `true` |
| `BACKEND_URL` | `https://api.seudominio.com` |

Depois: aba **Actions** > **Deploy da API** > **Run workflow**. Em uns 5
minutos a imagem é gerada, enviada para a VM e iniciada. O passo "Conferir
saúde" fica verde quando a API e o Postgres estão no ar.

Teste no navegador: <https://api.seudominio.com/health> deve mostrar `Healthy`.

## 9. O app no celular

1. Aba **Actions** > **APK Android** > **Run workflow**. Como a variável
   `BACKEND_URL` existe, o APK já vem apontando para `https://api.seudominio.com`.
2. Instale o APK, abra **Configurações**, cole a **Chave de acesso** (a
   `API_KEY` do passo 7) e toque em **Salvar e testar**.

A chave não vai dentro do APK de propósito: os APKs gerados no Actions de um
repositório público podem ser baixados por qualquer pessoa logada no GitHub.

---

## Dia a dia

Na VM, dentro de `~/booktok`:

```bash
docker compose ps                 # o que está rodando
docker compose logs -f api        # logs da API
docker compose restart api        # reiniciar
docker compose exec db psql -U booktok   # entrar no Postgres
```

**Backup do banco** (quando ele tiver dados):

```bash
docker compose exec -T db pg_dump -U booktok booktok | gzip > backup-$(date +%F).sql.gz
```

**Voltar para uma versão anterior**: cada deploy usa a imagem marcada com o
commit. Em `~/booktok/.env`, troque `BOOKTOK_IMAGE=...:<commit>` pelo commit
anterior e rode `docker compose up -d`.

## Problemas comuns

- **Cobrança inesperada**: em ☰ > **Faturamento** > **Relatórios**, agrupe por
  SKU. Disco "Balanced", região fora dos EUA ou uma segunda VM saem do grátis.
- **Deploy falha em "Chave SSH"/"Enviar"**: o IP da VM muda se ela for
  desligada e ligada de novo (o túnel continua funcionando). Confira `VM_HOST` e se a chave
  `booktok_deploy.pub` está em `~/.ssh/authorized_keys` na VM.
- **"Falta ~/booktok/.env na VM"**: faça o passo 7.
- **`/health` dá erro 502/1033 na Cloudflare**: o túnel não achou a API. Veja
  `docker compose logs tunnel` e se o Service URL está `http://api:8080`.
- **App diz "Chave de acesso inválida"**: a chave em Configurações não bate com a
  `API_KEY` do `.env` (depois de trocar o `.env`, rode `docker compose up -d`).
