import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/ui/cover_anchor.dart';
import 'page_curl.dart';

/// Abre o leitor como um livro: a capa sai de onde estava ([from], em
/// coordenadas globais), cresce até ocupar a tela e se abre girando pela
/// lombada, revelando a página por baixo. Ao fechar, faz o caminho inverso.
///
/// Com [itemId], a capa é procurada na tela a cada quadro ([CoverAnchor]): ela
/// sai e volta exatamente para onde a capa do item está agora, e a capa de
/// origem fica escondida enquanto o livro está aberto.
class BookOpenRoute<T> extends PageRoute<T> {
  BookOpenRoute({required this.builder, required this.cover, this.from, this.itemId, super.settings})
      : _tracker = itemId == null ? null : CoverTracker(itemId, from: from);

  final WidgetBuilder builder;

  /// A capa que voa e abre (normalmente o mesmo [BookCover] da tela de origem).
  final Widget cover;

  /// Onde a capa estava na tela. Sem ele, a capa nasce pequena no centro.
  final Rect? from;

  /// O item do livro, para achar a capa dele na tela.
  final String? itemId;

  final CoverTracker? _tracker;

  /// Foto da capa em tela cheia, tirada quando ela começa a abrir e reusada
  /// para fechar.
  final _snapshot = CoverSnapshot();

  @override
  TickerFuture didPush() {
    final id = itemId;
    if (id != null) {
      CoverAnchors.takeOff(id);
      animation!.addStatusListener(_landWhenClosed);
    }
    return super.didPush();
  }

  void _landWhenClosed(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) CoverAnchors.land(itemId!);
  }

  /// Garante que o livro fechado some de vez.
  ///
  /// Se a animação de fechar parar antes do fim (no Android isso aconteceu:
  /// a rota ficava viva com o livro em 0%), a capa ficava desenhada reta por
  /// cima do carrossel, seguindo a capa de verdade (que continuava escondida).
  /// Passado o tempo de fechar com folga, leva a animação ao fim à força, o
  /// que tira a rota da tela e devolve a capa original.
  Timer? _closeWatchdog;

  @override
  bool didPop(T? result) {
    final popped = super.didPop(result);
    _closeWatchdog?.cancel();
    _closeWatchdog = Timer(reverseTransitionDuration + const Duration(milliseconds: 400), () {
      final c = controller;
      if (c == null || c.isDismissed || isActive) return;
      c.value = c.lowerBound;
    });
    return popped;
  }

  @override
  void dispose() {
    _closeWatchdog?.cancel();
    if (itemId != null) CoverAnchors.land(itemId!);
    _snapshot.dispose();
    super.dispose();
  }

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
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, page) {
            final t = animation.value;
            if (t >= 1) return page!;
            // Já fechado (saiu da pilha e chegou ao começo): não desenha mais nada.
            if (!isActive && t <= 0) return const SizedBox.shrink();
            // Procura a capa a cada quadro: ela pode ter mudado de lugar.
            final tracked = _tracker?.current();
            final origin = _localOrigin(context, screen, tracked ?? (_tracker == null ? from : null));
            return BookOpenTransition(
              progress: t,
              from: origin,
              // Sem a capa à mostra (rolou para fora, foi removida), o livro some encolhendo.
              fade: _tracker != null && tracked == null,
              to: screen,
              cover: cover,
              page: page!,
              snapshot: _snapshot,
            );
          },
        );
      },
    );
  }

  /// [from] convertido para as coordenadas da rota (normalmente iguais às globais).
  Rect _localOrigin(BuildContext context, Rect screen, Rect? global) {
    final box = context.findRenderObject() as RenderBox?;
    if (global == null || box == null || !box.hasSize) {
      final w = screen.width * 0.4;
      return Rect.fromCenter(center: screen.center, width: w, height: w * 1.5);
    }
    final topLeft = box.globalToLocal(global.topLeft);
    return topLeft & global.size;
  }
}

