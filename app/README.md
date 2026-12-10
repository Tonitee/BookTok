# BookTok (app Flutter)

App de leitura de livros e quadrinhos. Nesta etapa ele tem a **biblioteca local**:
importar arquivos do aparelho, listar, buscar, filtrar, renomear e remover.

## Rodar

```bash
flutter pub get
flutter run          # escolha o dispositivo (Android, iOS, Windows, macOS, Linux)
flutter test
flutter analyze
```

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
    catalog/                     # placeholder da etapa 3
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
| PDF | nome do arquivo | virá com o leitor (etapa 2) |
| CBR | nome do arquivo | CBR é RAR, sem decodificador em Dart puro; fica para a etapa 2 |
