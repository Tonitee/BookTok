# Gera os ícones do app e a imagem de destaque da Play Store.
# Uso: python3 gerar_icones.py PASTA_SAIDA PASTA_RES [NOME] [LINHA1] [LINHA2]
import sys, math, os
from PIL import Image, ImageDraw, ImageFilter
S=4096
BG=(42,33,64,255); PAGE=(230,210,168,255); PAGE2=(212,190,146,255); RIB=(185,163,227,255); LINE=(150,128,96,255)
def book(size, fg_only=False, mono=False):
    im=Image.new('RGBA',(S,S),(0,0,0,0) if fg_only else BG)
    d=ImageDraw.Draw(im)
    cx=S/2; w=S*0.36; top=S*0.34; bot=S*0.68; sag=S*0.035
    def page(side, col):
        pts=[]
        n=60
        # top edge curve from spine to outer
        for i in range(n+1):
            t=i/n; x=cx+side*w*t; y=top+sag*math.sin(math.pi*t)*-0.0 + sag*(1-(1-t)**2)*-1 + sag
            pts.append((x,y))
        for i in range(n,-1,-1):
            t=i/n; x=cx+side*w*t; y=bot+ sag*(1-(1-t)**2)*-1 + sag*1.6
            pts.append((x,y))
        d.polygon(pts, fill=col)
    c = (255,255,255,255) if mono else None
    # page stack below
    page(-1, c or PAGE2); page(1, c or PAGE2)
    d2=im.copy(); 
    # shift top pages up
    layer=Image.new('RGBA',(S,S),(0,0,0,0)); d=ImageDraw.Draw(layer)
    def page2(side,col):
        pts=[]; n=60
        for i in range(n+1):
            t=i/n; x=cx+side*w*0.97*t; y=top+sag - sag*(1-(1-t)**2) - S*0.02
            pts.append((x,y))
        for i in range(n,-1,-1):
            t=i/n; x=cx+side*w*0.97*t; y=bot+sag*1.6 - sag*(1-(1-t)**2) - S*0.035
            pts.append((x,y))
        d.polygon(pts, fill=col)
    page2(-1, c or PAGE); page2(1, c or PAGE)
    im.alpha_composite(layer)
    d=ImageDraw.Draw(im)
    if True:
        LINEC=(0,0,0,0) if mono else LINE
        # text lines
        for side in (-1,1):
            for k in range(5):
                y0=top+S*0.06+k*S*0.045
                x1=cx+side*S*0.05; x2=cx+side*w*(0.80 if k<4 else 0.5)
                for t in range(0,1):
                    pass
                yy=lambda x: y0 - sag*(1-(1-abs(x-cx)/w)**2)
                pts=[(x1+(x2-x1)*i/30, yy(x1+(x2-x1)*i/30)) for i in range(31)]
                d.line(pts, fill=LINEC, width=int(S*0.012), joint='curve')
        # spine shadow
        d.line([(cx,top-S*0.01),(cx,bot+sag*1.2)], fill=LINEC, width=int(S*0.008))
    # ribbon bookmark (lilac) hanging from top right page
    rx=cx+w*0.55; rw=S*0.07; ry0=top-S*0.04; ry1=bot+S*0.08
    col = (0,0,0,0) if mono else RIB
    if not mono:
        d.polygon([(rx,ry0),(rx+rw,ry0),(rx+rw,ry1),(rx+rw/2,ry1-S*0.04),(rx,ry1)], fill=col)
    return im.resize((size,size), Image.LANCZOS)
out=sys.argv[1]
book(512).save(f'{out}/play_icon_512.png')

import os
res=sys.argv[2]
fg=book(S, fg_only=True)  # full-size transparent layer
mono=book(S, fg_only=True, mono=True)
def fit(layer, canvas, scale, bg=None):
    c=Image.new('RGBA',(canvas,canvas), bg or (0,0,0,0))
    l=layer.resize((int(canvas*scale),)*2, Image.LANCZOS)
    o=(canvas-l.size[0])//2
    c.alpha_composite(l,(o,o)); return c
dens={'mdpi':1,'hdpi':1.5,'xhdpi':2,'xxhdpi':3,'xxxhdpi':4}
for k,m in dens.items():
    dd=f'{res}/mipmap-{k}'; os.makedirs(dd,exist_ok=True)
    # adaptive: 108dp canvas, safe zone 66dp -> book layer (book spans ~72%) scaled 0.82
    fit(fg,int(108*m),0.82).save(f'{dd}/ic_launcher_foreground.png')
    fit(mono,int(108*m),0.82).save(f'{dd}/ic_launcher_monochrome.png')
    # legacy 48dp rounded square
    n=int(48*m); big=fit(fg,n*4,1.1,BG)
    mask=Image.new('L',(n*4,n*4),0); ImageDraw.Draw(mask).rounded_rectangle([0,0,n*4-1,n*4-1],radius=n*4*0.2,fill=255)
    big.putalpha(mask); big.resize((n,n),Image.LANCZOS).save(f'{dd}/ic_launcher.png')
# feature graphic
fgph=Image.new('RGBA',(1024,500),BG)
l=fg.resize((520,520),Image.LANCZOS); fgph.alpha_composite(l,(560,-10))
from PIL import ImageFont
fnt=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','app','assets','fonts')
ttf=[f for f in os.listdir(fnt) if 'Bold' in f or 'SemiBold' in f] or os.listdir(fnt)
F=ImageFont.truetype(os.path.join(fnt,sorted(ttf)[0]),64); f2=ImageFont.truetype(os.path.join(fnt,sorted(os.listdir(fnt))[0]),30)
d=ImageDraw.Draw(fgph)
title=sys.argv[3] if len(sys.argv)>3 else 'BookTok'
d.text((70,170),title,font=F,fill=PAGE); d.text((72,262),sys.argv[4] if len(sys.argv)>4 else 'Books & comics,',font=f2,fill=(220,212,236,255)); d.text((72,302),sys.argv[5] if len(sys.argv)>5 else 'your way.',font=f2,fill=(220,212,236,255))
fgph.convert('RGB').save(f'{sys.argv[1]}/feature_graphic_1024x500.png')
