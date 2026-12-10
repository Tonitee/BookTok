import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import 'app/booktok_app.dart';
import 'core/app_settings.dart';
import 'core/backend_client.dart';
import 'features/library/data/library_repository.dart';
import 'features/library/library_controller.dart';
import 'features/reader/pdf/pdf_cover.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  final settings = await AppSettings.load();
  final repository = await LibraryRepository.openDefault();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        Provider(create: (_) => BackendClient(settings)),
        ChangeNotifierProvider(
          create: (_) => LibraryController(repository, pdfCoverRenderer: renderPdfCover)..load(),
        ),
      ],
      child: const BookTokApp(),
    ),
  );
}
