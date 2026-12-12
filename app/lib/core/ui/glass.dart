import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// Superfície de vidro fosco: desfoca o que passa por trás, com um véu da cor
/// da superfície, borda fina e sombra suave. Mesma receita do menu flutuante.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
  });

  /// Espaço que telas reservam acima do conteúdo para um seletor flutuante (altura + margens).
  static const selectorBand = 44.0 + 12.0 * 2;

  final Widget child;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: const [
          BoxShadow(color: Color(0x24000000), blurRadius: 24, offset: Offset(0, 8)),
          BoxShadow(color: Color(0x12000000), blurRadius: 4, offset: Offset(0, 1)),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: dark ? 0.62 : 0.72),
              borderRadius: borderRadius,
              border: Border.all(color: scheme.onSurface.withValues(alpha: 0.10), width: 0.8),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Uma opção do [GlassSegmentedSelector].
class GlassSegment<T> {
  const GlassSegment({required this.value, required this.label});

  final T value;
  final String label;
}

/// Seletor em vidro fosco numa linha só (ex.: Todos / Livros / Quadrinhos).
///
/// Uma "lente" clara desliza até a opção escolhida. Dá para tocar numa opção
/// ou arrastar a lente com o dedo; ao soltar, ela encaixa na opção mais perto.
class GlassSegmentedSelector<T> extends StatefulWidget {
  const GlassSegmentedSelector({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.height = 44,
  });

  final List<GlassSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  State<GlassSegmentedSelector<T>> createState() => _GlassSegmentedSelectorState<T>();
}

class _GlassSegmentedSelectorState<T> extends State<GlassSegmentedSelector<T>> with SingleTickerProviderStateMixin {
  static const _inset = 4.0;

  /// Posição da lente, em "índices" (0 = primeira opção). Fracionária durante a animação/arrasto.
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: _selectedIndex.toDouble(),
  );
  bool _dragging = false;

  int get _selectedIndex =>
      widget.segments.indexWhere((s) => s.value == widget.selected).clamp(0, widget.segments.length - 1);

  @override
  void didUpdateWidget(GlassSegmentedSelector<T> old) {
    super.didUpdateWidget(old);
    if (!_dragging && old.selected != widget.selected) _animateTo(_selectedIndex);
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _animateTo(int index) {
    _position.animateTo(index.toDouble(), duration: const Duration(milliseconds: 280), curve: Curves.easeOutBack);
  }

  void _select(int index) {
    final value = widget.segments[index].value;
    if (value != widget.selected) {
      widget.onChanged(value);
    } else {
      _animateTo(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final count = widget.segments.length;
    final radius = BorderRadius.circular(widget.height / 2);
    final lensRadius = BorderRadius.circular(widget.height / 2 - _inset);

    return GlassSurface(
      borderRadius: radius,
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segmentWidth = (constraints.maxWidth - _inset * 2) / count;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _select(((d.localPosition.dx - _inset) / segmentWidth).floor().clamp(0, count - 1)),
              onHorizontalDragStart: (_) {
                _dragging = true;
                _position.stop();
              },
              onHorizontalDragUpdate: (d) =>
                  _position.value = (_position.value + d.delta.dx / segmentWidth).clamp(0.0, count - 1.0),
              onHorizontalDragEnd: (_) {
                _dragging = false;
                _select(_position.value.round().clamp(0, count - 1));
              },
              child: AnimatedBuilder(
                animation: _position,
                builder: (context, _) {
                  final pos = _position.value;
                  return Stack(
                    children: [
                      Positioned(
                        left: _inset + pos * segmentWidth,
                        top: _inset,
                        bottom: _inset,
                        width: segmentWidth,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: lensRadius,
                            color: dark ? Colors.white.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.92),
                            border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.18 : 0.7), width: 0.8),
                            boxShadow: dark
                                ? const []
                                : const [BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2))],
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          const SizedBox(width: _inset),
                          for (var i = 0; i < count; i++)
                            SizedBox(
                              width: segmentWidth,
                              child: _SegmentLabel(
                                label: widget.segments[i].label,
                                // 1 quando a lente está bem em cima desta opção, 0 longe dela.
                                emphasis: (1 - (pos - i).abs()).clamp(0.0, 1.0),
                                selected: i == _selectedIndex,
                                color: dark ? Colors.white : scheme.primary,
                                idleColor: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel({
    required this.label,
    required this.emphasis,
    required this.selected,
    required this.color,
    required this.idleColor,
  });

  final String label;
  final double emphasis;
  final bool selected;
  final Color color;
  final Color idleColor;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge!;
    return Semantics(
      button: true,
      selected: selected,
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(
            color: Color.lerp(idleColor, color, emphasis),
            fontWeight: FontWeight.lerp(FontWeight.w500, FontWeight.w700, emphasis),
          ),
        ),
      ),
    );
  }
}

/// Fonte serifada dos títulos (Noto Serif, embutida no app).
const serifFamily = 'NotoSerif';

/// Cabeçalho das telas principais: título grande em serifa e, à direita,
/// botões opcionais (normalmente [GlassIconButton]).
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({super.key, required this.title, this.trailing = const []});

  final String title;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                fontFamily: serifFamily,
                fontWeight: FontWeight.w700,
                fontSize: 34,
              ),
            ),
          ),
          ...trailing,
        ],
      ),
    );
  }
}

/// Botão redondo de vidro (ordenar, importar, voltar...).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, required this.tooltip, this.onPressed, this.size = 44});

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GlassSurface(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: size,
              child: IconTheme.merge(
                data: IconThemeData(color: Theme.of(context).colorScheme.onSurface, size: 22),
                child: Center(child: icon),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Campo de busca discreto: pílula um tom acima do fundo, sem sombra.
class PillSearchField extends StatelessWidget {
  const PillSearchField({
    super.key,
    required this.hint,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.trailing,
  });

  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SearchBar(
      controller: controller,
      hintText: hint,
      leading: Icon(Icons.search, color: scheme.onSurfaceVariant),
      trailing: [?trailing],
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      constraints: const BoxConstraints(minHeight: 46, maxHeight: 46),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
    );
  }
}
