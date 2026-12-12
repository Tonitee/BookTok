# Respostas para "Conteúdo do app" (Play Console > Política > Conteúdo do app)

Respostas conferidas com o código em 12/12/2026. Se o app mudar (contas, anúncios,
sincronização dos posts), revise esta página e a política de privacidade.

## Política de privacidade
`https://tonitee.github.io/booktok/privacidade.html`
(antes, troque `SEU_EMAIL_DE_CONTATO` em `docs/privacidade.html` e ative o GitHub Pages,
veja o guia).

## Acesso ao app
"Todas as funcionalidades estão disponíveis sem acesso especial" (não tem login).

## Anúncios
"Não, meu app não contém anúncios".

## Classificação do conteúdo (questionário IARC)
- E-mail: o seu.
- Categoria: **"Todos os outros tipos de app"** (não é jogo, nem rede social, nem streaming).
- Violência, sexo, linguagem, drogas, apostas: **Não** para tudo (o app não traz conteúdo
  próprio; o usuário lê os arquivos dele).
- "Os usuários podem interagir ou trocar conteúdo?" **Não** (os posts ficam só no celular;
  compartilhar uma imagem usa o menu do Android).
- "Compartilha a localização do usuário?" **Não**.
- "Permite compras digitais?" **Não**.
- "Navegador web irrestrito?" **Não** (links abrem no navegador do celular).
- Resultado esperado: **Livre / 3+**.

## Público-alvo
- Faixas: **13–15, 16–17 e 18+** (não marque menores de 13, senão entram as regras da
  política de Famílias).
- "O app pode atrair crianças?" **Não**.

## Segurança dos dados (Data safety)
Pela definição da Play, "coletar" é enviar dados para fora do celular. O que fica só no
aparelho (biblioteca, progresso, metas, foto e nome do perfil, posts) **não** conta.

1. **O app coleta ou compartilha algum dos tipos de dados obrigatórios?** Sim.
2. **Todos os dados coletados são criptografados em trânsito?** Sim, desde que o servidor
   use HTTPS (o Render já entrega `https://...onrender.com`). Se o app em produção
   apontar para `http://`, responda Não.
3. **Vocês oferecem um jeito de pedir a exclusão dos dados?** Não há conta e o servidor
   não guarda nada; marque que os dados não são retidos/são excluídos automaticamente.
4. Tipos de dados, todos com: **Coletado: Sim · Compartilhado: Não ·
   Processado temporariamente (ephemeral): Sim · Opcional (o usuário escolhe usar) ·
   Finalidade: Funcionalidade do app**
   - **Atividade no app > Histórico de pesquisa no app**: texto digitado na busca do catálogo.
   - **Arquivos e documentos > Arquivos e documentos**: PDF ou CBR enviado para conversão.
5. Todo o resto: **não coletado** (localização, informações pessoais, financeiras,
   saúde, mensagens, fotos e vídeos, áudio, contatos, agenda, identificadores do
   dispositivo, diagnósticos).

Por que "compartilhado: Não": o servidor é seu e age em seu nome; ele só repassa o texto
da busca, sem nada que identifique a pessoa, para as APIs públicas do catálogo.

## ID de publicidade
"Não, o app não usa o ID de publicidade" (não há SDK de anúncios ou analytics).

## Outros formulários
- App de governo: Não. Recursos financeiros: nenhum. Saúde: Não. App de notícias: Não.
- Permissões: `POST_NOTIFICATIONS` e `RECEIVE_BOOT_COMPLETED` (lembretes) não precisam de
  declaração. O app não pede `SCHEDULE_EXACT_ALARM`, fotos/vídeos nem acesso a todos os
  arquivos (usa o seletor do sistema), então não há formulário de permissões sensíveis.

## Direitos autorais (para não ter problema na revisão)
- O app é um leitor de arquivos do próprio usuário; não baixa, vende nem indica onde
  baixar livros ou HQs. Não adicione isso no futuro.
- O catálogo mostra só informações e capas das APIs públicas e sempre com a fonte.
  A Comic Vine permite uso não comercial: se o app passar a cobrar ou ter anúncios,
  revise os termos dela e do Google Books.
- Nada de capas de editoras famosas nos prints e na imagem de destaque.
