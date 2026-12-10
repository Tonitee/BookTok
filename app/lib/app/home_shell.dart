import 'package:material_ui/material_ui.dart';

import '../features/catalog/ui/catalog_screen.dart';
import '../features/library/ui/library_screen.dart';
import '../features/profile/ui/profile_screen.dart';

/// Navegação principal do app: biblioteca, catálogo e perfil.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _profileTab = 2;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      LibraryScreen(onOpenProfile: () => setState(() => _index = _profileTab)),
      const CatalogScreen(),
      const ProfileScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.local_library_outlined),
            selectedIcon: Icon(Icons.local_library),
            label: 'Biblioteca',
          ),
          NavigationDestination(
            icon: Icon(Icons.travel_explore_outlined),
            selectedIcon: Icon(Icons.travel_explore),
            label: 'Catálogo',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }
}
