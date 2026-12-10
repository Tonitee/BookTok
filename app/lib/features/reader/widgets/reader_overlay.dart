import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Cores dos controles flutuantes do leitor.
class ReaderOverlayStyle {
  const ReaderOverlayStyle({required this.background, required this.foreground});

  final Color background;
  final Color foreground;

  static const dark = ReaderOverlayStyle(background: Color(0x8C18181C), foreground: Colors.white);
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

  /// Linha de progresso da ilha (normalmente [ReaderPageLine]).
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

/// Superfície de vidro fosco: desfoca o livro por trás e deixa um véu da cor do tema.
class _Frosted extends StatelessWidget {
  const _Frosted({required this.style, required this.child, this.circle = false});

  final ReaderOverlayStyle style;
  final Widget child;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final border = Border.all(color: style.foreground.withValues(alpha: 0.12), width: 0.8);
    final decoration = circle
        ? BoxDecoration(color: style.background, shape: BoxShape.circle, border: border)
        : BoxDecoration(color: style.background, borderRadius: BorderRadius.circular(999), border: border);
    final content = BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
      child: DecoratedBox(
        decoration: decoration,
        child: Material(type: MaterialType.transparency, child: _themed(style, child)),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(999),
        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 16, offset: Offset(0, 4))],
      ),
      child: circle ? ClipOval(child: content) : ClipRRect(borderRadius: BorderRadius.circular(999), child: content),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.style});

  final String title;
  final ReaderOverlayStyle style;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Frosted(
          style: style,
          circle: true,
          child: IconButton(
            tooltip: 'Voltar',
            color: style.foreground,
            icon: const BackButtonIcon(),
            onPressed: () => Navigator.maybePop(context),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: _Frosted(
            style: style,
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
    );
  }
}

/// A ilha: uma única linha de vidro fosco com a linha de página e os atalhos.
class _Island extends StatelessWidget {
  const _Island({required this.style, required this.progress, required this.actions});

  final ReaderOverlayStyle style;
  final Widget? progress;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Frosted(
      style: style,
      child: Theme(
        data: theme.copyWith(
          iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(
              foregroundColor: style.foreground,
              disabledForegroundColor: style.foreground.withValues(alpha: 0.35),
              visualDensity: VisualDensity.compact,
            ),
          ),
          popupMenuTheme: theme.popupMenuTheme.copyWith(iconColor: style.foreground),
        ),
        child: SizedBox(
          height: 52,
          child: Padding(
            padding: EdgeInsets.only(left: progress == null ? 8 : 20, right: 6),
            child: Row(
              children: [
                if (progress != null) Expanded(child: progress!) else const Spacer(),
                if (progress != null && actions.isNotEmpty) const SizedBox(width: 4),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Linha fina que mostra onde você está e troca de página: toque ou arraste.
/// Enquanto arrasta, a posição mostrada é a prévia; [onSeek] vem ao soltar.
class ReaderPageLine extends StatefulWidget {
  const ReaderPageLine({
    super.key,
    required this.value,
    required this.count,
    this.onSeek,
    this.rightToLeft = false,
    this.semanticLabel = 'Página',
  });

  /// Posição atual, de 0 a [count] - 1.
  final int value;
  final int count;
  final ValueChanged<int>? onSeek;
  final bool rightToLeft;
  final String semanticLabel;

  @override
  State<ReaderPageLine> createState() => _ReaderPageLineState();
}

class _ReaderPageLineState extends State<ReaderPageLine> {
  int? _preview;

  int get _shown => (_preview ?? widget.value).clamp(0, widget.count - 1);

  int _at(double dx, double width) {
    var f = (dx / width).clamp(0.0, 1.0);
    if (widget.rightToLeft) f = 1 - f;
    return (f * (widget.count - 1)).round();
  }

  void _drag(double dx, double width) {
    final v = _at(dx, width);
    if (v != _preview) setState(() => _preview = v);
  }

  void _commit() {
    final v = _preview;
    setState(() => _preview = null);
    if (v != null && v != widget.value) widget.onSeek?.call(v);
  }

  @override
  Widget build(BuildContext context) {
    final fg = DefaultTextStyle.of(context).style.color ?? Colors.white;
    final count = widget.count;
    final enabled = widget.onSeek != null && count > 1;
    final fraction = count > 1 ? _shown / (count - 1) : 1.0;
    final dragging = _preview != null;

    final line = LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final thumbX = (widget.rightToLeft ? 1 - fraction : fraction) * w;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (d) => _drag(d.localPosition.dx, w) : null,
          onTapUp: enabled ? (_) => _commit() : null,
          onTapCancel: enabled ? () => setState(() => _preview = null) : null,
          onHorizontalDragStart: enabled ? (d) => _drag(d.localPosition.dx, w) : null,
          onHorizontalDragUpdate: enabled ? (d) => _drag(d.localPosition.dx, w) : null,
          onHorizontalDragEnd: enabled ? (_) => _commit() : null,
          child: SizedBox(
            height: 44,
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 3,
                  decoration: BoxDecoration(color: fg.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(2)),
                ),
                Positioned(
                  left: widget.rightToLeft ? thumbX : 0,
                  right: widget.rightToLeft ? 0 : w - thumbX,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 120),
                  left: thumbX - (dragging ? 7 : 4),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: dragging ? 14 : 8,
                    height: dragging ? 14 : 8,
                    decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: '${_shown + 1} de $count',
      increasedValue: '${(_shown + 2).clamp(1, count)} de $count',
      decreasedValue: '${_shown.clamp(1, count)} de $count',
      onIncrease: enabled && widget.value < count - 1 ? () => widget.onSeek!(widget.value + 1) : null,
      onDecrease: enabled && widget.value > 0 ? () => widget.onSeek!(widget.value - 1) : null,
      child: Row(
        children: [
          Expanded(child: count > 1 ? line : const SizedBox.shrink()),
          const SizedBox(width: 12),
          ExcludeSemantics(
            child: Text(
              '${_shown + 1}/$count',
              style: TextStyle(
                fontSize: 13,
                fontWeight: dragging ? FontWeight.w600 : FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
