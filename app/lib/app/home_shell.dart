import 'package:material_ui/material_ui.dart';

import '../features/catalog/ui/catalog_placeholder_screen.dart';
import '../features/library/ui/library_screen.dart';

/// Navegação principal do app. Novas seções (catálogo, leitor, conversor)
/// entram aqui conforme as próximas etapas forem implementadas.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _pages = <Widget>[
    LibraryScreen(),
    CatalogPlaceholderScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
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
        ],
      ),
    );
  }
}
