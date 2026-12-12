import 'dart:math';

/// Onde no livro o trecho foi tirado. [label] é o texto mostrado ("pág. 57",
/// "Capítulo 3 · 42%"); os outros campos permitem voltar ao lugar depois.
class QuoteLocation {
  const QuoteLocation({required this.label, this.chapter, this.page, this.percent, this.textOffset});

  final String label;

  /// Capítulo (EPUB), a partir de 0.
  final int? chapter;

  /// Página (PDF), a partir de 1.
  final int? page;

  /// Fração do livro lida até ali, de 0 a 1.
  final double? percent;

  /// Caractere do capítulo onde o trecho começa (EPUB).
  final int? textOffset;

  Map<String, Object?> toJson() => {
    'label': label,
    if (chapter != null) 'chapter': chapter,
    if (page != null) 'page': page,
    if (percent != null) 'percent': percent,
    if (textOffset != null) 'textOffset': textOffset,
  };

  static QuoteLocation fromJson(Map<String, Object?> json) => QuoteLocation(
    label: json['label'] as String? ?? '',
    chapter: (json['chapter'] as num?)?.toInt(),
    page: (json['page'] as num?)?.toInt(),
    percent: (json['percent'] as num?)?.toDouble(),
    textOffset: (json['textOffset'] as num?)?.toInt(),
  );
}

/// Post com um trecho de um livro, ligado ao livro de onde saiu, e um
/// comentário opcional. Fica no aparelho por enquanto; [remoteId] e
/// [syncedAt] existem para a sincronização com o servidor quando o app
/// ficar social.
class QuotePost {
  const QuotePost({
    required this.id,
    required this.itemId,
    required this.bookTitle,
    required this.quote,
    required this.location,
    required this.createdAt,
    this.bookAuthor,
    this.comment,
    this.updatedAt,
    this.remoteId,
    this.syncedAt,
  });

  /// Cria um post novo com id local aleatório.
  factory QuotePost.create({
    required String itemId,
    required String bookTitle,
    String? bookAuthor,
    required String quote,
    String? comment,
    required QuoteLocation location,
    DateTime? now,
  }) {
    final c = comment?.trim();
    return QuotePost(
      id: newPostId(),
      itemId: itemId,
      bookTitle: bookTitle,
      bookAuthor: bookAuthor,
      quote: cleanQuote(quote),
      comment: c == null || c.isEmpty ? null : c,
      location: location,
      createdAt: now ?? DateTime.now(),
    );
  }

  final String id;

  /// Item da biblioteca local (a capa vem de lá).
  final String itemId;
  final String bookTitle;
  final String? bookAuthor;
  final String quote;
  final String? comment;
  final QuoteLocation location;
  final DateTime createdAt;
  final DateTime? updatedAt;

  /// Id no servidor, depois de sincronizado.
  final String? remoteId;
  final DateTime? syncedAt;

  /// Mudou depois da última sincronização (ou nunca foi enviado).
  bool get needsSync => syncedAt == null || (updatedAt != null && updatedAt!.isAfter(syncedAt!));

  QuotePost copyWith({String? comment, bool clearComment = false, DateTime? updatedAt}) => QuotePost(
    id: id,
    itemId: itemId,
    bookTitle: bookTitle,
    bookAuthor: bookAuthor,
    quote: quote,
    comment: clearComment ? null : comment ?? this.comment,
    location: location,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    remoteId: remoteId,
    syncedAt: syncedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'itemId': itemId,
    'bookTitle': bookTitle,
    if (bookAuthor != null) 'bookAuthor': bookAuthor,
    'quote': quote,
    if (comment != null) 'comment': comment,
    'location': location.toJson(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
    if (remoteId != null) 'remoteId': remoteId,
    if (syncedAt != null) 'syncedAt': syncedAt!.toUtc().toIso8601String(),
  };

  static QuotePost? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, Object?>();
    final id = json['id'];
    final itemId = json['itemId'];
    final quote = json['quote'];
    final created = DateTime.tryParse(json['createdAt'] as String? ?? '');
    if (id is! String || itemId is! String || quote is! String || created == null) return null;
    DateTime? date(String key) => DateTime.tryParse(json[key] as String? ?? '')?.toLocal();
    return QuotePost(
      id: id,
      itemId: itemId,
      bookTitle: json['bookTitle'] as String? ?? '',
      bookAuthor: json['bookAuthor'] as String?,
      quote: quote,
      comment: json['comment'] as String?,
      location: json['location'] is Map
          ? QuoteLocation.fromJson((json['location'] as Map).cast<String, Object?>())
          : const QuoteLocation(label: ''),
      createdAt: created.toLocal(),
      updatedAt: date('updatedAt'),
      remoteId: json['remoteId'] as String?,
      syncedAt: date('syncedAt'),
    );
  }
}

/// Limpa o trecho selecionado: junta quebras de linha do meio do parágrafo
/// (comuns no PDF), tira espaços repetidos e caracteres de objetos embutidos.
String cleanQuote(String raw) {
  final paragraphs = raw
      .replaceAll('￼', '')
      .replaceAll('\r', '')
      // Palavra hifenizada no fim da linha.
      .replaceAllMapped(RegExp(r'(\p{L})-\n(\p{Ll})', unicode: true), (m) => '${m[1]}${m[2]}')
      .split(RegExp(r'\n\s*\n'));
  return paragraphs.map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim()).where((p) => p.isNotEmpty).join('\n\n');
}

final _random = Random.secure();

/// Id aleatório de 128 bits em hexadecimal (formato de UUID v4).
String newPostId() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
