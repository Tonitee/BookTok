import 'package:material_ui/material_ui.dart';

import '../features/catalog/ui/catalog_screen.dart';
import '../features/home/home_screen.dart';
import '../features/library/ui/library_screen.dart';
import '../features/profile/ui/profile_screen.dart';
import '../features/social/ui/feed_screen.dart';
import 'floating_nav_bar.dart';

/// Navegação principal do app: início, biblioteca, feed, catálogo e perfil, num menu flutuante.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _libraryTab = 1;

  static const _items = [
    FloatingNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Início'),
    FloatingNavItem(icon: Icons.local_library_outlined, selectedIcon: Icons.local_library, label: 'Biblioteca'),
    FloatingNavItem(icon: Icons.forum_outlined, selectedIcon: Icons.forum, label: 'Feed'),
    FloatingNavItem(icon: Icons.travel_explore_outlined, selectedIcon: Icons.travel_explore, label: 'Catálogo'),
    FloatingNavItem(icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Perfil'),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      HomeScreen(onOpenLibrary: () => setState(() => _index = _libraryTab)),
      const LibraryScreen(),
      const FeedScreen(),
      const CatalogScreen(),
      const ProfileScreen(),
    ];
    // extendBody: o conteúdo passa por trás do menu (o vidro desfoca o que rola embaixo)
    // e as telas recebem a altura do menu em MediaQuery.padding.bottom.
    return Scaffold(
      extendBody: true,
      // TickerMode: as abas escondidas param as animações e não contam como
      // "à mostra" (a capa do livro só volta para uma aba visível).
      body: IndexedStack(
        index: _index,
        children: [for (var i = 0; i < pages.length; i++) TickerMode(enabled: i == _index, child: pages[i])],
      ),
      bottomNavigationBar: FloatingNavBar(
        items: _items,
        selectedIndex: _index,
        onSelected: (i) => setState(() => _index = i),
      ),
    );
  }
}
