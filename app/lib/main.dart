import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/booktok_app.dart';
import 'core/app_settings.dart';
import 'core/backend_client.dart';
import 'features/account/account_controller.dart';
import 'features/account/shelf_sync.dart';
import 'features/identify/data/identify_api.dart';
import 'features/library/data/library_repository.dart';
import 'features/library/library_controller.dart';
import 'features/posts/data/posts_repository.dart';
import 'features/posts/posts_controller.dart';
import 'features/profile/data/reading_reminders.dart';
import 'features/profile/data/sessions_repository.dart';
import 'features/profile/profile_controller.dart';
import 'features/reader/pdf/pdf_cover.dart';
import 'features/reader/pdf/pdf_hints.dart';
import 'features/social/data/social_api.dart';
import 'features/social/feed_controller.dart';
import 'features/social/profile_sync.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  final settings = await AppSettings.load();
  final repository = await LibraryRepository.openDefault();
  final sessions = await SessionsRepository.openDefault();
  final posts = PostsController(await PostsRepository.openDefault())..load();
  final reminders = await LocalReadingReminders.create();
  final backend = BackendClient(settings);
  final prefs = await SharedPreferences.getInstance();
  final account = AccountController(prefs, backend);
  final library = LibraryController(repository, pdfCoverRenderer: renderPdfCover, pdfHintsReader: readPdfHints)
    ..identifyApi = IdentifyApi(backend)
    ..load();
  final profile = ProfileController(
    repository: sessions,
    settings: settings,
    library: library,
    reminders: reminders,
  )..load();
  final sync = ShelfSync(account: account, library: library, sessions: sessions, prefs: prefs);
  profile.addListener(sync.schedule);
  final socialApi = SocialApi(backend);
  final feed = FeedController(socialApi);
  SocialProfileSync(
    account: account,
    settings: settings,
    api: socialApi,
    prefs: prefs,
    avatarFile: () => profile.avatarFile,
    avatarChanges: profile,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        Provider.value(value: backend),
        ChangeNotifierProvider.value(value: account),
        ChangeNotifierProvider.value(value: sync),
        ChangeNotifierProvider.value(value: library),
        ChangeNotifierProvider.value(value: posts),
        ChangeNotifierProvider.value(value: profile),
        Provider.value(value: socialApi),
        ChangeNotifierProvider.value(value: feed),
      ],
      child: const BookTokApp(),
    ),
  );
}
