import 'book_format.dart';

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

  ContentKind get kind => format.kind;

  LibraryItem copyWith({String? title, String? author}) => LibraryItem(
        id: id,
        title: title ?? this.title,
        author: author ?? this.author,
        format: format,
        fileName: fileName,
        originalName: originalName,
        coverFileName: coverFileName,
        sizeBytes: sizeBytes,
        addedAt: addedAt,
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
    );
  }
}
