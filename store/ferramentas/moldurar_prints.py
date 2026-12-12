"""Coloca prints do celular numa moldura 1080x1920 (9:16) com legenda,
no formato aceito pela Play Store (lado maior no máximo 2x o menor).

Uso:
  python3 moldurar_prints.py SAIDA "Legenda 1" print1.png "Legenda 2" print2.png ...
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 1080, 1920
BG = (109, 76, 159)  # ameixa #6D4C9F
TEXT = (244, 243, 246)  # papel #F4F3F6
FONTS = os.path.join(os.path.dirname(__file__), '..', '..', 'app', 'assets', 'fonts')


def frame(caption, shot_path, out_path):
    canvas = Image.new('RGB', (W, H), BG)
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype(os.path.join(FONTS, 'NotoSerif-Bold.ttf'), 64)
    # Legenda centralizada, até 2 linhas.
    words, lines, cur = caption.split(), [], ''
    for w in words:
        test = (cur + ' ' + w).strip()
        if draw.textlength(test, font=font) > W - 140 and cur:
            lines.append(cur)
            cur = w
        else:
            cur = test
    lines.append(cur)
    y = 110
    for line in lines:
        draw.text(((W - draw.textlength(line, font=font)) / 2, y), line, font=font, fill=TEXT)
        y += 84
    # Print com cantos arredondados, ocupando o resto da tela.
    shot = Image.open(shot_path).convert('RGB')
    top = 110 + 84 * len(lines) + 60
    max_w, max_h = W - 160, H - top - 80
    scale = min(max_w / shot.width, max_h / shot.height)
    shot = shot.resize((int(shot.width * scale), int(shot.height * scale)), Image.LANCZOS)
    mask = Image.new('L', shot.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, shot.width - 1, shot.height - 1], radius=44, fill=255)
    canvas.paste(shot, ((W - shot.width) // 2, top), mask)
    canvas.save(out_path)


if __name__ == '__main__':
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    pairs = sys.argv[2:]
    for i in range(0, len(pairs), 2):
        frame(pairs[i], pairs[i + 1], os.path.join(out, f'print_{i // 2 + 1}.png'))
