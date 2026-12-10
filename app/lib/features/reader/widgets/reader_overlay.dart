import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Cores dos controles flutuantes do leitor.
class ReaderOverlayStyle {
  const ReaderOverlayStyle({required this.background, required this.foreground});

  final Color background;
  final Color foreground;

  static const dark = ReaderOverlayStyle(background: Color(0xE6202024), foreground: Colors.white);
}

/// Leitor em tela cheia: o conteúdo ocupa a tela toda e os controles flutuam
/// por cima dele. No topo fica só voltar + título; os atalhos ficam numa
/// "ilha" arredondada embaixo. [visible] mostra/esconde os controles.
class ReaderOverlay extends StatefulWidget {
  const ReaderOverlay({
    super.key,
    required this.visible,
    required this.title,
    required this.child,
    this.progress,
    this.actions = const [],
    this.style = ReaderOverlayStyle.dark,
    this.backgroundColor,
  });

  final bool visible;
  final String title;

  /// Conteúdo do livro, em tela cheia, por baixo dos controles.
  final Widget child;

  /// Linha de progresso da ilha (normalmente [ReaderProgressRow]).
  final Widget? progress;

  /// Atalhos da ilha (botões de ícone).
  final List<Widget> actions;
  final ReaderOverlayStyle style;
  final Color? backgroundColor;

  @override
  State<ReaderOverlay> createState() => _ReaderOverlayState();
}

class _ReaderOverlayState extends State<ReaderOverlay> {
  static const _duration = Duration(milliseconds: 200);

  @override
  void initState() {
    super.initState();
    _applySystemUi();
  }

  @override
  void didUpdateWidget(ReaderOverlay old) {
    super.didUpdateWidget(old);
    if (old.visible != widget.visible) _applySystemUi();
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Com os controles escondidos, esconde também as barras do sistema.
  void _applySystemUi() {
    SystemChrome.setEnabledSystemUIMode(widget.visible ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final hasIsland = widget.progress != null || widget.actions.isNotEmpty;
    return Scaffold(
      backgroundColor: widget.backgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _Slide(
              visible: widget.visible,
              hiddenOffset: const Offset(0, -1.5),
              duration: _duration,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: _TopBar(title: widget.title, style: style),
                ),
              ),
            ),
          ),
          if (hasIsland)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _Slide(
                visible: widget.visible,
                hiddenOffset: const Offset(0, 1.5),
                duration: _duration,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: _Island(style: style, progress: widget.progress, actions: widget.actions),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({required this.visible, required this.hiddenOffset, required this.duration, required this.child});

  final bool visible;
  final Offset hiddenOffset;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : hiddenOffset,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(opacity: visible ? 1 : 0, duration: duration, child: child),
      ),
    );
  }
}

Widget _themed(ReaderOverlayStyle style, Widget child) => IconTheme.merge(
  data: IconThemeData(color: style.foreground),
  child: DefaultTextStyle.merge(
    style: TextStyle(color: style.foreground),
    child: child,
  ),
);

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.style});

  final String title;
  final ReaderOverlayStyle style;

  @override
  Widget build(BuildContext context) {
    return _themed(
      style,
      Row(
        children: [
          Material(
            color: style.background,
            shape: const CircleBorder(),
            elevation: 3,
            child: IconButton(
              tooltip: 'Voltar',
              color: style.foreground,
              icon: const BackButtonIcon(),
              onPressed: () => Navigator.maybePop(context),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Material(
              color: style.background,
              shape: const StadiumBorder(),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(color: style.foreground),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Island extends StatelessWidget {
  const _Island({required this.style, required this.progress, required this.actions});

  final ReaderOverlayStyle style;
  final Widget? progress;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: style.background,
      elevation: 6,
      shadowColor: Colors.black54,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(
          iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(
              foregroundColor: style.foreground,
              disabledForegroundColor: style.foreground.withValues(alpha: 0.35),
            ),
          ),
          popupMenuTheme: theme.popupMenuTheme.copyWith(iconColor: style.foreground),
        ),
        child: _themed(
          style,
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?progress,
                if (actions.isNotEmpty) Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: actions),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Linha "anterior · slider · posição · próxima" da ilha.
class ReaderProgressRow extends StatelessWidget {
  const ReaderProgressRow({
    super.key,
    required this.value,
    required this.count,
    required this.label,
    this.onChanged,
    this.onChangeEnd,
    this.onPrevious,
    this.onNext,
    this.previousTooltip = 'Anterior',
    this.nextTooltip = 'Próxima',
    this.divisions = true,
    this.rightToLeft = false,
  });

  /// Posição atual, de 0 a [count] - 1.
  final int value;
  final int count;
  final String label;
  final ValueChanged<int>? onChanged;
  final ValueChanged<int>? onChangeEnd;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final String previousTooltip;
  final String nextTooltip;
  final bool divisions;
  final bool rightToLeft;

  @override
  Widget build(BuildContext context) {
    final fg = DefaultTextStyle.of(context).style.color ?? Colors.white;
    final slider = count > 1
        ? SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: fg,
              thumbColor: fg,
              inactiveTrackColor: fg.withValues(alpha: 0.25),
              trackHeight: 3,
              overlayShape: SliderComponentShape.noOverlay,
              tickMarkShape: SliderTickMarkShape.noTickMark,
            ),
            child: Directionality(
              textDirection: rightToLeft ? TextDirection.rtl : TextDirection.ltr,
              child: Slider(
                value: value.clamp(0, count - 1).toDouble(),
                max: (count - 1).toDouble(),
                divisions: divisions ? count - 1 : null,
                label: label,
                onChanged: onChanged == null ? null : (v) => onChanged!(v.round()),
                onChangeEnd: onChangeEnd == null ? null : (v) => onChangeEnd!(v.round()),
              ),
            ),
          )
        : const SizedBox.shrink();
    final previous = onPrevious == null && onNext == null
        ? null
        : IconButton(
            tooltip: previousTooltip,
            onPressed: onPrevious,
            icon: Icon(rightToLeft ? Icons.chevron_right : Icons.chevron_left),
          );
    final next = onPrevious == null && onNext == null
        ? null
        : IconButton(
            tooltip: nextTooltip,
            onPressed: onNext,
            icon: Icon(rightToLeft ? Icons.chevron_left : Icons.chevron_right),
          );
    return Row(
      children: [
        if (rightToLeft) ?next else ?previous,
        if (previous == null) const SizedBox(width: 12),
        Expanded(
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: slider),
        ),
        Text('${value + 1}/$count', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        if (previous == null) const SizedBox(width: 12),
        if (rightToLeft) ?previous else ?next,
      ],
    );
  }
}
