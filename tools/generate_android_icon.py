#!/usr/bin/env python3
"""Erzeugt Adaptive Icons (Foreground/Background/Monochrome) + Legacy-Mipmaps aus assets/lumacast-icon.png.

Das Quellbild ist bereits freigestellt (Alpha vorhanden) - der Alpha-Kanal wird direkt
genutzt und premultipliziert skaliert, damit keine grauen Ränder entstehen.
"""
from PIL import Image
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / 'assets' / 'lumacast-icon.png'
RES = ROOT / 'android/app/src/main/res'
ASSETS = ROOT / 'assets/icons'
DENSITIES = {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}
BG = (248, 249, 250)  # #F8F9FA

img = Image.open(SRC).convert('RGBA')
# Streuendes Mini-Alpha am Bildrand ignorieren (Original ist bereits freigestellt)
alpha = img.split()[3].point(lambda v: 0 if v < 16 else v)
img.putalpha(alpha)
bbox = alpha.point(lambda v: 255 if v > 64 else 0).getbbox()
pad = int(min(img.size) * 0.02)
box = (max(0, bbox[0]-pad), max(0, bbox[1]-pad), min(img.size[0], bbox[2]+pad), min(img.size[1], bbox[3]+pad))
logo = img.crop(box)
print('Logo-Bounding-Box (aus Alpha):', box, 'Größe:', logo.size)

def resize_premultiplied(im, size):
    """Skalieren ohne Farbblutung aus transparenten Pixeln (premultipliert rechnen)."""
    if im.size == size:
        return im.copy()
    r, g, b, a = im.split()
    def mul(c, alpha):
        return Image.composite(c, Image.new('L', c.size, 0), alpha) if False else c
    # premultiplizieren: RGB * alpha/255
    from PIL import ImageChops
    premul = Image.merge('RGBA', (
        ImageChops.multiply(r, a), ImageChops.multiply(g, a), ImageChops.multiply(b, a), a))
    small = premul.resize(size, Image.LANCZOS)
    sr, sg, sb, sa = small.split()
    out = []
    for c in (sr, sg, sb):
        # unpremultiply: Wert *255/max(alpha,1), geklemmt
        lut = []
        # pro Pixel abhängig von alpha -> über point nicht möglich; daher Lambda-Tabelle pro Kanal nicht exakt.
        out.append(c)
    # Exakte Unpremultiply per Pixel (Icons sind klein genug bzw. Logo ist groß, daher in Bytes rechnen)
    data = bytearray(small.tobytes())
    for i in range(0, len(data), 4):
        av = data[i+3]
        if av == 0:
            data[i] = data[i+1] = data[i+2] = 0
        elif av != 255:
            for j in range(3):
                data[i+j] = min(255, data[i+j] * 255 // av)
    return Image.frombytes('RGBA', small.size, bytes(data))

def canvas(size, rgba):
    return Image.new('RGBA', (size, size), rgba)

def fit_into(base, logoimg, frac):
    target = int(base.size[0] * frac)
    scale = min(target / logoimg.size[0], target / logoimg.size[1])
    nw, nh = max(1, int(logoimg.size[0]*scale)), max(1, int(logoimg.size[1]*scale))
    resized = resize_premultiplied(logoimg, (nw, nh))
    x, y = (base.size[0]-nw)//2, (base.size[1]-nh)//2
    base.alpha_composite(resized, (x, y))
    return base

for name, size in DENSITIES.items():
    roots = [(RES / f'mipmap-{name}', True)]
    if name == 'xxxhdpi':
        roots.append((ASSETS, False))  # in assets/icons/ nur die schärfste Stufe, flach ohne Unterordner
    for d, _sub in roots:
        d.mkdir(parents=True, exist_ok=True)
        fg = fit_into(canvas(size, (0,0,0,0)), logo, 0.66)
        fg.save(d / 'ic_launcher_foreground.png')
        bg = canvas(size, BG + (255,)); bg.save(d / 'ic_launcher_background.png')
        mono_src = Image.new('RGBA', logo.size, (255,255,255,0)); mono_src.putalpha(logo.split()[3])
        mono = fit_into(canvas(size, (0,0,0,0)), mono_src, 0.66)
        mono.save(d / 'ic_launcher_monochrome.png')
        legacy = fit_into(canvas(size, BG + (255,)), logo, 0.82)
        legacy.convert('RGB').save(d / 'ic_launcher.png')
        legacy.convert('RGB').save(d / 'ic_launcher_round.png')
    print(name, size, 'ok')

for anydpi in (RES / 'mipmap-anydpi-v26', ASSETS):
    anydpi.mkdir(parents=True, exist_ok=True)
    xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>
</adaptive-icon>
"""
    (anydpi / 'ic_launcher.xml').write_text(xml)
    (anydpi / 'ic_launcher_round.xml').write_text(xml)

# Vorschauen (xxxhdpi)
base = RES / 'mipmap-xxxhdpi'
bg = Image.open(base / 'ic_launcher_background.png').convert('RGBA')
fg = Image.open(base / 'ic_launcher_foreground.png').convert('RGBA')
preview = bg.copy(); preview.alpha_composite(fg); preview.convert('RGB').save(ASSETS / 'preview-adaptive.png')
mono = Image.open(base / 'ic_launcher_monochrome.png').convert('RGBA')
prev2 = Image.new('RGBA', bg.size, (11,87,208,255)); prev2.alpha_composite(mono); prev2.convert('RGB').save(ASSETS / 'preview-monochrome.png')
print('Icons + Previews regeneriert (Alpha-Kanal des Originals, premultipliziert skaliert)')
