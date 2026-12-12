import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../library/domain/book_format.dart';
import '../library/domain/library_item.dart';
import '../library/library_controller.dart';
import '../library/ui/book_cover.dart';
import '../profile/profile_controller.dart';
import '../profile/ui/reading_time_tracker.dart';
import 'comic/comic_reader_screen.dart';
import 'epub/epub_reader_screen.dart';
import 'pdf/pdf_reader_screen.dart';
import 'widgets/book_open_route.dart';

/// Abre o leitor certo para o formato do item, contando o tempo de leitura.
/// A capa cresce de [from] (onde ela está na tela, em coordenadas globais) e
/// abre como um livro; ao fechar, volta para onde a capa do item estiver na
/// tela nesse momento (CoverAnchor). Depois anuncia as conquistas desbloqueadas.
Future<void> openReader(BuildContext context, LibraryItem item, {Rect? from}) async {
  final library = context.read<LibraryController>();
  final path = library.fileFor(item).path;
  final profile = context.read<ProfileController?>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final Widget reader = switch (item.format) {
    BookFormat.pdf => PdfReaderScreen(item: item, filePath: path),
    BookFormat.epub => EpubReaderScreen(item: item, filePath: path),
    BookFormat.cbz || BookFormat.cbr => ComicReaderScreen(item: item),
  };
  final screen = profile == null ? reader : ReadingTimeTracker(item: item, onSession: profile.record, child: reader);
  await Navigator.of(context).push(
    BookOpenRoute<void>(
      builder: (_) => screen,
      from: from,
      itemId: item.id,
      cover: BookCover(item: item, cover: library.coverFor(item)),
    ),
  );

  if (profile == null || messenger == null) return;
  // Dá tempo para a última sessão (gravada ao fechar o leitor) entrar.
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final fresh = await profile.takeNewAchievements();
  for (final a in fresh) {
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(a.icon, color: Colors.amber),
            const SizedBox(width: 12),
            Expanded(child: Text('Conquista desbloqueada: ${a.title}')),
          ],
        ),
      ),
    );
  }
}
