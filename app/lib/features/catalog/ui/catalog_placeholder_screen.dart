import 'package:material_ui/material_ui.dart';

/// Placeholder da etapa 3: o catálogo virá do backend (Open Library,
/// Google Books e Comic Vine), só com informações e capas.
class CatalogPlaceholderScreen extends StatelessWidget {
  const CatalogPlaceholderScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Catálogo')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.travel_explore, size: 64, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text('Em breve', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Busca de livros e quadrinhos com informações e capas.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
