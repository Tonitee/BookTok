import 'package:material_ui/material_ui.dart';

import '../core/ui/glass.dart';

/// Um destino do menu flutuante: só ícone (o nome vira tooltip e leitor de tela).
class FloatingNavItem {
  const FloatingNavItem({required this.icon, required this.selectedIcon, required this.label});

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Menu principal em vidro fosco, flutuando sobre o conteúdo, sem rótulos.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({super.key, required this.items, required this.selectedIndex, required this.onSelected});

  final List<FloatingNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Altura da ilha + margem inferior, para o conteúdo reservar espaço.
  static const height = 64.0;
  static const bottomMargin = 16.0;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: bottomMargin),
      child: Center(
        heightFactor: 1,
        child: GlassSurface(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < items.length; i++)
                  _NavButton(item: items[i], selected: i == selectedIndex, onTap: () => onSelected(i)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap});

  final FloatingNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              customBorder: const StadiumBorder(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: 64,
                height: 48,
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: selected ? scheme.primary.withValues(alpha: 0.16) : Colors.transparent,
                ),
                child: Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 26,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
