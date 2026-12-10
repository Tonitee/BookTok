import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../domain/book_format.dart';
import '../domain/library_item.dart';
import '../../reader/reader_launcher.dart';
import '../library_controller.dart';
import 'library_item_card.dart';

Future<void> showItemDetails(BuildContext context, LibraryItem item) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: context.read<LibraryController>(),
      child: _ItemDetails(item: item),
    ),
  );
}

class _ItemDetails extends StatelessWidget {
  const _ItemDetails({required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<LibraryController>();
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 96,
                  height: 144,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CoverImage(item: item, cover: controller.coverFor(item)),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title, style: theme.textTheme.titleLarge),
                      if (item.author != null) ...[
                        const SizedBox(height: 4),
                        Text(item.author!, style: theme.textTheme.bodyMedium),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          FormatBadge(format: item.format),
                          Text(formatBytes(item.sizeBytes), style: theme.textTheme.bodySmall),
                          Text('Adicionado em ${formatDate(item.addedAt)}', style: theme.textTheme.bodySmall),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.originalName,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                openReader(context, item);
              },
              icon: const Icon(Icons.chrome_reader_mode_outlined),
              label: Text(item.progress == null
                  ? 'Ler'
                  : 'Continuar (${(item.progress!.fraction * 100).round()}%)'),
            ),
            if (item.format == BookFormat.pdf) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _convertToEpub(context, controller),
                icon: const Icon(Icons.transform),
                label: const Text('Converter para EPUB'),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _rename(context, controller),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Renomear'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _remove(context, controller),
                    style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remover'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, LibraryController controller) async {
    final textController = TextEditingController(text: item.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renomear'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Título'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, textController.text), child: const Text('Salvar')),
        ],
      ),
    );
    textController.dispose();
    if (newTitle == null || newTitle.trim().isEmpty) return;
    await controller.rename(item, newTitle);
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _convertToEpub(BuildContext context, LibraryController controller) async {
    final backend = context.read<BackendClient>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Expanded(child: Text('Convertendo para EPUB…')),
          ],
        ),
      ),
    );

    try {
      final epub = await controller.convertPdfToEpub(item, backend);
      navigator.pop(); // diálogo
      navigator.pop(); // detalhes
      messenger.showSnackBar(SnackBar(
        content: Text('"${epub.title}" adicionado como EPUB.'),
        action: SnackBarAction(label: 'Ler', onPressed: () => openReader(navigator.context, epub)),
      ));
    } on BackendException catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(e.message), duration: const Duration(seconds: 10)));
    } catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Falha na conversão: $e')));
    }
  }

  Future<void> _remove(BuildContext context, LibraryController controller) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover da biblioteca?'),
        content: Text('"${item.title}" será apagado do app. O arquivo original não é afetado.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
        ],
      ),
    );
    if (confirmed != true) return;
    await controller.remove(item);
    if (context.mounted) Navigator.pop(context);
  }
}

String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits).replaceAll('.', ',')} ${units[unit]}';
}

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
