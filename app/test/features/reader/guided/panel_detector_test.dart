import 'dart:io';

import 'package:booktok/features/reader/comic/guided/guided_math.dart';
import 'package:booktok/features/reader/comic/guided/guided_steps.dart';
import 'package:booktok/features/reader/comic/guided/page_layout.dart';
import 'package:booktok/features/reader/comic/guided/ocr_text_finder.dart';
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

LumaGrid gridOf(img.Image image) => LumaGrid.fromImage(image);

List<NRect> balloonsOf(PageLayout layout) => [for (final p in layout.panels) ...p.balloons];

/// Balão oval com texto de verdade (fonte bitmap) dentro.
void textBalloon(img.Image image, int cx, int cy, int rx, int ry, List<String> lines) {
  img.fillCircle(image, x: cx, y: cy, radius: ry + 3, color: img.ColorRgb8(0, 0, 0));
  img.fillCircle(image, x: cx, y: cy, radius: ry, color: img.ColorRgb8(255, 255, 255));
  for (final dx in [-(rx - ry), rx - ry]) {
    img.fillCircle(image, x: cx + dx, y: cy, radius: ry + 3, color: img.ColorRgb8(0, 0, 0));
  }
  for (final dx in [-(rx - ry), 0, rx - ry]) {
    img.fillCircle(image, x: cx + dx, y: cy, radius: ry, color: img.ColorRgb8(255, 255, 255));
  }
  img.fillRect(image, x1: cx - (rx - ry), y1: cy - ry, x2: cx + (rx - ry), y2: cy + ry, color: img.ColorRgb8(255, 255, 255));
  final font = img.arial14;
  final top = cy - lines.length * 16 ~/ 2;
  for (var i = 0; i < lines.length; i++) {
    final width = lines[i].length * 8;
    img.drawString(image, lines[i], font: font, x: cx - width ~/ 2, y: top + i * 16, color: img.ColorRgb8(0, 0, 0));
  }
}

