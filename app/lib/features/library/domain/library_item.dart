import '../../identify/domain/book_identity.dart';
import 'book_format.dart';
import 'reading_progress.dart';

/// Um arquivo importado pelo usuário e guardado na biblioteca local.
class LibraryItem {
  const LibraryItem({
    required this.id,
    required this.title,
    required this.format,
    required this.fileName,
    required this.originalName,
    required this.sizeBytes,
    required this.addedAt,
    this.author,
    this.coverFileName,
    this.progress,
    this.hints,
    this.identity,
  });

  final String id;
  final String title;
  final String? author;
  final BookFormat format;

  /// Nome do arquivo dentro da pasta da biblioteca.
  final String fileName;

  /// Nome original do arquivo escolhido pelo usuário.
  final String originalName;

  /// Nome da imagem de capa dentro da pasta de capas, se houver.
  final String? coverFileName;

  final int sizeBytes;
  final DateTime addedAt;

  /// Onde o usuário parou, se já abriu o item.
  final ReadingProgress? progress;

  /// Pistas do arquivo (ISBN, série/número...). Null = ainda não lidas (itens antigos).
  final FileHints? hints;

  /// A que livro do catálogo este arquivo foi ligado. Null = ainda não tentou.
  final BookIdentity? identity;

  /// Id da edição no catálogo do Lido, quando identificado.
  String? get editionId => identity?.isMatched == true ? identity!.match!.editionId : null;

  ContentKind get kind => format.kind;

  LibraryItem copyWith({
    String? title,
    String? author,
    BookFormat? format,
    String? fileName,
    String? coverFileName,
    int? sizeBytes,
    ReadingProgress? progress,
    FileHints? hints,
    BookIdentity? identity,
  }) =>
      LibraryItem(
        id: id,
        title: title ?? this.title,
        author: author ?? this.author,
        format: format ?? this.format,
        fileName: fileName ?? this.fileName,
        originalName: originalName,
        coverFileName: coverFileName ?? this.coverFileName,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        addedAt: addedAt,
        progress: progress ?? this.progress,
        hints: hints ?? this.hints,
        identity: identity ?? this.identity,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'format': format.name,
        'fileName': fileName,
        'originalName': originalName,
        'coverFileName': coverFileName,
        'sizeBytes': sizeBytes,
        'addedAt': addedAt.toIso8601String(),
        if (progress != null) 'progress': progress!.toJson(),
        if (hints != null) 'hints': hints!.toJson(),
        if (identity != null) 'identity': identity!.toJson(),
      };

  static LibraryItem? fromJson(Map<String, Object?> json) {
    final format = BookFormat.fromName(json['format'] as String? ?? '');
    if (format == null) return null;
    return LibraryItem(
      id: json['id'] as String,
      title: json['title'] as String,
      author: json['author'] as String?,
      format: format,
      fileName: json['fileName'] as String,
      originalName: json['originalName'] as String? ?? json['fileName'] as String,
      coverFileName: json['coverFileName'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      addedAt: DateTime.tryParse(json['addedAt'] as String? ?? '') ?? DateTime.now(),
      progress: ReadingProgress.fromJson(json['progress']),
      hints: FileHints.fromJson(json['hints']),
      identity: BookIdentity.fromJson(json['identity']),
    );
  }
}
