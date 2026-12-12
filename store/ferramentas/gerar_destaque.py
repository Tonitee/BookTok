"""Gera a imagem de destaque da Play Store (1024x500) com o ícone e o nome Lido.

Uso: python3 gerar_destaque.py ICONE_1024.png SAIDA.png
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 1024, 500
FONTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'app', 'assets', 'fonts')
TOP_LEFT, BOTTOM_RIGHT = (157, 140, 255), (78, 52, 128)  # lilás #9D8CFF -> ameixa escura

img = Image.new('RGB', (W, H))
px = img.load()
for y in range(H):
    for x in range(W):
        t = (x / W * 0.6 + y / H * 0.4)
        px[x, y] = tuple(int(a + (b - a) * t) for a, b in zip(TOP_LEFT, BOTTOM_RIGHT))

icon = Image.open(sys.argv[1]).convert('RGBA').resize((300, 300), Image.LANCZOS)
mask = Image.new('L', icon.size, 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, 299, 299], radius=66, fill=255)
shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([96, 112, 396, 412], radius=66, fill=(20, 10, 40, 90))
img.paste(shadow, (0, 0), shadow)
img.paste(icon, (90, 100), mask)

d = ImageDraw.Draw(img)
d.text((460, 130), 'Lido', font=ImageFont.truetype(os.path.join(FONTS, 'NotoSerif-Bold.ttf'), 150), fill=(244, 243, 246))
d.text((466, 330), 'Books & Comics', font=ImageFont.truetype(os.path.join(FONTS, 'NotoSerif-Regular.ttf'), 46), fill=(230, 210, 168))
img.save(sys.argv[2])
