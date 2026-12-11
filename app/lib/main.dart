import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import 'app/booktok_app.dart';
import 'core/app_settings.dart';
import 'core/backend_client.dart';
import 'features/library/data/library_repository.dart';
import 'features/library/library_controller.dart';
import 'features/posts/data/posts_repository.dart';
import 'features/posts/posts_controller.dart';
import 'features/profile/data/reading_reminders.dart';
import 'features/profile/data/sessions_repository.dart';
import 'features/profile/profile_controller.dart';
import 'features/reader/pdf/pdf_cover.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  final settings = await AppSettings.load();
  final repository = await LibraryRepository.openDefault();
  final sessions = await SessionsRepository.openDefault();
  final posts = PostsController(await PostsRepository.openDefault())..load();
  final reminders = await LocalReadingReminders.create();
  final library = LibraryController(repository, pdfCoverRenderer: renderPdfCover)..load();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        Provider(create: (_) => BackendClient(settings)),
        ChangeNotifierProvider.value(value: library),
        ChangeNotifierProvider.value(value: posts),
        ChangeNotifierProvider(
          create: (_) => ProfileController(
            repository: sessions,
            settings: settings,
            library: library,
            reminders: reminders,
          )..load(),
        ),
      ],
      child: const BookTokApp(),
    ),
  );
}