/// Rosto: oval claro (pele ou branco) com olhos, sobrancelhas, nariz e boca.
void face(img.Image image, int cx, int cy, int r, img.Color skin) {
  img.fillCircle(image, x: cx, y: cy, radius: r + 3, color: img.ColorRgb8(0, 0, 0));
  img.fillCircle(image, x: cx, y: cy, radius: r, color: skin);
  final black = img.ColorRgb8(0, 0, 0);
  for (final dx in [-r ~/ 3, r ~/ 3]) {
    img.fillCircle(image, x: cx + dx, y: cy - r ~/ 5, radius: r ~/ 9, color: black); // olhos
    img.fillRect(image, x1: cx + dx - r ~/ 5, y1: cy - r ~/ 2, x2: cx + dx + r ~/ 5, y2: cy - r ~/ 2 + 3, color: black);
  }
  img.drawLine(image, x1: cx, y1: cy - r ~/ 8, x2: cx - r ~/ 10, y2: cy + r ~/ 5, color: black, thickness: 2); // nariz
  img.fillRect(image, x1: cx - r ~/ 4, y1: cy + r ~/ 2, x2: cx + r ~/ 4, y2: cy + r ~/ 2 + 3, color: black); // boca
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
    final image = page(panels: [(20, 20, 580, 440), (20, 460, 580, 880)]);
    textBalloon(image, 420, 300, 120, 50, ['E AGORA,', 'O QUE FAZEMOS?']);
    textBalloon(image, 170, 110, 120, 50, ['OLHA ALI', 'EM CIMA!']);
    textBalloon(image, 300, 650, 130, 50, ['CORRAM!', 'AGORA MESMO!']);
    final layout = detector.analyze(gridOf(image));
    expect(layout.panels, hasLength(2));
    final first = layout.panels[0].balloons;
    expect(first, hasLength(2));
    // O balão de cima à esquerda vem primeiro.
    expect(first[0].centerX, lessThan(first[1].centerX));
    expect(first[0].centerY, closeTo(110 / 900, 0.03));
    expect(layout.panels[1].balloons, hasLength(1));
  });

  group('todo texto vira alvo', () {
    img.Image panelPage() => page(panels: [(20, 20, 580, 880)]);

    // Onomatopeia grande e solta no desenho deixou de ser alvo: letras
    // grandes de contraste médio eram justamente o que fazia a leitura guiada
    // dar zoom em janelas, óculos e estampas (testado no Daredevil #3).
    test('onomatopeia clara com contorno em fundo colorido não vira alvo', () {
      final image = panelPage();
      img.fillRect(image, x1: 23, y1: 23, x2: 577, y2: 877, color: img.ColorRgb8(120, 60, 140));
      // Letras claras com contorno escuro, como um "WHUMP".
      for (final (dx, dy) in [(-2, 0), (2, 0), (0, -2), (0, 2)]) {
        img.drawString(image, 'BLAM', font: img.arial48, x: 200 + dx, y: 400 + dy, color: img.ColorRgb8(20, 10, 30));
      }
      img.drawString(image, 'BLAM', font: img.arial48, x: 200, y: 400, color: img.ColorRgb8(255, 200, 220));
      expect(balloonsOf(detector.analyze(gridOf(image))), isEmpty);
    });

    test('texto claro numa tela escura', () {
      final image = panelPage();
      img.fillRect(image, x1: 150, y1: 300, x2: 450, y2: 600, color: img.ColorRgb8(10, 10, 10));
      img.drawString(image, 'NAO ENTREGUE', font: img.arial14, x: 200, y: 440, color: img.ColorRgb8(230, 230, 230));
      final targets = balloonsOf(detector.analyze(gridOf(image)));
      expect(targets, hasLength(1));
      expect(targets.single.centerX, closeTo(0.42, 0.06));
    });
  });

  test('quadro sem balões não inventa balão', () {
    final layout = detector.analyze(gridOf(page(panels: grid2x3)));
    expect(layout.panels.every((p) => p.balloons.isEmpty), isTrue);
  });

  group('balões: na dúvida, nenhum', () {
    img.Image panelPage() => page(panels: [(20, 20, 580, 880)]);

    test('acha balão com letreiro real', () {
      final image = panelPage();
      textBalloon(image, 300, 200, 130, 55, ['ONDE VOCE', 'ESTAVA ONTEM?']);
      final balloons = balloonsOf(detector.analyze(gridOf(image)));
      expect(balloons, hasLength(1));
      expect(balloons.single.centerY, closeTo(200 / 900, 0.03));
    });

    test('rosto com pele clara amarelada não é balão', () {
      final image = panelPage();
      face(image, 300, 450, 160, img.ColorRgb8(250, 232, 165));
      expect(balloonsOf(detector.analyze(gridOf(image))), isEmpty);
    });

    test('rosto branco (preto e branco) não é balão', () {
      final image = panelPage();
      face(image, 300, 450, 160, img.ColorRgb8(255, 255, 255));
      expect(balloonsOf(detector.analyze(gridOf(image))), isEmpty);
    });

    test('área branca com poucos traços (roupa, nuvem) não é balão', () {
      final image = panelPage();
      img.fillCircle(image, x: 300, y: 450, radius: 140, color: img.ColorRgb8(255, 255, 255));
      final black = img.ColorRgb8(0, 0, 0);
      img.drawLine(image, x1: 220, y1: 400, x2: 330, y2: 520, color: black, thickness: 3);
      img.drawLine(image, x1: 350, y1: 380, x2: 380, y2: 540, color: black, thickness: 3);
      expect(balloonsOf(detector.analyze(gridOf(image))), isEmpty);
    });

    test('balão branco no meio de um rosto colorido continua sendo achado', () {
      final image = panelPage();
      face(image, 300, 600, 180, img.ColorRgb8(250, 232, 165));
      textBalloon(image, 300, 180, 140, 60, ['NAO!', 'NAO PODE SER!']);
      final balloons = balloonsOf(detector.analyze(gridOf(image)));
      expect(balloons, hasLength(1));
      expect(balloons.single.centerY, closeTo(180 / 900, 0.03));
    });
  });

  // Páginas geradas com fonte TrueType (letreiro de verdade), rostos com pele
  // clara, fundo branco nos quadros e uma nuvem sem texto.
  for (final name in ['cor', 'pb']) {
    test('página de teste ($name): 4 quadros e só os 5 balões', () {
      final bytes = File('test/fixtures/guided/pagina-$name.jpg').readAsBytesSync();
      final layout = detector.analyzeImageBytes(bytes);
      expect(layout.panels, hasLength(4));
      final centers = [
        for (final b in balloonsOf(layout)) (b.centerX * 2000 / 100).round() * 100,
      ];
      // Centros esperados (em px da página 2000x3000, arredondados).
      expect(centers, [600, 1500, 500, 1500, 700]);
    });
  }

  // Página real enviada pelo Antonio (print de tela do celular, com faixas
  // pretas): 9 quadros, balões e texto numa tela de celular; camisa
  // florida, multidão e onomatopeias (WHUMP, DEEEET) não viram alvo.
  test('página real: um alvo por balão, na ordem, e nada mais', () {
    final bytes = File('test/fixtures/guided/pagina-real.jpg').readAsBytesSync();
    final layout = detector.analyzeImageBytes(bytes);
    expect(layout.panels, hasLength(9));
    // Linhas e colunas da grade 3x3, na ordem de leitura.
    for (var i = 0; i < 9; i++) {
      expect((layout.panels[i].rect.centerX * 3).floor(), i % 3, reason: 'coluna do quadro $i');
    }
    expect([for (final p in layout.panels) p.balloons.length], [1, 3, 1, 1, 1, 2, 1, 1, 1]);

    // Um ponto de cada texto (em fração da página), por quadro e na ordem.
    const texts = [
      [(0.217, 0.195)], // COME ON, MATT...
      [(0.53, 0.28)], // mensagem na tela do celular
      [(0.853, 0.172)], // 'SCUSE ME...
      [(0.195, 0.408)], // PLEASE PICK UP...
      [(0.518, 0.42)], // HI, YOU'VE REACHED...
      [(0.81, 0.425), (0.885, 0.47)], // HEY, IT'S ME / BUT, UH... (dois balões colados)
      [(0.173, 0.68)], // SORRY TO BUG YOU...
      [(0.493, 0.662)], // ...I'M STARTING TO GET A BIT WORRIED.
      [(0.845, 0.78)], // CAN YOU LET ME KNOW...
    ];
    for (var i = 0; i < 9; i++) {
      final targets = layout.panels[i].balloons;
      var last = -1;
      for (final (x, y) in texts[i]) {
        final index = targets.indexWhere((t) => t.left <= x && x <= t.right && t.top <= y && y <= t.bottom);
        expect(index, isNot(-1), reason: 'texto em ($x, $y) no quadro $i');
        expect(index, greaterThan(last), reason: 'ordem (e um alvo por balão) no quadro $i');
        last = index;
      }
    }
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
    expect(steps[0].view.area, 1);
    expect(steps[2].view.centerX, closeTo(0.2, 0.001));
    expect(steps.every((s) => s.popup == null), isTrue);
  });

  test('passos no destaque: página parada e um destaque por texto', () {
    const layout = PageLayout(aspectRatio: 0.66, panels: [
      Panel(NRect(0, 0, 1, 0.5), [NRect(0.1, 0.1, 0.3, 0.15), NRect(0.6, 0.3, 0.9, 0.4)]),
      Panel(NRect(0, 0.5, 1, 1)),
      Panel(NRect(0, 0.5, 1, 1), [NRect(0.2, 0.7, 0.5, 0.8)]),
    ]);
    final steps = guidedSteps(layout, GuidedMode.textPopup);
    expect(steps, hasLength(4));
    expect(steps.every((s) => s.view.area == 1), isTrue);
    expect(steps.first.popup, isNull);
    expect([for (final s in steps.skip(1)) s.popup!.centerX], [closeTo(0.2, 0.001), closeTo(0.75, 0.001), closeTo(0.35, 0.001)]);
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

  group('com OCR (ML Kit no celular)', () {
    /// Linha de texto de OCR: retângulo normalizado na página 600x900.
    NRect line(int x1, int y1, int x2, int y2) => NRect(x1 / 600, y1 / 900, x2 / 600, y2 / 900);

    test('o alvo é o balão em volta das linhas que o OCR achou', () {
      final image = page(panels: [(20, 20, 580, 880)]);
      textBalloon(image, 300, 300, 120, 50, ['E AGORA,', 'O QUE FAZEMOS?']);
      // O OCR devolve as duas linhas num bloco.
      final layout = detector.analyze(gridOf(image), ocrBlocks: [
        [line(268, 284, 332, 298), line(244, 300, 356, 314)],
      ]);
      final targets = balloonsOf(layout);
      expect(targets, hasLength(1));
      // O balão inteiro (240 px de largura), não só o texto (110 px).
      expect(targets.single.width * 600, greaterThan(200));
      expect(targets.single.centerY, closeTo(300 / 900, 0.02));
    });

    test('um bloco do OCR que pega dois balões vizinhos vira dois alvos', () {
      final image = page(panels: [(20, 20, 580, 880)]);
      textBalloon(image, 180, 300, 110, 45, ['OLHA ALI']);
      textBalloon(image, 420, 300, 110, 45, ['ONDE?']);
      final layout = detector.analyze(gridOf(image), ocrBlocks: [
        [line(148, 292, 212, 306), line(400, 292, 440, 306)],
      ]);
      final targets = balloonsOf(layout);
      expect(targets, hasLength(2));
      expect(targets[0].centerX, lessThan(targets[1].centerX));
    });

    test('sem texto lido pelo OCR, nada de alvo (o desenho não engana)', () {
      final image = page(panels: [(20, 20, 580, 880)]);
      face(image, 300, 400, 90, img.ColorRgb8(240, 200, 170));
      expect(balloonsOf(detector.analyze(gridOf(image), ocrBlocks: const [])), isEmpty);
    });

    test('filtra o que o OCR leu: sem letras, caixa em pé, confiança baixa', () {
      final blocks = OcrTextFinder.blocksFrom([
        [
          (text: 'OLÁ, TUDO BEM?', box: const Rect.fromLTRB(100, 100, 300, 130), confidence: 0.9),
          (text: '...!', box: const Rect.fromLTRB(100, 140, 140, 160), confidence: 0.9),
          (text: 'IL', box: const Rect.fromLTRB(400, 400, 420, 480), confidence: 0.9),
          (text: 'WHUMP', box: const Rect.fromLTRB(400, 600, 500, 640), confidence: 0.2),
        ],
      ], 1000, 1000);
      expect(blocks, hasLength(1));
      expect(blocks.single, hasLength(1));
      expect(blocks.single.single.left, closeTo(0.1, 1e-9));
    });
  });
}
