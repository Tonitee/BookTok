import '../../../core/backend_client.dart';
import '../../library/domain/book_format.dart';
import '../../library/domain/library_item.dart';
import '../domain/book_identity.dart';

/// Fala com /api/identify: manda só as pistas do arquivo, nunca o arquivo.
class IdentifyApi {
  const IdentifyApi(this.client);
  final BackendClient client;

  Future<BookIdentity> identify(LibraryItem item) async {
    final hints = item.hints ?? FileHints.empty;
    final json = await client.postJson('/api/identify', {
      'kind': _kind(item),
      'isbns': hints.isbns,
      'title': item.title,
      'author': ?item.author,
      'series': ?hints.series,
      'number': ?hints.number,
      'publisher': ?hints.publisher,
      'year': ?hints.year,
      'pageCount': ?hints.pageCount,
      'language': ?hints.language,
      'fileName': item.originalName,
    });
    final match = EditionMatch.fromJson(json['match']);
    final candidates = [for (final c in (json['candidates'] as List? ?? const [])) ?IdentityCandidate.fromJson(c)];
    return BookIdentity(
      status: match != null
          ? IdentityStatus.matched
          : candidates.isEmpty
          ? IdentityStatus.notFound
          : IdentityStatus.needsConfirmation,
      match: match,
      candidates: candidates,
      score: (json['score'] as num?)?.toInt() ?? 0,
      matchedBy: json['matchedBy'] as String?,
      checkedAt: DateTime.now(),
    );
  }

  /// O usuário escolheu um palpite (ou um item da busca do catálogo).
  Future<EditionMatch> confirm(LibraryItem item, String candidateId) async {
    final hints = item.hints ?? FileHints.empty;
    final json = await client.postJson('/api/identify/confirm', {
      'candidateId': candidateId,
      'kind': _kind(item),
      'isbn': ?hints.isbns.firstOrNull,
      'number': ?hints.number,
      'pageCount': ?hints.pageCount,
      'language': ?hints.language,
    });
    final match = EditionMatch.fromJson(json);
    if (match == null) throw const BackendException('O servidor não devolveu a edição.');
    return match;
  }

  /// Cadastra no catálogo um livro que nenhuma fonte tem (precisa de conta).
  /// Devolve a edição e se ela já existia (mesmo ISBN, ou mesma obra e número).
  Future<({EditionMatch match, bool alreadyExisted})> submit(LibraryItem item, SubmitBookForm form) async {
    final json = await client.postJson('/api/identify/submit', {
      'kind': _kind(item),
      'title': form.title.trim(),
      'authors': [
        for (final a in form.authors.split(RegExp(r'[,;]')))
          if (a.trim().isNotEmpty) a.trim(),
      ],
      'isbn': ?_blank(form.isbn),
      'publisher': ?_blank(form.publisher),
      'year': ?int.tryParse(form.year.trim()),
      'pageCount': ?int.tryParse(form.pageCount.trim()),
      'number': ?_blank(form.number),
      'language': ?item.hints?.language,
    });
    final match = EditionMatch.fromJson(json['edition']);
    if (match == null) throw const BackendException('O servidor não devolveu o cadastro.');
    return (match: match, alreadyExisted: json['alreadyExisted'] == true);
  }

  static String? _blank(String s) => s.trim().isEmpty ? null : s.trim();

  static String _kind(LibraryItem item) => item.kind == ContentKind.comic ? 'comic' : 'book';
}

/// Campos do formulário "Cadastrar livro", como o usuário digitou.
class SubmitBookForm {
  const SubmitBookForm({
    required this.title,
    this.authors = '',
    this.isbn = '',
    this.publisher = '',
    this.year = '',
    this.pageCount = '',
    this.number = '',
  });

  final String title;

  /// Separados por vírgula.
  final String authors;
  final String isbn;
  final String publisher;
  final String year;
  final String pageCount;

  /// HQs: número da edição.
  final String number;

  /// Preenche com o que o arquivo já disse.
  factory SubmitBookForm.fromItem(LibraryItem item) {
    final h = item.hints ?? FileHints.empty;
    final comic = item.kind == ContentKind.comic;
    return SubmitBookForm(
      title: comic && h.series != null ? h.series! : item.title,
      authors: item.author ?? '',
      isbn: h.isbns.firstOrNull ?? '',
      publisher: h.publisher ?? '',
      year: h.year?.toString() ?? '',
      pageCount: h.pageCount?.toString() ?? '',
      number: h.number ?? '',
    );
  }
}
