import 'dart:ui' as ui;

import 'package:booktok/features/posts/domain/quote_post.dart';
import 'package:booktok/features/posts/ui/share_post.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('imagem do post sai em 1080 × 1350 e troca as cores', (tester) async {
    final post = QuotePost.create(
      itemId: 'x',
      bookTitle: 'Dom Casmurro',
      bookAuthor: 'Machado de Assis',
      quote: 'Não consultes dicionários. ' * 30,
      comment: 'Achei que era outra coisa!',
      location: const QuoteLocation(label: 'pág. 1'),
    );
    await tester.pumpWidget(MaterialApp(home: PostShareScreen(post: post)));
    await tester.pump();
    expect(find.text('Achei que era outra coisa!'), findsOneWidget);
    expect(find.text('Compartilhar imagem'), findsOneWidget);

    await tester.tap(find.text('Escuro'));
    await tester.pumpAndSettle();
    expect(tester.widget<ShareCard>(find.byType(ShareCard)).style, ShareCardStyle.dark);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Achei que era outra coisa!'), findsNothing);

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.ancestor(of: find.byType(ShareCard), matching: find.byType(RepaintBoundary)).first,
    );
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: ShareCard.pixelRatio));
    expect(image!.width, 1080);
    expect(image.height, 1350);
    image.dispose();
    // Trecho longo é encurtado com reticências.
    final quote = tester
        .widgetList<Text>(find.descendant(of: find.byType(ShareCard), matching: find.byType(Text)))
        .map((t) => t.data ?? '')
        .firstWhere((t) => t.startsWith('Não consultes'));
    expect(quote, endsWith('…'));
    expect(tester.takeException(), isNull);
    expect(ui.ImageByteFormat.png, isNotNull);
  });
}
