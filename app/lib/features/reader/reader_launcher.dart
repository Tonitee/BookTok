import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../library/domain/book_format.dart';
import '../library/domain/library_item.dart';
import '../library/library_controller.dart';
import 'comic/comic_reader_screen.dart';
import 'epub/epub_reader_screen.dart';
import 'pdf/pdf_reader_screen.dart';

/// Abre o leitor certo para o formato do item.
Future<void> openReader(BuildContext context, LibraryItem item) {
  final path = context.read<LibraryController>().fileFor(item).path;
  final Widget screen = switch (item.format) {
    BookFormat.pdf => PdfReaderScreen(item: item, filePath: path),
    BookFormat.epub => EpubReaderScreen(item: item, filePath: path),
    BookFormat.cbz || BookFormat.cbr => ComicReaderScreen(item: item),
  };
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
}
