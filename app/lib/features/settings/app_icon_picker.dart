import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart';

import '../../core/app_icon.dart';

/// Escolha do ícone do app na tela inicial do celular.
class AppIconPicker extends StatefulWidget {
  const AppIconPicker({super.key});

  @override
  State<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends State<AppIconPicker> {
  String? _current;

  @override
  void initState() {
    super.initState();
    AppIconService.current().then((key) {
      if (mounted) setState(() => _current = key);
    });
  }

  Future<void> _pick(String key) async {
    if (key == _current) return;
    final previous = _current;
    setState(() => _current = key);
    try {
      await AppIconService.set(key);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _current = previous);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não deu para trocar o ícone: ${e.message}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ListTile(
          leading: Icon(Icons.apps_outlined),
          title: Text('Ícone do app'),
          subtitle: Text('Como o Lido aparece na tela inicial do celular.'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final option in AppIconService.options)
                _IconChoice(
                  option: option,
                  selected: option.key == (_current ?? 'a'),
                  color: theme.colorScheme.primary,
                  onTap: AppIconService.supported ? () => _pick(option.key) : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _IconChoice extends StatelessWidget {
  const _IconChoice({required this.option, required this.selected, required this.color, this.onTap});

  final AppIconOption option;
  final bool selected;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Ícone ${option.name}',
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(19),
                border: Border.all(color: selected ? color : Colors.transparent, width: 2.5),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(option.preview, width: 58, height: 58, filterQuality: FilterQuality.medium),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              option.name,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? color : theme.colorScheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
