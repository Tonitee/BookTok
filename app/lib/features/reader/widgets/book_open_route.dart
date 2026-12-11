import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Abre o leitor como um livro: a capa sai de onde estava ([from], em
/// coordenadas globais), cresce até ocupar a tela e se abre girando pela
/// lombada, revelando a página por baixo. Ao fechar, faz o caminho inverso.
class BookOpenRoute<T> extends PageRoute<T> {
  BookOpenRoute({required this.builder, required this.cover, this.from, super.settings});

  final WidgetBuilder builder;

  /// A capa que voa e abre (normalmente o mesmo [BookCover] da tela de origem).
  final Widget cover;

  /// Onde a capa estava na tela. Sem ele, a capa nasce pequena no centro.
  final Rect? from;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 620);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 460);

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = Offset.zero & constraints.biggest;
        final origin = _localOrigin(context, screen);
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, page) {
            final t = animation.value;
            if (t >= 1) return page!;
            return BookOpenTransition(progress: t, from: origin, to: screen, cover: cover, page: page!);
          },
        );
      },
    );
  }

  /// [from] convertido para as coordenadas da rota (normalmente iguais às globais).
  Rect _localOrigin(BuildContext context, Rect screen) {
    final box = context.findRenderObject() as RenderBox?;
    final global = from;
    if (global == null || box == null || !box.hasSize) {
      final w = screen.width * 0.4;
      return Rect.fromCenter(center: screen.center, width: w, height: w * 1.5);
    }
    final topLeft = box.globalToLocal(global.topLeft);
    return topLeft & global.size;
  }
}

/// Um quadro da animação de abrir o livro, em [progress] de 0 (capa no lugar
/// de origem) a 1 (leitor em tela cheia).
class BookOpenTransition extends StatelessWidget {
  const BookOpenTransition({
    super.key,
    required this.progress,
    required this.from,
    required this.to,
    required this.cover,
    required this.page,
  });

  final double progress;
  final Rect from;
  final Rect to;
  final Widget cover;
  final Widget page;

  /// A capa cresce até a tela nos primeiros 60% do tempo...
  static const _grow = Interval(0, 0.6, curve: Curves.easeOutCubic);

  /// ...e começa a abrir um pouco antes de terminar de crescer, para não ter pausa.
  static const _open = Interval(0.38, 1, curve: Curves.easeInOutCubic);

  @override
  Widget build(BuildContext context) {
    final grow = _grow.transform(progress);
    final open = _open.transform(progress);
    final rect = Rect.lerp(from, to, grow)!;
    final radius = BorderRadius.circular(6 * (1 - grow));
    // Passa um pouco de 90° para a capa sumir de vez atrás da lombada.
    final angle = open * math.pi * 0.62;
    // Sombra da capa: maior enquanto "levanta" da tela e some ao abrir.
    final lift = math.sin(grow * math.pi).clamp(0.0, 1.0);

    return Stack(
      children: [
        // O fundo escurece de leve enquanto o livro vem para a frente.
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.35 * grow)),
          ),
        ),
        // A página, recortada no tamanho atual do livro, por baixo da capa.
        Positioned.fromRect(
          rect: rect,
          child: ClipRRect(
            borderRadius: radius,
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: to.width,
              maxWidth: to.width,
              minHeight: to.height,
              maxHeight: to.height,
              child: Transform.translate(offset: Offset(to.left - rect.left, to.top - rect.top), child: page),
            ),
          ),
        ),
        // Sombra da lombada sobre a página enquanto a capa abre.
        if (open > 0 && open < 1)
          Positioned.fromRect(
            rect: rect,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.28 * (1 - open)),
                      Colors.transparent,
                    ],
                    stops: const [0, 0.35],
                  ),
                ),
              ),
            ),
          ),
        // A capa, girando pela lombada (borda esquerda).
        if (angle < math.pi / 2)
          Positioned.fromRect(
            rect: rect,
            child: IgnorePointer(
              child: Transform(
                alignment: Alignment.centerLeft,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 1 / to.width.clamp(1, double.infinity))
                  ..rotateY(-angle),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35 * lift),
                        blurRadius: 30 * lift,
                        offset: Offset(0, 16 * lift),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        cover,
                        // Escurece a capa conforme ela vira (luz rasante).
                        ColoredBox(color: Colors.black.withValues(alpha: 0.45 * open)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
