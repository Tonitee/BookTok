# Colocar a API do BookTok na internet (Oracle Cloud grátis + Cloudflare)

Este guia leva a API do seu computador para uma VM gratuita da Oracle, com o
Postgres na mesma máquina e a Cloudflare na frente (HTTPS e domínio próprio).
Nenhuma porta da VM fica aberta para a web: o **Cloudflare Tunnel** sai da VM
até a Cloudflare e as requisições voltam por ele.

```
celular ──HTTPS──> Cloudflare (api.seudominio.com) ──túnel──> VM Oracle (ARM)
                                                             ├─ cloudflared
                                                             ├─ api  (ASP.NET Core, :8080 interno)
                                                             └─ db   (Postgres 17, volume pgdata)
```

Depois de pronto, cada push na `main` que mexe em `backend/` ou `deploy/` gera a
imagem ARM no GitHub Actions e atualiza a VM sozinha.

> Troque `seudominio.com` pelo seu domínio em todos os passos.

## O que a Oracle dá de graça (conferido em dez/2026)

- **VM ARM Ampere A1**: 2 OCPU e 12 GB de RAM no total (a Oracle reduziu de
  4 OCPU/24 GB para 2/12 em junho de 2026). Dá e sobra para a API + Postgres.
- **200 GB** de disco (boot + volumes) e **10 TB/mês** de tráfego de saída.
- **Atenção à "VM ociosa"**: em contas só gratuitas, a Oracle pode recuperar uma
  VM que passe 7 dias com CPU, rede e memória abaixo de 20%. Uma API pessoal fica
  quase sempre ociosa. O jeito mais seguro é o passo 2 (Pay As You Go), que
  continua gratuito dentro dos limites acima.

Fonte: [Always Free Resources (Oracle)](https://docs.oracle.com/iaas/Content/FreeTier/resourceref.htm).

---

## 1. Criar a conta na Oracle

1. Acesse <https://www.oracle.com/cloud/free/> e clique em **Start for free**.
2. Preencha os dados e o cartão (é só verificação; pode aparecer uma cobrança
   temporária de ~US$ 1 que é estornada).
3. **Home Region**: escolha **Brazil East (São Paulo)** ou **Brazil Southeast
   (Vinhedo)**. *Não dá para trocar depois*, e a VM grátis só pode ficar na
   região home.
4. Espere o e-mail de conta pronta (às vezes leva alguns minutos).

## 2. (Recomendado) Passar para Pay As You Go e criar um alerta de gasto

Isso evita que a VM seja apagada por ociosidade e costuma resolver o erro
"Out of capacity" ao criar a VM ARM. Os recursos Always Free continuam grátis.

1. No console: menu ☰ > **Billing & Cost Management** > **Upgrade and Manage
   Payment** > **Upgrade to Pay As You Go**.
2. Depois: ☰ > **Billing & Cost Management** > **Budgets** > **Create Budget**,
   valor **1** (na sua moeda), alerta em **100%** para o seu e-mail. Assim você
   fica sabendo na hora se algo sair do gratuito.

> Regra de ouro: na hora de criar qualquer coisa, só use o que aparece com a
> etiqueta **Always Free eligible**.

## 3. Criar uma chave SSH no seu computador

No terminal (PowerShell no Windows, Terminal no Mac/Linux):

```bash
ssh-keygen -t ed25519 -C "booktok-oracle" -f ~/.ssh/booktok_oracle
```

Isso cria `~/.ssh/booktok_oracle` (privada, **nunca compartilhe**) e
`~/.ssh/booktok_oracle.pub` (pública, vai para a Oracle).

## 4. Criar a VM

No console: ☰ > **Compute** > **Instances** > **Create instance**.

| Campo | Valor |
|---|---|
| Name | `booktok` |
| Image | **Canonical Ubuntu 24.04** (a versão aarch64 aparece quando o shape é ARM) |
| Shape | **Change shape** > **Ampere** > `VM.Standard.A1.Flex`, **2 OCPUs**, **12 GB** |
| Networking | deixe criar uma VCN nova com **sub-rede pública** e **IP público** |
| Add SSH keys | **Upload public key files** > `booktok_oracle.pub` |
| Boot volume | 50 GB (padrão) basta |

Clique em **Create**. Se aparecer **Out of capacity**, tente outro *Availability
Domain*, tente de novo mais tarde, ou faça o passo 2 primeiro.

Quando ficar **Running**, copie o **Public IP address** da página da instância.

> Não precisa abrir porta nenhuma na *Security List*: a porta 22 (SSH) já vem
> aberta e o túnel da Cloudflare não precisa de porta de entrada.

## 5. Entrar na VM e instalar o Docker

```bash
ssh -i ~/.ssh/booktok_oracle ubuntu@IP_DA_VM
```

Já dentro da VM:

```bash
sudo apt-get update && sudo apt-get -y upgrade
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker ubuntu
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
scp -i ~/.ssh/booktok_oracle deploy/.env.example ubuntu@IP_DA_VM:booktok/.env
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
ssh-copy-id -i ~/.ssh/booktok_deploy.pub -o "IdentityFile ~/.ssh/booktok_oracle" ubuntu@IP_DA_VM
```

(No Windows sem `ssh-copy-id`: copie o conteúdo de `booktok_deploy.pub` e cole
numa linha nova de `~/.ssh/authorized_keys` dentro da VM.)

No GitHub: repositório > **Settings** > **Secrets and variables** > **Actions**.

Aba **Secrets** > **New repository secret**:

| Nome | Valor |
|---|---|
| `OCI_HOST` | IP público da VM |
| `OCI_USER` | `ubuntu` |
| `OCI_SSH_KEY` | conteúdo inteiro de `~/.ssh/booktok_deploy` (a privada, com as linhas BEGIN/END) |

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

- **`Out of capacity` ao criar a VM**: tente outro Availability Domain, outro
  horário, ou passe para Pay As You Go (passo 2).
- **Deploy falha em "Chave SSH"/"Enviar"**: confira `OCI_HOST` e se a chave
  `booktok_deploy.pub` está em `~/.ssh/authorized_keys` na VM.
- **"Falta ~/booktok/.env na VM"**: faça o passo 7.
- **`/health` dá erro 502/1033 na Cloudflare**: o túnel não achou a API. Veja
  `docker compose logs tunnel` e se o Service URL está `http://api:8080`.
- **App diz "Chave de acesso inválida"**: a chave em Configurações não bate com a
  `API_KEY` do `.env` (depois de trocar o `.env`, rode `docker compose up -d`).
