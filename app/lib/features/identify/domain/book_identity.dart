/// Pistas tiradas do próprio arquivo para achar o livro no catálogo.
class FileHints {
  const FileHints({
    this.isbns = const [],
    this.series,
    this.number,
    this.publisher,
    this.year,
    this.language,
    this.pageCount,
  });

  final List<String> isbns;

  /// Quadrinhos (ComicInfo.xml): série e número da edição.
  final String? series;
  final String? number;
  final String? publisher;
  final int? year;
  final String? language;
  final int? pageCount;

  static const empty = FileHints();

  FileHints copyWith({List<String>? isbns, int? pageCount}) => FileHints(
    isbns: isbns ?? this.isbns,
    series: series,
    number: number,
    publisher: publisher,
    year: year,
    language: language,
    pageCount: pageCount ?? this.pageCount,
  );

  Map<String, Object?> toJson() => {
    if (isbns.isNotEmpty) 'isbns': isbns,
    if (series != null) 'series': series,
    if (number != null) 'number': number,
    if (publisher != null) 'publisher': publisher,
    if (year != null) 'year': year,
    if (language != null) 'language': language,
    if (pageCount != null) 'pageCount': pageCount,
  };

  static FileHints? fromJson(Object? json) {
    if (json is! Map) return null;
    return FileHints(
      isbns: [for (final i in (json['isbns'] as List? ?? const [])) '$i'],
      series: json['series'] as String?,
      number: json['number'] as String?,
      publisher: json['publisher'] as String?,
      year: (json['year'] as num?)?.toInt(),
      language: json['language'] as String?,
      pageCount: (json['pageCount'] as num?)?.toInt(),
    );
  }
}

/// Edição do catálogo do Lido (no servidor) a que um arquivo foi ligado.
class EditionMatch {
  const EditionMatch({
    required this.editionId,
    required this.workId,
    required this.title,
    required this.workTitle,
    this.authors = const [],
    this.year,
    this.publisher,
    this.isbn,
    this.issueNumber,
    this.pageCount,
    this.coverUrl,
  });

  final String editionId;
  final String workId;
  final String title;
  final String workTitle;
  final List<String> authors;
  final int? year;
  final String? publisher;
  final String? isbn;
  final String? issueNumber;
  final int? pageCount;
  final String? coverUrl;

  Map<String, Object?> toJson() => {
    'editionId': editionId,
    'workId': workId,
    'title': title,
    'workTitle': workTitle,
    'authors': authors,
    'year': year,
    'publisher': publisher,
    'isbn': isbn,
    'issueNumber': issueNumber,
    'pageCount': pageCount,
    'coverUrl': coverUrl,
  };

  static EditionMatch? fromJson(Object? json) {
    if (json is! Map || json['editionId'] == null) return null;
    return EditionMatch(
      editionId: '${json['editionId']}',
      workId: '${json['workId']}',
      title: json['title'] as String? ?? '',
      workTitle: json['workTitle'] as String? ?? json['title'] as String? ?? '',
      authors: [for (final a in (json['authors'] as List? ?? const [])) '$a'],
      year: (json['year'] as num?)?.toInt(),
      publisher: json['publisher'] as String?,
      isbn: json['isbn'] as String?,
      issueNumber: json['issueNumber'] as String?,
      pageCount: (json['pageCount'] as num?)?.toInt(),
      coverUrl: json['coverUrl'] as String?,
    );
  }
}

/// Palpite do servidor quando não deu para ter certeza.
class IdentityCandidate {
  const IdentityCandidate({
    required this.id,
    required this.title,
    this.authors = const [],
    this.year,
    this.publisher,
    this.coverUrl,
    this.score = 0,
  });

  /// Vai de volta em /api/identify/confirm.
  final String id;
  final String title;
  final List<String> authors;
  final int? year;
  final String? publisher;
  final String? coverUrl;
  final int score;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'authors': authors,
    'year': year,
    'publisher': publisher,
    'coverUrl': coverUrl,
    'score': score,
  };

  static IdentityCandidate? fromJson(Object? json) {
    if (json is! Map || json['id'] == null) return null;
    return IdentityCandidate(
      id: '${json['id']}',
      title: json['title'] as String? ?? '',
      authors: [for (final a in (json['authors'] as List? ?? const [])) '$a'],
      year: (json['year'] as num?)?.toInt(),
      publisher: json['publisher'] as String?,
      coverUrl: json['coverUrl'] as String?,
      score: (json['score'] as num?)?.toInt() ?? 0,
    );
  }
}

enum IdentityStatus {
  /// Ligado a uma edição (sozinho, com certeza, ou escolhido pelo usuário).
  matched,

  /// Há palpites: o app pergunta "É este livro?".
  needsConfirmation,

  /// Nada parecido no catálogo.
  notFound,
}

/// Resultado da identificação de um arquivo.
class BookIdentity {
  const BookIdentity({
    required this.status,
    required this.checkedAt,
    this.match,
    this.candidates = const [],
    this.score = 0,
    this.matchedBy,
  });

  final IdentityStatus status;
  final EditionMatch? match;
  final List<IdentityCandidate> candidates;
  final int score;

  /// isbn, title ou user (escolhido à mão).
  final String? matchedBy;
  final DateTime checkedAt;

  bool get isMatched => status == IdentityStatus.matched && match != null;

  Map<String, Object?> toJson() => {
    'status': status.name,
    if (match != null) 'match': match!.toJson(),
    if (candidates.isNotEmpty) 'candidates': [for (final c in candidates) c.toJson()],
    'score': score,
    if (matchedBy != null) 'matchedBy': matchedBy,
    'checkedAt': checkedAt.toIso8601String(),
  };

  static BookIdentity? fromJson(Object? json) {
    if (json is! Map) return null;
    final status = IdentityStatus.values.asNameMap()[json['status']];
    if (status == null) return null;
    return BookIdentity(
      status: status,
      match: EditionMatch.fromJson(json['match']),
      candidates: [for (final c in (json['candidates'] as List? ?? const [])) ?IdentityCandidate.fromJson(c)],
      score: (json['score'] as num?)?.toInt() ?? 0,
      matchedBy: json['matchedBy'] as String?,
      checkedAt: DateTime.tryParse(json['checkedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
