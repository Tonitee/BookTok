import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/app_settings.dart';
import '../../../core/ui/glass.dart';

/// Menu do quadrinho (um botão só na ilha do leitor): como a leitura guiada
/// mostra os textos, o sentido da leitura e a conferência das áreas achadas.
/// Painel de vidro logo acima da ilha, como o de aparência do EPUB.
class ComicOptionsSheet extends StatefulWidget {
  const ComicOptionsSheet({
    super.key,
    required this.showDetected,
    required this.onGuidedStyle,
    required this.onRightToLeft,
    required this.onShowDetected,
  });

  final bool showDetected;
  final ValueChanged<String> onGuidedStyle;
  final ValueChanged<bool> onRightToLeft;
  final ValueChanged<bool> onShowDetected;

  @override
  State<ComicOptionsSheet> createState() => _ComicOptionsSheetState();
}

class _ComicOptionsSheetState extends State<ComicOptionsSheet> {
  late bool _showDetected = widget.showDetected;

  static const _styles = [
    ('popup', 'Texto em destaque', 'O texto aparece ampliado por cima da página'),
    ('balloons', 'Quadros e textos', 'Aproxima cada quadro e depois cada texto'),
    ('panels', 'Só quadros', 'Aproxima quadro a quadro'),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
        child: GlassSurface(
          borderRadius: BorderRadius.circular(28),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Leitura guiada · deslize para cima e para baixo', style: label),
                  const SizedBox(height: 6),
                  for (final (value, title, subtitle) in _styles)
                    _Choice(
                      title: title,
                      subtitle: subtitle,
                      selected: settings.guidedStyle == value,
                      onTap: () => widget.onGuidedStyle(value),
                    ),
                  const SizedBox(height: 12),
                  Text('Sentido da leitura', style: label),
                  const SizedBox(height: 10),
                  GlassSegmentedSelector<bool>(
                    segments: const [
                      GlassSegment(value: false, label: 'Ocidental'),
                      GlassSegment(value: true, label: 'Mangá'),
                    ],
                    selected: settings.comicRightToLeft,
                    onChanged: widget.onRightToLeft,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: Text('Mostrar áreas achadas', style: theme.textTheme.bodyMedium)),
                      Switch(
                        value: _showDetected,
                        onChanged: (v) {
                          setState(() => _showDetected = v);
                          widget.onShowDetected(v);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.title, required this.subtitle, required this.selected, required this.onTap});

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontFamily: serifFamily,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                    Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: Icon(Icons.check_rounded, color: scheme.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
