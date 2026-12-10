import 'dart:typed_data';

import 'package:booktok/features/reader/comic/guided/guided_math.dart';
import 'package:booktok/features/reader/comic/guided/guided_steps.dart';
import 'package:booktok/features/reader/comic/guided/page_layout.dart';
import 'package:booktok/features/reader/comic/guided/panel_detector.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Página sintética: fundo branco, quadros com borda preta e interior cinza,
/// balões brancos ovais com "texto" preto.
img.Image page({
  required List<(int, int, int, int)> panels,
  List<(int, int, int, int)> balloons = const [],
  int width = 600,
  int height = 900,
  int background = 255,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(background, background, background));
  for (final (x1, y1, x2, y2) in panels) {
    img.fillRect(image, x1: x1, y1: y1, x2: x2, y2: y2, color: img.ColorRgb8(150, 150, 150));
    img.drawRect(image, x1: x1, y1: y1, x2: x2, y2: y2, color: img.ColorRgb8(0, 0, 0), thickness: 3);
  }
  for (final (cx, cy, rx, ry) in balloons) {
    img.fillCircle(image, x: cx, y: cy, radius: ry, color: img.ColorRgb8(255, 255, 255));
    if (rx > ry) {
      img.fillCircle(image, x: cx - (rx - ry), y: cy, radius: ry, color: img.ColorRgb8(255, 255, 255));
      img.fillCircle(image, x: cx + (rx - ry), y: cy, radius: ry, color: img.ColorRgb8(255, 255, 255));
    }
    // Três "linhas de texto".
    for (var i = -1; i <= 1; i++) {
      img.fillRect(image,
          x1: cx - rx ~/ 2, y1: cy + i * 10 - 2, x2: cx + rx ~/ 2, y2: cy + i * 10 + 2, color: img.ColorRgb8(0, 0, 0));
    }
  }
  return image;
}

LumaGrid gridOf(img.Image image) {
  final data = Uint8List(image.width * image.height);
  var i = 0;
  for (final p in image) {
    data[i++] = img.getLuminanceRgb(p.r, p.g, p.b).round();
  }
  return LumaGrid(image.width, image.height, data);
}

void main() {
  const detector = PanelDetector();

  // Grade 2x3: duas colunas, três linhas.
  final grid2x3 = [
    for (var row = 0; row < 3; row++)
      for (var col = 0; col < 2; col++) (20 + col * 290, 20 + row * 290, 290 + col * 290, 290 + row * 290),
  ];

  test('acha os quadros de uma grade na ordem de leitura ocidental', () {
    final layout = detector.analyze(gridOf(page(panels: grid2x3)));
    expect(layout.panels, hasLength(6));
    final centers = layout.panels.map((p) => (p.rect.centerX > 0.5 ? 'D' : 'E', (p.rect.centerY * 3).floor())).toList();
    expect(centers, [('E', 0), ('D', 0), ('E', 1), ('D', 1), ('E', 2), ('D', 2)]);
    expect(layout.panels.first.rect.left, closeTo(20 / 600, 0.01));
    expect(layout.panels.first.rect.right, closeTo(291 / 600, 0.01));
  });

  test('mangá lê da direita para a esquerda', () {
    final layout = detector.analyze(gridOf(page(panels: grid2x3)), rightToLeft: true);
    final sides = layout.panels.take(2).map((p) => p.rect.centerX > 0.5 ? 'D' : 'E').toList();
    expect(sides, ['D', 'E']);
  });

  test('linhas com quantidades diferentes de quadros', () {
    final layout = detector.analyze(gridOf(page(panels: [
      (20, 20, 580, 300), // quadro largo no topo
      (20, 320, 200, 600), (220, 320, 380, 600), (400, 320, 580, 600),
      (20, 620, 580, 880),
    ])));
    expect(layout.panels, hasLength(5));
    expect(layout.panels[1].rect.right, lessThan(layout.panels[2].rect.left));
    expect(layout.panels.last.rect.top, greaterThan(0.6));
  });

  test('página escura (fundo preto) também funciona', () {
    final layout = detector.analyze(gridOf(page(panels: grid2x3, background: 0)));
    expect(layout.panels, hasLength(6));
  });

  test('splash de página inteira não vira quadro', () {
    final layout = detector.analyze(gridOf(page(panels: [(0, 0, 599, 899)])));
    expect(layout.panels, isEmpty);
  });

  test('acha balões com texto dentro do quadro, na ordem', () {
    final layout = detector.analyze(gridOf(page(
      panels: [(20, 20, 580, 440), (20, 460, 580, 880)],
      balloons: [(400, 150, 70, 45), (150, 90, 70, 45), (300, 650, 80, 50)],
    )));
    expect(layout.panels, hasLength(2));
    final first = layout.panels[0].balloons;
    expect(first, hasLength(2));
    // O balão de cima à esquerda vem primeiro.
    expect(first[0].centerX, lessThan(first[1].centerX));
    expect(first[0].centerY, closeTo(90 / 900, 0.03));
    expect(layout.panels[1].balloons, hasLength(1));
  });

  test('quadro sem balões não inventa balão', () {
    final layout = detector.analyze(gridOf(page(panels: grid2x3)));
    expect(layout.panels.every((p) => p.balloons.isEmpty), isTrue);
  });

  test('decodifica PNG e serializa o resultado', () {
    final bytes = img.encodePng(page(panels: grid2x3, width: 1200, height: 1800));
    final layout = detector.analyzeImageBytes(bytes);
    expect(layout.panels, hasLength(6));
    expect(layout.aspectRatio, closeTo(1200 / 1800, 0.001));
    final copy = PageLayout.fromJson(layout.toJson());
    expect(copy.panels.first.rect.left, layout.panels.first.rect.left);
  });

  test('passos: página, quadros e balões pequenos', () {
    const layout = PageLayout(aspectRatio: 0.66, panels: [
      Panel(NRect(0, 0, 1, 0.5), [NRect(0.1, 0.1, 0.3, 0.15)]),
      Panel(NRect(0, 0.5, 1, 1)),
    ]);
    expect(guidedSteps(layout, GuidedMode.panels), hasLength(3));
    final steps = guidedSteps(layout, GuidedMode.panelsAndBalloons);
    expect(steps, hasLength(4));
    expect(steps[0].area, 1);
    expect(steps[2].centerX, closeTo(0.2, 0.001));
  });

  test('matriz centraliza o quadro na tela', () {
    const viewport = Size(400, 800);
    // Página 1:2 ocupa toda a tela; quadro no canto superior esquerdo (200x200 px).
    final m = matrixForRect(const NRect(0, 0, 0.5, 0.25), viewport, 0.5);
    final topLeft = MatrixUtils.transformPoint(m, Offset.zero);
    final bottomRight = MatrixUtils.transformPoint(m, const Offset(200, 200));
    expect(bottomRight.dx - topLeft.dx, closeTo(400 * 0.96, 0.5));
    expect((topLeft.dx + bottomRight.dx) / 2, closeTo(200, 0.5));
    expect((topLeft.dy + bottomRight.dy) / 2, closeTo(400, 0.5));
    expect(matrixForRect(NRect.full, viewport, 0.5), Matrix4.identity());
  });
}
