import '../../library/domain/book_format.dart';

/// Um trecho contínuo de leitura de um item, com o leitor aberto e o app em
/// primeiro plano.
class ReadingSession {
  const ReadingSession({
    required this.itemId,
    required this.title,
    required this.kind,
    required this.start,
    required this.end,
    this.pages = 0,
  });

  final String itemId;

  /// Título no momento da leitura (continua aparecendo nas estatísticas se o
  /// item for removido da biblioteca).
  final String title;
  final ContentKind kind;
  final DateTime start;
  final DateTime end;

  /// Páginas novas lidas neste trecho (cada página conta uma vez por abertura do leitor).
  final int pages;

  Duration get duration => end.difference(start);

  ReadingSession copyWith({String? title, DateTime? end, int? pages}) => ReadingSession(
    itemId: itemId,
    title: title ?? this.title,
    kind: kind,
    start: start,
    end: end ?? this.end,
    pages: pages ?? this.pages,
  );

  Map<String, Object?> toJson() => {
    'itemId': itemId,
    'title': title,
    'kind': kind.name,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    if (pages > 0) 'pages': pages,
  };

  static ReadingSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final start = DateTime.tryParse(json['start'] as String? ?? '');
    final end = DateTime.tryParse(json['end'] as String? ?? '');
    final itemId = json['itemId'] as String?;
    if (start == null || end == null || itemId == null || !end.isAfter(start)) return null;
    return ReadingSession(
      itemId: itemId,
      title: json['title'] as String? ?? '',
      kind: ContentKind.values.asNameMap()[json['kind']] ?? ContentKind.book,
      start: start.toLocal(),
      end: end.toLocal(),
      pages: (json['pages'] as num?)?.toInt() ?? 0,
    );
  }
}
