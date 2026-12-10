enum CatalogKind { book, comic }

/// Item do catálogo vindo do backend (Open Library, Google Books, Comic Vine).
class CatalogItem {
  const CatalogItem({
    required this.id,
    required this.source,
    required this.kind,
    required this.title,
    this.subtitle,
    this.authors = const [],
    this.year,
    this.publisher,
    this.description,
    this.pageCount,
    this.issueCount,
    this.categories = const [],
    this.language,
    this.isbn,
    this.coverUrl,
    this.thumbnailUrl,
    this.externalUrl,
  });

  final String id;
  final String source;
  final CatalogKind kind;
  final String title;
  final String? subtitle;
  final List<String> authors;
  final int? year;
  final String? publisher;
  final String? description;
  final int? pageCount;
  final int? issueCount;
  final List<String> categories;
  final String? language;
  final String? isbn;
  final String? coverUrl;
  final String? thumbnailUrl;
  final String? externalUrl;

  factory CatalogItem.fromJson(Map<String, Object?> json) => CatalogItem(
        id: json['id'] as String,
        source: json['source'] as String? ?? '',
        kind: json['kind'] == 'comic' ? CatalogKind.comic : CatalogKind.book,
        title: json['title'] as String? ?? '',
        subtitle: json['subtitle'] as String?,
        authors: _strings(json['authors']),
        year: (json['year'] as num?)?.toInt(),
        publisher: json['publisher'] as String?,
        description: json['description'] as String?,
        pageCount: (json['pageCount'] as num?)?.toInt(),
        issueCount: (json['issueCount'] as num?)?.toInt(),
        categories: _strings(json['categories']),
        language: json['language'] as String?,
        isbn: json['isbn'] as String?,
        coverUrl: json['coverUrl'] as String?,
        thumbnailUrl: json['thumbnailUrl'] as String?,
        externalUrl: json['externalUrl'] as String?,
      );

  static List<String> _strings(Object? value) =>
      value is List ? value.whereType<String>().toList(growable: false) : const [];
}

class CatalogSourceStatus {
  const CatalogSourceStatus(this.source, this.ok, this.message);
  final String source;
  final bool ok;
  final String? message;

  factory CatalogSourceStatus.fromJson(Map<String, Object?> json) =>
      CatalogSourceStatus(json['source'] as String? ?? '', json['ok'] == true, json['message'] as String?);
}

class CatalogSearchResult {
  const CatalogSearchResult({required this.items, required this.sources});
  final List<CatalogItem> items;
  final List<CatalogSourceStatus> sources;

  factory CatalogSearchResult.fromJson(Map<String, Object?> json) => CatalogSearchResult(
        items: [
          for (final e in (json['items'] as List? ?? const []))
            CatalogItem.fromJson((e as Map).cast<String, Object?>()),
        ],
        sources: [
          for (final e in (json['sources'] as List? ?? const []))
            CatalogSourceStatus.fromJson((e as Map).cast<String, Object?>()),
        ],
      );
}
