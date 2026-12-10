import 'dart:math' as math;

/// Retângulo normalizado (0 a 1) em relação à página.
class NRect {
  const NRect(this.left, this.top, this.right, this.bottom);

  final double left;
  final double top;
  final double right;
  final double bottom;

  static const full = NRect(0, 0, 1, 1);

  double get width => right - left;
  double get height => bottom - top;
  double get area => width * height;
  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;

  /// Aumenta o retângulo em [fraction] do seu tamanho, sem sair da página.
  NRect inflate(double fraction) {
    final dx = width * fraction / 2;
    final dy = height * fraction / 2;
    return NRect(
      math.max(0, left - dx),
      math.max(0, top - dy),
      math.min(1, right + dx),
      math.min(1, bottom + dy),
    );
  }

  List<double> toJson() => [left, top, right, bottom];

  static NRect fromJson(List<dynamic> v) =>
      NRect((v[0] as num).toDouble(), (v[1] as num).toDouble(), (v[2] as num).toDouble(), (v[3] as num).toDouble());

  @override
  String toString() =>
      'NRect(${left.toStringAsFixed(2)}, ${top.toStringAsFixed(2)}, ${right.toStringAsFixed(2)}, ${bottom.toStringAsFixed(2)})';
}

class Panel {
  const Panel(this.rect, [this.balloons = const []]);
  final NRect rect;

  /// Balões dentro do quadro, já na ordem de leitura.
  final List<NRect> balloons;
}

/// Quadros e balões detectados numa página, na ordem de leitura.
class PageLayout {
  const PageLayout({required this.aspectRatio, required this.panels});

  /// Largura / altura da imagem original.
  final double aspectRatio;
  final List<Panel> panels;

  static const empty = PageLayout(aspectRatio: 1, panels: []);

  Map<String, Object?> toJson() => {
        'aspect': aspectRatio,
        'panels': [
          for (final p in panels) {'rect': p.rect.toJson(), 'balloons': [for (final b in p.balloons) b.toJson()]},
        ],
      };

  static PageLayout fromJson(Map<String, Object?> json) => PageLayout(
        aspectRatio: (json['aspect'] as num).toDouble(),
        panels: [
          for (final p in (json['panels'] as List).cast<Map<String, Object?>>())
            Panel(
              NRect.fromJson(p['rect'] as List),
              [for (final b in (p['balloons'] as List)) NRect.fromJson(b as List)],
            ),
        ],
      );
}
