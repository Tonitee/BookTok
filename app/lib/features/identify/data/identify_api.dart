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

  static String _kind(LibraryItem item) => item.kind == ContentKind.comic ? 'comic' : 'book';
}
