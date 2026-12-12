import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../domain/book_identity.dart';
import 'identity_picker.dart';

/// "Identificado como …", "É este livro?" ou "Não identificado", no detalhe
/// do livro. Acompanha o item pela biblioteca, então atualiza sozinho.
class IdentityRow extends StatelessWidget {
  const IdentityRow({super.key, required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final item = library.items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final identity = item.identity;
    final busy = library.isIdentifying(item);

    final (IconData icon, String label, String? detail, String? action) = switch (identity?.status) {
      _ when busy => (Icons.manage_search, 'Identificando o livro…', null, null),
      IdentityStatus.matched when identity!.match != null => (
        Icons.verified_outlined,
        'Identificado como',
        _describe(identity.match!.workTitle, identity.match!.authors, identity.match!.year),
        'Trocar',
      ),
      IdentityStatus.needsConfirmation => (
        Icons.help_outline,
        'É este livro?',
        identity!.candidates.isEmpty
            ? null
            : _describe(
                identity.candidates.first.title,
                identity.candidates.first.authors,
                identity.candidates.first.year,
              ),
        'Escolher',
      ),
      IdentityStatus.notFound => (Icons.search_off, 'Não identificado no catálogo', null, 'Buscar'),
      _ => (Icons.manage_search, 'Ainda não identificado', null, 'Identificar'),
    };

    return Material(
      key: const Key('identity-row'),
      color: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: busy || action == null ? null : () => _act(context, library, item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              if (busy)
                const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(icon, size: 20, color: identity?.isMatched == true ? scheme.primary : muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                    if (detail != null)
                      Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              if (action != null && !busy)
                TextButton(onPressed: () => _act(context, library, item), child: Text(action)),
            ],
          ),
        ),
      ),
    );
  }

  static String _describe(String title, List<String> authors, int? year) =>
      [title, if (authors.isNotEmpty) authors.take(2).join(', '), ?year?.toString()].join(' · ');

  Future<void> _act(BuildContext context, LibraryController library, LibraryItem item) async {
    if (item.identity == null) {
      try {
        await library.identifyAgain(item);
      } on BackendException catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
      return;
    }
    await showIdentityPicker(context, item);
  }
}
