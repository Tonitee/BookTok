import 'package:booktok/features/library/library_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android e iOS abrem o seletor sem filtro (CBZ/CBR não têm MIME)', () {
    expect(LibraryController.systemPickerFiltersComics(TargetPlatform.android), isFalse);
    expect(LibraryController.systemPickerFiltersComics(TargetPlatform.iOS), isFalse);
    expect(LibraryController.systemPickerFiltersComics(TargetPlatform.linux), isTrue);
    expect(LibraryController.systemPickerFiltersComics(TargetPlatform.windows), isTrue);
    expect(LibraryController.systemPickerFiltersComics(TargetPlatform.macOS), isTrue);
  });
}
