import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../domain/book_format.dart';
import '../domain/library_item.dart';
import 'library_item_card.dart' show CoverImage;

/// Capa com cara de objeto físico: lombada vincada, brilho de papel, bloco de
/// páginas aparecendo na lateral e sombra no "chão".
///
/// Livros ganham lombada marcada, cantos de capa dura e páginas grossas; quadrinhos
/// são finos (grampeados): vinco discreto, cantos retos e só uma lasca de páginas.
class BookCover extends StatelessWidget {
  const BookCover({super.key, required this.item, required this.cover});

  final LibraryItem item;
  final File? cover;

  @override
  Widget build(BuildContext context) {
    final comic = item.kind == ContentKind.comic;
    final pagesWidth = comic ? 2.0 : 4.0;
    final radius = comic
        ? BorderRadius.circular(2)
        : const BorderRadius.only(
            topLeft: Radius.circular(2),
            bottomLeft: Radius.circular(2),
            topRight: Radius.circular(5),
            bottomRight: Radius.circular(5),
          );

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        // Sombra projetada (larga e suave) + sombra de contato (curta e escura).
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: const [
                BoxShadow(color: Color(0x33000000), blurRadius: 18, spreadRadius: -2, offset: Offset(4, 10)),
                BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(1, 2)),
              ],
            ),
          ),
        ),
        // Bloco de páginas aparecendo à direita, um pouco recuado em cima e embaixo.
        Positioned(
          top: comic ? 1 : 3,
          bottom: comic ? 1 : 3,
          right: 0,
          width: 24,
          child: _PageEdges(radius: radius.topRight),
        ),
        Positioned.fill(
          right: pagesWidth,
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(item: item, cover: cover),
                IgnorePointer(child: _CoverLighting(comic: comic)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Luz e relevo sobre a arte: vinco da lombada, brilho diagonal e borda fina.
class _CoverLighting extends StatelessWidget {
  const _CoverLighting({required this.comic});

  final bool comic;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Lombada: sombra na dobra, um fio de luz e a sombra que some na capa.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: comic
                  ? const [Color(0x33000000), Color(0x14FFFFFF), Color(0x14000000), Color(0x00000000)]
                  : const [
                      Color(0x59000000),
                      Color(0x26FFFFFF),
                      Color(0x40000000),
                      Color(0x14FFFFFF),
                      Color(0x00000000),
                    ],
              stops: comic ? const [0, 0.015, 0.035, 0.07] : const [0, 0.025, 0.05, 0.075, 0.13],
            ),
          ),
        ),
        // Brilho de papel/plastificado vindo do canto superior esquerdo...
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: comic ? 0.16 : 0.10),
                Colors.white.withValues(alpha: 0),
                Colors.white.withValues(alpha: 0),
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
        ),
        // Borda escura bem fina para a capa não "vazar" em fundos claros.
        DecoratedBox(
          decoration: BoxDecoration(border: Border.all(color: const Color(0x1F000000), width: 0.6)),
        ),
      ],
    );
  }
}

/// Folhas vistas de lado: listras finas cor de papel.
class _PageEdges extends StatelessWidget {
  const _PageEdges({required this.radius});

  final Radius radius;

  @override
  Widget build(BuildContext context) {
    const paper = Color(0xFFF4EFE4);
    const line = Color(0xFFD9D1C1);
    final colors = <Color>[];
    final stops = <double>[];
    // Listras nos últimos ~5px (o resto fica atrás da capa).
    for (var i = 0; i < 6; i++) {
      final at = 0.78 + i * 0.037;
      colors.addAll([paper, paper, line, line]);
      stops.addAll([at, at + 0.025, at + 0.025, at + 0.037]);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.horizontal(right: radius),
        gradient: LinearGradient(colors: [paper, ...colors], stops: [0, ...stops.map((s) => s.clamp(0, 1).toDouble())]),
        border: Border.all(color: const Color(0x26000000), width: 0.5),
      ),
    );
  }
}

/// Barra de progresso fina, em pílula, flutuando logo abaixo da capa.
class FloatingProgressBar extends StatelessWidget {
  const FloatingProgressBar({super.key, required this.value});

  /// 0 a 1.
  final double value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Progresso',
      value: '${(value * 100).round()}%',
      child: Container(
        height: 5,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 6, offset: Offset(0, 2))],
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0, 1).toDouble(),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(999)),
          ),
        ),
      ),
    );
  }
}
