import 'dart:convert';
import 'dart:io';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/backend_client.dart';
import 'package:booktok/features/account/account_controller.dart';
import 'package:booktok/features/account/shelf_sync.dart';
import 'package:booktok/features/identify/data/identify_api.dart';
import 'package:booktok/features/identify/domain/book_identity.dart';
import 'package:booktok/features/identify/domain/isbn.dart';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:booktok/features/library/data/metadata_extractor.dart';
import 'package:booktok/features/library/domain/book_format.dart';
import 'package:booktok/features/library/domain/library_item.dart';
import 'package:booktok/features/library/domain/reading_progress.dart';
import 'package:booktok/features/library/library_controller.dart';
import 'package:booktok/features/profile/domain/reading_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';

const _hpMatch = {
  'editionId': 'ed-1',
  'workId': 'w-1',
  'kind': 'book',
  'title': "Harry Potter and the Philosopher's Stone",
  'workTitle': "Harry Potter and the Philosopher's Stone",
  'authors': ['J. K. Rowling'],
  'year': 1997,
  'isbn': '9780747532699',
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

void main() {
  group('ISBN', () {
    test('normaliza ISBN-10 e 13 e recusa dígito errado', () {
      expect(toIsbn13('0-7475-3269-9'), '9780747532699');
      expect(toIsbn13('urn:isbn:978-0-7475-3269-9'), '9780747532699');
      expect(toIsbn13('0-8044-2957-X'), '9780804429573');
      expect(toIsbn13('9780747532690'), isNull);
      expect(toIsbn13('urn:uuid:1234'), isNull);
    });

    test('acha ISBN na ficha catalográfica', () {
      const ficha =
          'Dados Internacionais de Catalogação na Publicação (CIP)\n'
          'ISBN 978-0-7475-3269-9 (e-book)\nISBN: 0-8044-2957-X\nCDD 869.3';
      expect(findIsbns(ficha), ['9780747532699', '9780804429573']);
      expect(findIsbns('telefone 978 0 7475 sem isbn'), isEmpty);
    });
  });

  group('pistas do arquivo', () {
    late Directory dir;
    const extractor = MetadataExtractor();
    setUp(() => dir = Directory.systemTemp.createTempSync('lido_hints_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('EPUB: ISBN do dc:identifier, editora, ano e idioma', () {
      final file = writeEpub(
        dir,
        'hp.epub',
        extraMetadata: '''
        <dc:identifier opf:scheme="ISBN" xmlns:opf="http://www.idpf.org/2007/opf">978-0-7475-3269-9</dc:identifier>
        <dc:identifier>urn:uuid:0b1c</dc:identifier>
        <dc:publisher>Rocco</dc:publisher><dc:date>2000-04-01</dc:date><dc:language>pt-BR</dc:language>''',
      );
      final hints = extractor.extract(file.path, BookFormat.epub).hints;
      expect(hints.isbns, ['9780747532699']);
      expect(hints.publisher, 'Rocco');
      expect(hints.year, 2000);
      expect(hints.language, 'pt-BR');
    });

    test('EPUB sem ISBN no OPF: procura na página de créditos', () {
      final file = writeEpub(dir, 'dc.epub', chapter1Extra: '<p>ISBN 978-0-7475-3269-9</p>');
      expect(extractor.extract(file.path, BookFormat.epub).hints.isbns, ['9780747532699']);
    });

    test('CBZ: série, número, editora, ano e GTIN do ComicInfo', () {
      final file = writeCbz(
        dir,
        'hq.cbz',
        comicInfoExtra: '<Publisher>Panini</Publisher><Year>2019</Year><GTIN>9780747532699</GTIN>',
      );
      final hints = extractor.extract(file.path, BookFormat.cbz).hints;
      expect(hints.series, 'Turma da Mônica');
      expect(hints.number, '1');
      expect(hints.publisher, 'Panini');
      expect(hints.year, 2019);
      expect(hints.isbns, ['9780747532699']);
      expect(hints.pageCount, greaterThan(0));
    });
  });

  group('identificação na biblioteca', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('lido_identify_');
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('identifica sozinho pelo ISBN e guarda no índice', () async {
      final requests = <Map<String, Object?>>[];
      final client = MockClient((request) async {
        expect(request.url.path, '/api/identify');
        requests.add((jsonDecode(request.body) as Map).cast<String, Object?>());
        return _json({'match': _hpMatch, 'score': 100, 'matchedBy': 'isbn', 'candidates': []});
      });
      final settings = await AppSettings.load();
      final repo = LibraryRepository(Directory('${dir.path}/lib'));
      final library = LibraryController(repo)..identifyApi = IdentifyApi(BackendClient(settings, httpClient: client));
      final src = writeEpub(dir, 'hp.epub', extraMetadata: '<dc:identifier>9780747532699</dc:identifier>');
      await library.importPaths([(path: src.path, name: 'hp.epub')]);
      await library.identifyPending();

      expect(requests.single['isbns'], ['9780747532699']);
      expect(requests.single['fileName'], 'hp.epub');
      final item = library.items.single;
      expect(item.identity!.status, IdentityStatus.matched);
      expect(item.editionId, 'ed-1');

      // Recarregando do disco, continua identificado e não pergunta de novo.
      final reloaded = LibraryController(LibraryRepository(Directory('${dir.path}/lib')))
        ..identifyApi = IdentifyApi(BackendClient(settings, httpClient: client));
      await reloaded.load();
      await reloaded.identifyPending();
      expect(reloaded.items.single.editionId, 'ed-1');
      expect(requests, hasLength(1));
    });

    test('sem certeza pergunta; confirmar liga o arquivo ao livro escolhido', () async {
      String? confirmedId;
      final client = MockClient((request) async {
        if (request.url.path == '/api/identify') {
          return _json({
            'match': null,
            'score': 72,
            'matchedBy': 'title',
            'candidates': [
              {
                'id': 'ol:OL1W',
                'title': 'Dom Casmurro',
                'authors': ['Machado de Assis'],
                'score': 72,
              },
            ],
          });
        }
        confirmedId = (jsonDecode(request.body) as Map)['candidateId'] as String;
        return _json({..._hpMatch, 'editionId': 'ed-dc', 'workTitle': 'Dom Casmurro'});
      });
      final settings = await AppSettings.load();
      final library = LibraryController(LibraryRepository(Directory('${dir.path}/lib')))
        ..identifyApi = IdentifyApi(BackendClient(settings, httpClient: client));
      final src = writeEpub(dir, 'dc.epub');
      await library.importPaths([(path: src.path, name: 'dc.epub')]);
      await library.identifyPending();

      var item = library.items.single;
      expect(item.identity!.status, IdentityStatus.needsConfirmation);
      expect(item.editionId, isNull);

      await library.confirmIdentity(item, 'ol:OL1W');
      item = library.items.single;
      expect(confirmedId, 'ol:OL1W');
      expect(item.editionId, 'ed-dc');
      expect(item.identity!.matchedBy, 'user');

      await library.rejectIdentity(item);
      expect(library.items.single.editionId, isNull);
      expect(library.items.single.identity!.status, IdentityStatus.notFound);
    });

    test('cadastrar livro novo liga o arquivo ao cadastro', () async {
      Map<String, Object?>? sent;
      final client = MockClient((request) async {
        expect(request.url.path, '/api/identify/submit');
        sent = (jsonDecode(request.body) as Map).cast<String, Object?>();
        return _json({
          'edition': {..._hpMatch, 'editionId': 'ed-novo', 'workTitle': 'Contos da Vila'},
          'alreadyExisted': false,
        });
      });
      final settings = await AppSettings.load();
      final library = LibraryController(LibraryRepository(Directory('${dir.path}/lib')))
        ..identifyApi = IdentifyApi(BackendClient(settings, httpClient: client));
      final src = writeCbz(dir, 'tm.cbz', comicInfoExtra: '<Publisher>Panini</Publisher><Year>2019</Year>');
      await library.importPaths([(path: src.path, name: 'tm.cbz')]);
      final item = library.items.single;

      final form = SubmitBookForm.fromItem(item);
      expect(form.title, 'Turma da Mônica');
      expect(form.number, '1');
      expect(form.publisher, 'Panini');
      expect(form.year, '2019');

      final existed = await library.submitBook(
        item,
        SubmitBookForm(title: form.title, authors: 'Mauricio de Sousa, Equipe MSP', number: form.number, year: '2019'),
      );
      expect(existed, isFalse);
      expect(sent!['kind'], 'comic');
      expect(sent!['authors'], ['Mauricio de Sousa', 'Equipe MSP']);
      expect(sent!['year'], 2019);
      expect(sent!.containsKey('isbn'), isFalse);
      expect(library.items.single.editionId, 'ed-novo');
      expect(library.items.single.identity!.matchedBy, 'user');
    });

    test('servidor fora do ar não marca nada (tenta de novo depois)', () async {
      final client = MockClient((_) async => throw http.ClientException('sem rede'));
      final settings = await AppSettings.load();
      final library = LibraryController(LibraryRepository(Directory('${dir.path}/lib')))
        ..identifyApi = IdentifyApi(BackendClient(settings, httpClient: client));
      final src = writeEpub(dir, 'dc.epub');
      await library.importPaths([(path: src.path, name: 'dc.epub')]);
      await library.identifyPending();
      expect(library.items.single.identity, isNull);
    });
  });

  group('conta e sincronização', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('criar conta guarda o token e manda Authorization; sessão expirada desloga', () async {
      final seen = <String, String?>{};
      final client = MockClient((request) async {
        seen[request.url.path] = request.headers['Authorization'];
        if (request.url.path == '/api/auth/register') {
          return _json({
            'token': 'tok-1',
            'expiresAt': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
            'user': {'id': 'u1', 'name': 'Antonio', 'email': 'a@b.com', 'hasPassword': true},
          });
        }
        return _json({'title': 'Sessão expirada', 'detail': 'Entre de novo na sua conta.'}, 401);
      });
      final prefs = await SharedPreferences.getInstance();
      final settings = await AppSettings.load();
      final backend = BackendClient(settings, httpClient: client);
      final account = AccountController(prefs, backend);
      expect(account.signedIn, isFalse);

      await account.register(email: 'a@b.com', password: '12345678', name: 'Antonio');
      expect(account.signedIn, isTrue);
      expect(prefs.getString('account.token'), 'tok-1');
      // Ao reabrir o app continua logado.
      expect(AccountController(prefs, BackendClient(settings, httpClient: client)).user?.name, 'Antonio');

      await expectLater(backend.getJson('/api/me'), throwsA(isA<BackendException>()));
      expect(seen['/api/me'], 'Bearer tok-1');
      await Future<void>.delayed(Duration.zero);
      expect(account.signedIn, isFalse);
      expect(account.sessionExpired, isTrue);
    });

    test('estante: só livros identificados e abertos; terminado vira lido', () {
      final base = LibraryItem(
        id: 'i1',
        title: 'HP',
        format: BookFormat.epub,
        fileName: 'i1.epub',
        originalName: 'hp.epub',
        sizeBytes: 1,
        addedAt: DateTime(2026),
      );
      final identity = BookIdentity(
        status: IdentityStatus.matched,
        match: EditionMatch.fromJson(_hpMatch),
        checkedAt: DateTime(2026),
      );
      final at = DateTime.utc(2026, 12, 12, 10);
      expect(ShelfSync.shelfUpdateFor(base), isNull);
      expect(ShelfSync.shelfUpdateFor(base.copyWith(identity: identity)), isNull);

      final reading = ShelfSync.shelfUpdateFor(
        base.copyWith(
          identity: identity,
          progress: ReadingProgress(position: 3, total: 10, percent: 0.35, updatedAt: at),
        ),
      )!;
      expect(reading['status'], 'reading');
      expect(reading['progress'], 0.35);

      final done = ShelfSync.shelfUpdateFor(
        base.copyWith(
          identity: identity,
          progress: ReadingProgress(position: 9, total: 10, percent: 1, updatedAt: at),
        ),
      )!;
      expect(done['status'], 'read');
      expect(done['finishedAt'], at.toIso8601String());
    });

    test('sessão tem id estável pelo início', () {
      final s = ReadingSession(
        itemId: 'i1',
        title: 'HP',
        kind: ContentKind.book,
        start: DateTime.utc(2026, 12, 12, 10),
        end: DateTime.utc(2026, 12, 12, 10, 30),
        pages: 12,
      );
      final json = ShelfSync.sessionJson(s, 'ed-1');
      expect(json['clientId'], 'i1|2026-12-12T10:00:00.000Z');
      expect(json['editionId'], 'ed-1');
      expect(
        ShelfSync.sessionJson(s.copyWith(end: DateTime.utc(2026, 12, 12, 11)), null)['clientId'],
        json['clientId'],
      );
    });
  });
}
