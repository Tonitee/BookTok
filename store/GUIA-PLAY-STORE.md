# Como publicar o Pagenook na Google Play

Regras conferidas em 12/12/2026. Contas **pessoais** novas (como a sua, sem CNPJ) precisam
fazer um **teste fechado com pelo menos 12 testadores durante 14 dias seguidos** antes de
liberar a produção. Conte com umas 3 semanas do início ao app público.

O que já está pronto no repositório:

| O quê | Onde |
|---|---|
| Nome e ID do app (`io.github.tonitee.pagenook`) | `app/android/gradle.properties`, `res/values/strings.xml`, `lib/app/app_info.dart` |
| Ícone novo (adaptativo + temático do Android 13) | `app/android/app/src/main/res/mipmap-*` |
| targetSdk 36 (exigido para apps novos) | `app/android/app/build.gradle.kts` |
| Assinatura com chave de upload | `build.gradle.kts` lê `android/key.properties` |
| Workflow que gera o `.aab` assinado (só no main) | `.github/workflows/play-aab.yml` |
| Política de privacidade | `docs/privacidade.html` |
| Textos da loja (pt-BR e inglês) e imagens | `store/listagem.md`, `store/graficos/` |
| Respostas de Segurança dos dados, classificação etc. | `store/conteudo-do-app.md` |

---

## 1. Antes de começar

- **Servidor no ar.** Catálogo e conversões dependem do servidor. Se o revisor da Play
  abrir o catálogo e der erro, o app pode ser recusado por "funcionalidade quebrada".
  Termine o deploy (PR do Render) e crie a variável do repositório `BACKEND_URL`
  (Settings > Secrets and variables > Actions > Variables) com o endereço `https://...`.
  Para o público, o servidor não pode exigir que a pessoa digite a chave da API nas
  Configurações: isso precisa ser resolvido antes da produção (posso fazer quando você quiser).
- **Celular Android** com Android 10 ou mais novo, sem root, para verificar a conta.
- **Documento com foto** (RG ou CNH) e um **cartão de crédito internacional** para a taxa.

## 2. Criar a conta de desenvolvedor (uma vez, US$ 25)

1. Acesse <https://play.google.com/console/signup> com a conta Google que vai ser dona do app.
2. Escolha **"Para você" (conta pessoal)**.
3. Preencha o nome do desenvolvedor que aparece na loja (pode ser seu nome ou um apelido,
   por exemplo "Tonitee"), e-mail e telefone de contato. Confirme o e-mail e o telefone.
4. Pague a taxa única de **US$ 25**.
5. **Verificação de identidade:** envie a foto do documento. O nome legal precisa ser igual
   ao do perfil de pagamento. Pode levar alguns dias.
6. **Verificação do celular:** na página inicial da Play Console, abra a tarefa
   "Verificar se você tem acesso a um dispositivo móvel Android", escaneie o QR code, instale
   o app Play Console no celular, entre com a mesma conta e toque em Verificar.

## 3. Criar a chave de upload (no seu computador, uma vez)

A Play assina o app com uma chave dela ("Assinatura de apps do Google Play"). Você só
precisa de uma **chave de upload** para provar que o arquivo enviado é seu.

O `keytool` vem com o Java (JDK 17) ou com o Android Studio.

**Windows (PowerShell):**
```powershell
keytool -genkeypair -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks")) | Set-Clipboard
```

**Linux/macOS:**
```bash
keytool -genkeypair -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
base64 -w0 upload-keystore.jks   # no macOS: base64 -i upload-keystore.jks
```

O keytool pede uma senha (use uma forte) e seu nome/cidade (pode preencher normalmente).

Guarde o arquivo `upload-keystore.jks` e a senha **fora do repositório** (num gerenciador de
senhas ou no Google Drive). Se perder, dá para pedir uma chave nova ao suporte da Play,
mas leva alguns dias. **Nunca** faça commit dele.

Depois crie 4 **secrets** no GitHub (Settings > Secrets and variables > Actions >
New repository secret):

| Secret | Valor |
|---|---|
| `ANDROID_UPLOAD_KEYSTORE_BASE64` | o texto base64 copiado acima |
| `ANDROID_UPLOAD_STORE_PASSWORD` | a senha que você digitou |
| `ANDROID_UPLOAD_KEY_PASSWORD` | a mesma senha (o keytool usa a mesma por padrão) |
| `ANDROID_UPLOAD_KEY_ALIAS` | `upload` |

## 4. Publicar a política de privacidade

