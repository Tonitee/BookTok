import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../../identify/ui/identity_row.dart';
import '../../profile/domain/reading_stats.dart';
import '../../profile/profile_controller.dart';
import '../domain/book_format.dart';
import '../domain/library_item.dart';
import '../../reader/reader_launcher.dart';
import '../library_controller.dart';
import 'book_cover.dart';

Future<void> showItemDetails(BuildContext context, LibraryItem item) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // A folha é de vidro e flutua com margem; o fundo do modal fica transparente.
    backgroundColor: Colors.transparent,
    elevation: 0,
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

    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final progress = item.progress?.fraction;
    // Tempo e páginas gravados pelo leitor para este livro (sessões do Perfil).
    final stats = context.watch<ProfileController?>()?.stats;
    final readTime = stats?.totalForItem(item.id) ?? Duration.zero;
    final readPages = stats?.pagesForItem(item.id) ?? 0;

    Widget action(IconData icon, String label, VoidCallback onTap, {Color? color}) => Expanded(
      child: Material(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.8),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: color ?? scheme.onSurface),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(color: color ?? scheme.onSurface),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: GlassSurface(
          borderRadius: BorderRadius.circular(32),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 96, height: 144, child: BookCover(item: item, cover: controller.coverFor(item))),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                          ),
                          if (item.author != null) ...[
                            const SizedBox(height: 2),
                            Text(item.author!, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                          ],
                          const SizedBox(height: 10),
                          Text(
                            '${item.format.label} · ${formatBytes(item.sizeBytes)} · adicionado em ${formatDate(item.addedAt)}',
                            style: theme.textTheme.bodySmall?.copyWith(color: muted),
                          ),
                          if (progress != null && progress > 0) ...[
                            const SizedBox(height: 14),
                            FloatingProgressBar(value: progress),
                            const SizedBox(height: 6),
                            Text(
                              '${(progress * 100).round()}% lido',
                              style: theme.textTheme.bodySmall?.copyWith(color: muted),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            key: const Key('item-reading-time'),
                            children: [
                              Icon(Icons.schedule, size: 16, color: muted),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  readTime < const Duration(minutes: 1)
                                      ? 'Nenhum tempo de leitura ainda'
                                      : [
                                          '${formatDuration(readTime)} de leitura',
                                          if (readPages > 0) '$readPages ${readPages == 1 ? 'página' : 'páginas'}',
                                        ].join(' · '),
                                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                IdentityRow(itemId: item.id),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
                  onPressed: () {
                    Navigator.pop(context);
                    openReader(context, item);
                  },
                  child: Text(item.progress == null ? 'Ler' : 'Continuar lendo'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (item.format == BookFormat.pdf) ...[
                      action(Icons.transform, 'EPUB', () => _convertToEpub(context, controller)),
                      const SizedBox(width: 8),
                    ],
                    action(Icons.edit_outlined, 'Renomear', () => _rename(context, controller)),
                    const SizedBox(width: 8),
                    action(Icons.delete_outline, 'Remover', () => _remove(context, controller), color: scheme.error),
                  ],
                ),
              ],
            ),
          ),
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
