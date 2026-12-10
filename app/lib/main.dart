import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app/booktok_app.dart';
import 'features/library/data/library_repository.dart';
import 'features/library/library_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = await LibraryRepository.openDefault();

  runApp(
    ChangeNotifierProvider(
      create: (_) => LibraryController(repository)..load(),
      child: const BookTokApp(),
    ),
  );
}