/// Guarda a foto da capa usada na curva.
class CoverSnapshot {
  ui.Image? image;

  void dispose() {
    image?.dispose();
    image = null;
  }
}

/// Um quadro da animação de abrir o livro, em [progress] de 0 (capa no lugar
/// de origem) a 1 (leitor em tela cheia).
///
/// A capa é macia: ao abrir, ela se enrola como uma onda fechada (a mesma
/// curva da virada de página) da borda de fora até a lombada.
class BookOpenTransition extends StatefulWidget {
  const BookOpenTransition({
    super.key,
    required this.progress,
    required this.from,
    required this.to,
    required this.cover,
    required this.page,
    required this.snapshot,
    this.fade = false,
  });

  final double progress;
  final Rect from;
  final Rect to;
  final Widget cover;
  final Widget page;
  final CoverSnapshot snapshot;

  /// Some aos poucos enquanto encolhe (não há para onde voltar).
  final bool fade;

  /// A capa cresce até a tela...
  static const grow = Interval(0, 0.5, curve: Curves.easeOutCubic);

  /// ...e começa a se enrolar um pouco antes de terminar de crescer, para não ter pausa.
  static const open = Interval(0.42, 1, curve: Curves.easeInOutSine);

  @override
  State<BookOpenTransition> createState() => _BookOpenTransitionState();
}

class _BookOpenTransitionState extends State<BookOpenTransition> {
  final _coverKey = GlobalKey();

  /// Tira a foto da capa (já desenhada no quadro anterior) para começar a curva.
  ui.Image? _image() {
    final cached = widget.snapshot.image;
    if (cached != null) return cached;
    final box = _coverKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null || !box.hasSize || box.debugNeedsPaint) return null;
    try {
      return widget.snapshot.image = box.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.from;
    final to = widget.to;
    final grow = BookOpenTransition.grow.transform(widget.progress);
    final open = BookOpenTransition.open.transform(widget.progress);
    final rect = Rect.lerp(from, to, grow)!;
    final radius = BorderRadius.circular(6 * (1 - grow));
    // Sombra da capa: maior enquanto "levanta" da tela.
    final lift = math.sin(grow * math.pi).clamp(0.0, 1.0);
    final image = open > 0 ? _image() : null;

    final book = Stack(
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
              child: Transform.translate(offset: Offset(to.left - rect.left, to.top - rect.top), child: widget.page),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: rect,
          child: IgnorePointer(
            child: image == null
                // Antes de abrir: a capa de verdade, com sombra.
                ? DecoratedBox(
                    key: const ValueKey('flat-cover'),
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
                    child: RepaintBoundary(
                      key: _coverKey,
                      child: ClipRRect(borderRadius: radius, child: widget.cover),
                    ),
                  )
                // Abrindo: a foto da capa se enrolando da borda de fora até a lombada.
                : CustomPaint(
                    key: const ValueKey('curling-cover'),
                    size: rect.size,
                    painter: _curlPainter(image, rect.size, open),
                  ),
          ),
        ),
      ],
    );
    return widget.fade ? Opacity(opacity: grow.clamp(0.0, 1.0), child: book) : book;
  }

  CurlPainter _curlPainter(ui.Image image, Size size, double open) {
    final w = size.width;
    final h = size.height;
    // O "dedo" puxa a borda de fora (um pouco abaixo do meio) até passar da lombada.
    final far = -(w + math.pi * w * 0.11 + 24);
    final grab = Offset(w, h * 0.72);
    final finger = Offset(w + (far - w) * open, h * 0.72 - h * 0.06 * math.sin(open * math.pi));
    return CurlPainter(
      turning: image,
      base: null,
      // A foto pode ter sido tirada um pouco antes de a capa chegar ao tamanho final.
      pixelRatio: image.width / w,
      grab: grab,
      finger: finger,
      mirror: false,
      paperColor: const Color(0xFFF3EBDD),
    );
  }
}
