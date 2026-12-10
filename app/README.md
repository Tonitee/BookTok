# BookTok (app Flutter)

App de leitura de livros e quadrinhos, com **biblioteca local** (importar, buscar,
filtrar, renomear, remover) e **leitores** de PDF, EPUB e quadrinhos (CBZ/CBR).

## Catálogo

Aba **Catálogo**: busca livros ou quadrinhos pelo backend (Open Library, Google
Books e Comic Vine), com rolagem infinita, avisos quando uma fonte falha e tela de
detalhes com capa, ficha, assuntos, descrição e link para a fonte.

## Leitores

| Formato | Recursos |
|---|---|
| PDF | rolagem contínua com zoom ([pdfrx](https://pub.dev/packages/pdfrx)), sumário, ir para página, barra de páginas |
| EPUB | capítulos na ordem do livro, sumário (EPUB 2 e 3), links internos, tamanho do texto, temas claro/sépia/escuro |
| CBZ/CBR | uma página por vez, pinça e toque duplo para zoom, toque nas laterais para virar, modo mangá (direita→esquerda) |

**PDF → EPUB:** nos detalhes de um PDF (segure o item), "Converter para EPUB" envia
o arquivo ao backend e adiciona o EPUB à biblioteca com a mesma capa. O PDF
original continua lá.

**Leitura guiada (quadrinhos):** o botão de foco na barra do leitor liga o modo
quadro a quadro. Cada página é analisada no próprio aparelho (num isolate, sem
rede): o app acha os quadros pelas calhas de fundo entre eles (corte XY
recursivo) e os balões como áreas quase brancas e sem cor, fechadas, com
letreiro dentro (glifos escuros de altura parecida, alinhados em linhas). Na
dúvida o app não marca balão: pele clara, nuvens ou roupas brancas com traços
soltos não contam, e nesse caso o zoom fica só no quadro. Cada
toque à direita (ou →, espaço, PageDown) mostra a página inteira, depois cada
quadro e, se o balão for pequeno em relação ao quadro, cada balão, na ordem de
leitura (direita para a esquerda no modo mangá). Em "O que aproximar" dá para
escolher só quadros. Funciona bem com quadros de borda definida e fundo claro ou
escuro uniforme; páginas sem calhas (splash, arte sangrada) ficam inteiras.

O progresso de leitura é salvo automaticamente e aparece como barra no cartão.
Tocar num item abre o leitor; segurar abre os detalhes.

**CBR:** muitos CBR são ZIP renomeados e abrem direto. CBR em formato RAR é
convertido para CBZ pelo backend (`POST /api/conversions/cbr-to-cbz`) na primeira
vez que é aberto. O endereço do backend fica em Configurações (padrão
`http://localhost:5080`, ou `http://10.0.2.2:5080` no emulador Android).

> No Windows, o pdfrx exige o [Modo de Desenvolvedor](https://learn.microsoft.com/windows/apps/get-started/enable-your-device-for-development) ativado para compilar.

## Rodar

```bash
flutter pub get
flutter run          # escolha o dispositivo (Android, iOS, Windows, macOS, Linux)
flutter test
flutter analyze
```

### APK para Android

O APK não é gerado a cada push: o workflow **APK Android** roda só quando
disparado à mão. No GitHub, abra **Actions → APK Android → Run workflow**,
escolha `release` (padrão) ou `debug` e aguarde (uns 5–10 min). O APK fica em
**Artifacts** no fim da página da execução, por 30 dias. O arquivo vem dentro de
um .zip; extraia e instale no celular (permitindo "fontes desconhecidas").

O release é assinado com a chave de debug, o que basta para uso pessoal. No
celular, ajuste em Configurações o endereço do backend para o IP do computador
na rede local (ex.: `http://192.168.0.10:5080`); `10.0.2.2` só vale no emulador.
O backend precisa aceitar conexões da rede: rode com
`dotnet run --project src/BookTok.Api --launch-profile lan` (no Windows, permita
a porta 5080 no firewall quando ele perguntar). Use "Testar conexão" em
Configurações para conferir antes de converter.

## Estrutura

```
lib/
  main.dart                      # inicializa a biblioteca e o app
  app/                           # tema e navegação principal
  features/
    library/
      domain/                    # BookFormat, LibraryItem
      data/
        library_repository.dart  # arquivos + índice JSON na pasta do app
        metadata_extractor.dart  # título/autor/capa de EPUB e CBZ
      library_controller.dart    # estado da tela (ChangeNotifier + provider)
      ui/                        # grade, cartão e detalhes do item
    reader/
      pdf/                       # leitor de PDF e capa (1ª página)
      epub/                      # parser de EPUB e leitor
      comic/                     # páginas do CBZ e leitor de quadrinhos
        guided/                  # detecção de quadros/balões e leitura guiada
      reader_launcher.dart       # abre o leitor certo para o formato
    settings/                    # endereço do backend e preferências
    catalog/                     # busca e detalhes do catálogo (via backend)
  core/                          # AppSettings e BackendClient
```

## Como a biblioteca guarda os arquivos

Os arquivos importados são **copiados** para a pasta de suporte do app
(`getApplicationSupportDirectory()/library`), então continuam disponíveis mesmo
se o original for apagado:

```
library/
  index.json        # lista de itens (título, autor, formato, tamanho, data…)
  files/<id>.<ext>  # cópia do arquivo
  covers/<id>.<ext> # capa extraída, quando houver
```

| Formato | Título e autor | Capa |
|---|---|---|
| EPUB | metadados do OPF | imagem de capa do EPUB |
| CBZ | `ComicInfo.xml`, se existir | primeira página (ordem natural) |
| PDF | nome do arquivo | primeira página renderizada |
| CBR | `ComicInfo.xml` se for ZIP; senão nome do arquivo | primeira página (após conversão, se for RAR) |
