# Ficha da loja (Play Console > Crescimento > Presença na loja > Ficha principal)

Copie e cole cada campo. Os limites da Play estão entre parênteses.
Comece pelo português do Brasil (idioma padrão) e adicione o inglês em
"Gerenciar traduções > Adicionar idioma > English (United States)".

## Português (Brasil) — pt-BR

**Nome do app** (30): `Lido: Books & Comics` (o nome da marca; se preferir algo mais buscável em português: `Lido: livros e HQs`)

**Descrição curta** (80):
```
Leitor de PDF, EPUB e quadrinhos CBZ/CBR com metas, estatísticas e catálogo.
```

**Descrição completa** (4000):
```
Lido é um leitor de livros e quadrinhos bonito, leve e sem anúncios. Importe seus próprios arquivos e leia do seu jeito.

📚 LEITOR COMPLETO
• PDF, EPUB, CBZ e CBR no mesmo app
• Virada de página realista, como um livro de verdade
• EPUB paginado com tema claro, sépia ou escuro e ajuste de fonte
• Abre sempre na página em que você parou

💬 QUADRINHOS COM LEITURA GUIADA
• O app encontra os balões e quadros e dá zoom na ordem de leitura
• Modo "texto em destaque" para ler os balões grandes, sem esforço
• Deslize para cima ou para baixo para ir ao próximo balão

🔄 CONVERSOR
• Converta PDFs com texto em EPUB, com texto que se ajusta à tela
• Arquivos CBR (RAR) são convertidos para CBZ automaticamente

🎯 METAS E ESTATÍSTICAS
• Duas metas diárias: minutos e páginas
• Dias de ofensiva, mapa de dias de leitura e conquistas
• Tempo de leitura por dia, mês, ano e por livro
• Lembrete diário para não esquecer de ler

✍️ TRECHOS FAVORITOS
• Selecione um trecho e salve como publicação no seu perfil
• Compartilhe o trecho como uma imagem bonita

🔎 CATÁLOGO
• Busque informações e capas de livros e quadrinhos (Open Library, Google Books e Comic Vine)

🔒 PRIVACIDADE
• Sem conta, sem anúncios e sem rastreamento
• Sua biblioteca e suas estatísticas ficam só no seu celular

O Lido não vende nem distribui livros: você lê os arquivos que já tem, como livros de domínio público ou comprados sem DRM.
```

**Categoria:** Livros e referências
**Tags sugeridas:** Leitor de e-books, Quadrinhos, Leitura
**E-mail de contato:** o seu e-mail de desenvolvedor (aparece na loja)
**Política de privacidade:** `https://tonitee.github.io/booktok/privacidade.html`

## English (United States) — en-US

**App name** (30): `Lido: Books & Comics`

**Short description** (80):
```
PDF, EPUB and CBZ/CBR comic reader with reading goals, stats and a catalog.
```

**Full description** (4000):
```
Lido is a beautiful, lightweight, ad-free reader for books and comics. Import your own files and read your way.

📚 COMPLETE READER
• PDF, EPUB, CBZ and CBR in one app
• Realistic page turns, like a real book
• Paginated EPUB with light, sepia or dark theme and font settings
• Always reopens where you stopped

💬 GUIDED COMIC READING
• Finds speech balloons and panels and zooms in reading order
• "Highlighted text" mode shows balloons large and easy to read
• Swipe up or down to jump to the next balloon

🔄 CONVERTER
• Turn text PDFs into reflowable EPUBs
• CBR (RAR) files are converted to CBZ automatically

🎯 GOALS AND STATS
• Two daily goals: minutes and pages
• Reading streaks, a reading-days heatmap and achievements
• Reading time by day, month, year and per book
• Daily reminder so you never forget to read

✍️ FAVORITE QUOTES
• Select a passage and save it as a post on your profile
• Share the quote as a beautiful image

🔎 CATALOG
• Look up details and covers of books and comics (Open Library, Google Books and Comic Vine)

🔒 PRIVACY
• No account, no ads, no tracking
• Your library and stats stay on your phone

Lido does not sell or distribute books: you read files you already own, such as public-domain books or DRM-free purchases.
```

## Imagens

| Campo | Arquivo | Regras da Play |
|---|---|---|
| Ícone do app | `graficos/play_icon_512.png` | 512×512 PNG |
| Imagem de destaque | `graficos/feature_graphic_1024x500.png` | 1024×500 PNG/JPG |
| Capturas do celular | 4 a 8 imagens (mínimo 2) | lado maior no máximo 2× o menor; 1080 px ou mais para aparecer em destaque |

`graficos/prints-exemplo/` tem 4 exemplos feitos com as capturas de teste. Para a
loja, tire prints reais no celular (use livros de domínio público, como Dom Casmurro)
e passe pelo script, que coloca a legenda e deixa no formato certo:

```bash
python3 store/ferramentas/moldurar_prints.py saida/ \
  "Sua biblioteca de livros e quadrinhos" inicio.png \
  "Virada de página como num livro" leitor.png \
  "Quadrinhos com zoom nos balões" hq.png \
  "Metas, ofensiva e estatísticas" perfil.png \
  "Guarde e compartilhe seus trechos" trechos.png
```

Não mostre capas ou páginas de HQs e livros com direitos autorais nos prints
(Marvel, DC, mangás etc.): a Play pode recusar por propriedade intelectual.
