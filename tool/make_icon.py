"""Erzeugt das App-Icon (Kompass mit Flaschen-Nadel) im iOS-Stil als PNG.

    python3 tool/make_icon.py   ->  assets/icon/icon.png, assets/icon/icon_foreground.png
Danach: dart run flutter_launcher_icons
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SS = 4  # Supersampling für glatte Kanten
SIZE = 1024
S = SIZE * SS
OUT = Path(__file__).resolve().parent.parent / "assets" / "icon"

# iOS systemOrange als Verlauf, wie bei Apples eigenen Icons
BG_TOP = (255, 184, 64)
BG_BOTTOM = (255, 122, 0)
WHITE = (255, 255, 255)
SHADE = (255, 236, 214)  # rechte Nadelhälfte
RED = (255, 59, 48)  # systemRed
LABEL = (232, 108, 0)


def background():
    img = Image.new("RGBA", (S, S))
    px = ImageDraw.Draw(img)
    for y in range(0, S, SS):
        t = y / S
        c = tuple(int(BG_TOP[i] * (1 - t) + BG_BOTTOM[i] * t) for i in range(3))
        px.rectangle([0, y, S, y + SS], fill=c + (255,))
    return img


def rotate_point(x, y, cx, cy, angle):
    a = math.radians(angle)
    dx, dy = x - cx, y - cy
    return (cx + dx * math.cos(a) - dy * math.sin(a), cy + dx * math.sin(a) + dy * math.cos(a))


def compass(scale):
    """Skala, Nord-Marke und Flaschen-Nadel auf transparentem Grund."""
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cx = cy = S / 2
    r = S * 0.37 * scale
    d = ImageDraw.Draw(layer)

    # Skala wie in Apples Kompass: feine Striche, alle 30° kräftig
    for deg in range(0, 360, 6):
        major = deg % 30 == 0
        length = r * (0.15 if major else 0.10)
        a = math.radians(deg)
        x1, y1 = cx + math.sin(a) * r, cy - math.cos(a) * r
        x2, y2 = cx + math.sin(a) * (r - length), cy - math.cos(a) * (r - length)
        alpha = 255 if major else 150
        width = int(S * (0.014 if major else 0.007) * scale)
        d.line([x1, y1, x2, y2], fill=WHITE + (alpha,), width=width)

    # Nord-Marke
    tri = r * 0.11
    d.polygon(
        [(cx, cy - r - tri * 0.25), (cx - tri * 0.75, cy - r - tri * 1.35), (cx + tri * 0.75, cy - r - tri * 1.35)],
        fill=RED + (255,),
    )

    # Nadel als Flasche, schräg nach rechts oben
    angle = 40
    bw = r * 0.30
    body_top = cy - r * 0.08
    body_bottom = cy + r * 0.50
    shoulder = cy - r * 0.28
    neck_w = bw * 0.42
    neck_top = cy - r * 0.60

    def poly(draw, points, fill):
        draw.polygon([rotate_point(x, y, cx, cy, angle) for x, y in points], fill=fill)

    outline = [
        (cx - bw / 2, body_bottom), (cx - bw / 2, body_top), (cx - neck_w / 2, shoulder),
        (cx - neck_w / 2, neck_top), (cx + neck_w / 2, neck_top), (cx + neck_w / 2, shoulder),
        (cx + bw / 2, body_top), (cx + bw / 2, body_bottom),
    ]
    # weicher Schatten, damit die Nadel über der Skala schwebt
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    poly(ImageDraw.Draw(shadow), [(x, y + r * 0.04) for x, y in outline], (150, 60, 0, 110))
    layer.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(S * 0.018 * scale)))
    d = ImageDraw.Draw(layer)

    left = [
        (cx - bw / 2, body_bottom), (cx - bw / 2, body_top), (cx - neck_w / 2, shoulder),
        (cx - neck_w / 2, neck_top), (cx, neck_top), (cx, body_bottom),
    ]
    right = [
        (cx, body_bottom), (cx, neck_top), (cx + neck_w / 2, neck_top),
        (cx + neck_w / 2, shoulder), (cx + bw / 2, body_top), (cx + bw / 2, body_bottom),
    ]
    poly(d, left, WHITE + (255,))
    poly(d, right, SHADE + (255,))
    # Kronkorken
    cap_h = r * 0.075
    poly(d, [(cx - neck_w * 0.62, neck_top), (cx + neck_w * 0.62, neck_top),
             (cx + neck_w * 0.62, neck_top - cap_h), (cx - neck_w * 0.62, neck_top - cap_h)], RED + (255,))
    # Etikett
    lab_top = cy + r * 0.06
    lab_bot = cy + r * 0.30
    poly(d, [(cx - bw / 2, lab_bot), (cx - bw / 2, lab_top), (cx + bw / 2, lab_top), (cx + bw / 2, lab_bot)],
         LABEL + (255,))
    return layer


def save(img, name):
    img.resize((SIZE, SIZE), Image.LANCZOS).save(OUT / name)


OUT.mkdir(parents=True, exist_ok=True)
full = background()
full.alpha_composite(compass(1.0))
save(full.convert("RGB").convert("RGBA"), "icon.png")
# Adaptives Android-Icon: Motiv kleiner (sichere Zone ~66 %), transparenter Hintergrund
save(compass(0.70), "icon_foreground.png")
print("ok", OUT)
