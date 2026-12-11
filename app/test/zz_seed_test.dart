import 'dart:io';
import 'package:booktok/features/library/data/library_repository.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('seed', () async {
    final repo = LibraryRepository(Directory('/root/.local/share/com.booktok.booktok/library'));
    await repo.importFile('/tmp/seed/dom-casmurro.epub');
    await repo.importFile('/tmp/seed/dom.pdf', originalName: 'Dom Casmurro (PDF).pdf');
  });
}
