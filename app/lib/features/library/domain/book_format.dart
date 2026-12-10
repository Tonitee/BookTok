import 'package:path/path.dart' as p;

/// Tipo de conteúdo, usado para separar livros de quadrinhos na biblioteca.
enum ContentKind { book, comic }

/// Formatos aceitos na importação.
enum BookFormat {
  pdf('pdf', 'PDF', ContentKind.book),
  epub('epub', 'EPUB', ContentKind.book),
  cbz('cbz', 'CBZ', ContentKind.comic),
  cbr('cbr', 'CBR', ContentKind.comic);

  const BookFormat(this.extension, this.label, this.kind);

  final String extension;
  final String label;
  final ContentKind kind;

  static List<String> get allowedExtensions =>
      values.map((f) => f.extension).toList(growable: false);

  /// Descobre o formato pela extensão do arquivo. Retorna `null` se não for
  /// um formato suportado.
  static BookFormat? fromPath(String path) {
    final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
    for (final f in values) {
      if (f.extension == ext) return f;
    }
    return null;
  }

  static BookFormat? fromName(String name) {
    for (final f in values) {
      if (f.name == name) return f;
    }
    return null;
  }
}