1. Em `docs/privacidade.html`, troque `SEU_EMAIL_DE_CONTATO` (2 vezes) pelo e-mail de
   contato (pode ser um e-mail só para o app).
2. No GitHub: Settings > Pages > Source: **Deploy from a branch**, branch **main**, pasta
   **/docs** > Save.
3. Em 1 ou 2 minutos a página abre em `https://tonitee.github.io/booktok/privacidade.html`.

## 5. Gerar o `.aab`

Depois do merge no main: aba **Actions > "AAB Play Store" > Run workflow** (branch main).
No fim, baixe o artefato `pagenook-1.0.0-NNN-xxxxxxx.aab` (vem dentro de um .zip).

Cada execução usa um número de versão (versionCode) maior que o anterior, então é só rodar
de novo para cada atualização. Para mudar a versão que aparece na loja (1.0.0 → 1.1.0),
edite `version:` no `app/pubspec.yaml`.

O APK pessoal ("APK Android") continua igual, assinado com a chave de debug. Como o ID
mudou, o próximo APK instala como um app separado do BookTok antigo: a biblioteca não
passa de um para o outro. E o app da Play não instala por cima de um APK com o mesmo ID
assinado com outra chave; desinstale o APK antes de entrar no teste.

## 6. Criar o app na Play Console

1. **Criar app**: nome `Pagenook: livros e HQs`, idioma padrão **Português (Brasil)**,
   **App**, **Gratuito**, aceite as declarações.
2. No **Painel**, siga a lista "Configurar seu app":
   - Conteúdo do app: copie as respostas de `store/conteudo-do-app.md`.
   - Ficha da loja: textos e imagens de `store/listagem.md`.
   - Categoria **Livros e referências** e e-mail de contato.

## 7. Teste fechado (12 pessoas, 14 dias)

1. **Testar > Teste fechado > Criar faixa** (ou use a faixa "Alpha" que já vem criada).
2. **Testadores**: crie uma lista de e-mails com **pelo menos 12 contas Google** (é melhor
   chamar 15 ou mais, porque quem sair antes não conta). Amigos e família servem.
3. **Criar versão**: aceite a **Assinatura de apps do Google Play** (padrão), envie o `.aab`
   e escreva as notas da versão.
4. **Países**: Brasil (e outros, se quiser).
5. **Enviar para revisão.** A primeira revisão costuma levar de 1 a 7 dias.
6. Quando aprovar, copie o **link de participação** e mande para os testadores. Cada um
   precisa abrir o link no celular, tocar em "Participar do teste" e **instalar o app
   pela Play Store**.
7. Os 14 dias contam a partir de quando 12 pessoas estão inscritas ao mesmo tempo, e elas
   precisam ficar inscritas os 14 dias seguidos.
8. Peça que usem de verdade e mandem feedback (o Google pergunta sobre isso). Corrija o que
   aparecer e envie pelo menos uma versão nova durante o teste: isso ajuda na aprovação.

## 8. Pedir acesso à produção

Depois dos 14 dias, no **Painel > Solicitar acesso à produção**, responda 3 blocos:
- **Sobre o teste fechado:** como recrutou os testadores (amigos e família), como eles
  usaram o app e que feedback deram (e como você coletou, por exemplo WhatsApp).
- **Sobre o app:** público (leitores de livros e quadrinhos), proposta (leitor completo
  de PDF/EPUB/HQ com leitura guiada de balões e metas de leitura), estimativa de
  instalações no primeiro ano (ex.: 0–10 mil).
- **Prontidão:** o que mudou depois do teste e por que está pronto.

A resposta costuma vir em até 7 dias. Aprovado: **Produção > Criar versão**, use o mesmo
`.aab` (ou um mais novo) e envie para revisão.

## 9. Atualizações depois de publicado

1. Merge no main.
2. Se quiser, aumente `version:` no `app/pubspec.yaml`.
3. Rode "AAB Play Store", baixe o `.aab` e envie em **Produção > Criar versão**.

Mais para frente dá para o workflow enviar sozinho para a Play (conta de serviço do
Google Cloud); a primeira versão sempre tem que ser enviada à mão.

## Fontes

- Requisito de targetSdk: <https://developer.android.com/google/play/requirements/target-sdk>
- Teste para contas pessoais novas: <https://support.google.com/googleplay/android-developer/answer/14151465>
- Verificação do dispositivo: <https://support.google.com/googleplay/android-developer/answer/14316361>
- Assinatura do app no Flutter: <https://docs.flutter.dev/deployment/android>
