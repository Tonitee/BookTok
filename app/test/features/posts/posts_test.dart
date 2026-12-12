import 'dart:io';
import 'dart:ui';

import 'package:booktok/features/posts/data/posts_repository.dart';
import 'package:booktok/features/posts/domain/quote_post.dart';
import 'package:booktok/features/posts/posts_controller.dart';
import 'package:booktok/features/posts/ui/post_parts.dart';
import 'package:booktok/features/reader/widgets/quote_selection.dart';
import 'package:booktok/features/reader/widgets/reader_zones.dart';
import 'package:booktok/features/reader/widgets/selectable_text_layout.dart';
import 'package:flutter_test/flutter_test.dart';

QuotePost _post(String quote, {DateTime? at, String? comment}) => QuotePost.create(
  itemId: 'livro-1',
  bookTitle: 'Dom Casmurro',
  bookAuthor: 'Machado de Assis',
  quote: quote,
  comment: comment,
  location: const QuoteLocation(label: 'pág. 12', page: 12, percent: 0.1),
  now: at,
);

void main() {
  group('QuotePost', () {
    test('ida e volta em JSON, pronto para sincronizar depois', () {
      final post = _post('Uma noite destas', comment: '  bonito  ', at: DateTime(2026, 12, 11, 15));
      final back = QuotePost.fromJson(post.toJson())!;
      expect(back.id, post.id);
      expect(back.id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(back.comment, 'bonito');
      expect(back.location.page, 12);
      expect(back.location.label, 'pág. 12');
      expect(back.createdAt, DateTime(2026, 12, 11, 15));
      expect(back.needsSync, isTrue);
      expect(QuotePost.fromJson({'id': 1}), isNull);
    });

    test('comentário vazio vira nulo', () {
      expect(_post('x', comment: '   ').comment, isNull);
    });

    test('cleanQuote junta linhas do PDF e desfaz hifenização', () {
      expect(
        cleanQuote('Era uma vez um li-\nvro muito\nbom.\n\nOutro   parágrafo.'),
        'Era uma vez um livro muito bom.\n\nOutro parágrafo.',
      );
      expect(cleanQuote('  a￼b  '), 'ab');
    });
  });

  test('relativeTime', () {
    final now = DateTime(2026, 12, 11, 18);
    expect(relativeTime(now.subtract(const Duration(seconds: 20)), now: now), 'agora');
    expect(relativeTime(now.subtract(const Duration(minutes: 5)), now: now), 'há 5 min');
    expect(relativeTime(now.subtract(const Duration(hours: 3)), now: now), 'há 3 h');
    expect(relativeTime(DateTime(2026, 12, 10, 23), now: now), 'ontem');
    expect(relativeTime(DateTime(2026, 12, 7), now: now), 'há 4 dias');
    expect(relativeTime(DateTime(2026, 11, 12), now: now), '12 de nov.');
    expect(relativeTime(DateTime(2025, 3, 2), now: now), '2 de mar. 2025');
  });

  test('PostsController grava, edita, apaga e desfaz', () async {
    final dir = Directory.systemTemp.createTempSync('booktok_posts_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final posts = PostsController(PostsRepository(dir));
    await posts.load();
    expect(posts.posts, isEmpty);

    final older = await posts.add(_post('primeiro', at: DateTime(2026, 12, 1)));
    final newer = await posts.add(_post('segundo', at: DateTime(2026, 12, 2)));
    await posts.updateComment(older.id, 'gostei');

    final reloaded = PostsController(PostsRepository(dir));
    await reloaded.load();
    expect(reloaded.posts.map((p) => p.quote), ['segundo', 'primeiro']);
    expect(reloaded.posts.last.comment, 'gostei');
    expect(reloaded.posts.last.updatedAt, isNotNull);
    expect(reloaded.forItem('livro-1'), hasLength(2));

    await reloaded.delete(newer.id);
    expect(reloaded.posts.map((p) => p.quote), ['primeiro']);
    await reloaded.restore(newer);
    expect(reloaded.posts.map((p) => p.quote), ['segundo', 'primeiro']);
  });

  test('zonas do leitor: bordas viram, centro é seguro', () {
    expect(ReaderZones.of(10, 400), ReaderZone.previous);
    expect(ReaderZones.of(200, 400), ReaderZone.center);
    expect(ReaderZones.of(390, 400), ReaderZone.next);
    expect(ReaderZones.isCenter(150, 400), isTrue);
  });

  group('seleção de texto do PDF', () {
    // "Olá mundo" numa linha: cada caractere com 10 px de largura.
    const text = 'Olá mundo\nfim';
    final rects = <Rect>[
      for (var i = 0; i < 9; i++) Rect.fromLTWH(i * 10.0, 0, 10, 14),
      Rect.zero,
      for (var i = 0; i < 3; i++) Rect.fromLTWH(i * 10.0, 20, 10, 14),
    ];
    final layout = CharRectsTextLayout(text, rects);

    test('palavra no toque e texto do intervalo', () {
      final i = layout.indexAt(const Offset(55, 7))!;
      expect(layout.wordAt(i), const TextRange(start: 4, end: 9));
      expect(layout.textFor(0, 13), text);
      expect(layout.indexAt(const Offset(500, 500), maxDistance: 28), isNull);
    });

    test('um retângulo por linha', () {
      final r = layout.rectsFor(0, 13);
      expect(r, hasLength(2));
      expect(r.first, const Rect.fromLTWH(0, 0, 90, 14));
    });

    test('estender até depois da última palavra inclui a pontuação', () {
      final start = QuoteSelection.start(layout, const Offset(5, 7))!;
      expect(start.text, 'Olá');
      final extended = start.extendTo(const Offset(95, 7));
      expect(extended.text, 'Olá mundo');
    });

    test('wordIn pega a palavra com acento e apóstrofo', () {
      expect(wordIn("d'água fria", 3), const TextRange(start: 0, end: 6));
      expect(wordIn('um, dois', 2), const TextRange(start: 0, end: 2));
    });
  });
}
