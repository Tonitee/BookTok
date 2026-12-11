import 'package:material_ui/material_ui.dart';

import 'guided_math.dart';
import 'guided_steps.dart';
import 'text_popup.dart';

/// Camada da leitura guiada por cima da página: mostra a passagem de [from]
/// para [to] em [progress] (0 a 1). `null` é a página limpa.
///
/// No estilo "Texto em destaque" o trecho anterior volta para o lugar enquanto
/// o próximo cresce do seu lugar; nos estilos com zoom a página é enquadrada
/// num ponto entre os dois enquadramentos. A página por trás não escurece.
class GuidedOverlay extends StatelessWidget {
  const GuidedOverlay({
    super.key,
    required this.image,
    required this.aspectRatio,
    required this.from,
    required this.to,
    required this.progress,
  });

  final ImageProvider image;

  /// Largura/altura da página.
  final double aspectRatio;
  final GuidedStep? from;
  final GuidedStep? to;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final t = progress.clamp(0.0, 1.0);
        Matrix4 matrixOf(GuidedStep? step) =>
            step == null ? Matrix4.identity() : matrixForRect(step.view, size, aspectRatio);
        final begin = matrixOf(from), end = matrixOf(to);
        final zoomed = !begin.isIdentity() || !end.isIdentity();

        Widget popup(GuidedStep? step, double t) => step?.popup == null
            ? const SizedBox.shrink()
            : TextPopup(
                key: ValueKey(step!.popup!.toJson().join(',')),
                image: image,
                viewport: size,
                aspectRatio: aspectRatio,
                region: step.popup!,
                padding: padding,
                progress: t,
              );

        return IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (zoomed)
                ColoredBox(
                  color: Colors.black,
                  child: Transform(
                    transform: Matrix4Tween(begin: begin, end: end).transform(t),
                    child: SizedBox.expand(
                      child: Image(
                        image: image,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                ),
              popup(from, 1 - t),
              popup(to, t),
            ],
          ),
        );
      },
    );
  }
}
