"""Erzeugt das App-Icon (Kompass mit Flaschen-Nadel) als PNG.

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

BG_TOP = (30, 30, 36)
BG_BOTTOM = (8, 8, 10)
ACCENT = (255, 75, 43)
GOLD = (255, 194, 58)
GOLD_DEEP = (201, 138, 14)
TICK = (120, 120, 132)
WHITE = (244, 244, 245)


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
    """Zeichnet Ring, Skala und Flaschen-Nadel auf transparentem Grund."""
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cx = cy = S / 2
    r = S * 0.36 * scale

    # Glühen des Rings
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    w = S * 0.03 * scale
    gd.ellipse([cx - r, cy - r, cx + r, cy + r], outline=ACCENT + (150,), width=int(w))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.02 * scale))
    layer.alpha_composite(glow)

    d = ImageDraw.Draw(layer)
    # Scheibe
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(14, 14, 18, 255))
    # Ring
    rw = S * 0.016 * scale
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=ACCENT + (255,), width=int(rw))

    # Skala
    for deg in range(0, 360, 15):
        major = deg % 90 == 0
        outer = r - rw * 2.2
        length = r * (0.13 if major else 0.065)
        a = math.radians(deg)
        x1, y1 = cx + math.sin(a) * outer, cy - math.cos(a) * outer
        x2, y2 = cx + math.sin(a) * (outer - length), cy - math.cos(a) * (outer - length)
        d.line([x1, y1, x2, y2], fill=(WHITE if major else TICK) + (255,), width=int(S * (0.012 if major else 0.007) * scale))

    # Nadel als Bierflasche, schräg nach rechts oben
    angle = 40
    bw = r * 0.30  # Bauchbreite
    body_top = cy - r * 0.10
    body_bottom = cy + r * 0.52
    shoulder = cy - r * 0.30
    neck_w = bw * 0.42
    neck_top = cy - r * 0.62

    def poly(points, fill):
        d.polygon([rotate_point(x, y, cx, cy, angle) for x, y in points], fill=fill)

    # Schatten/Glow der Flasche
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    bottle_outline = [
        (cx - bw / 2, body_bottom), (cx - bw / 2, body_top), (cx - neck_w / 2, shoulder),
        (cx - neck_w / 2, neck_top), (cx + neck_w / 2, neck_top), (cx + neck_w / 2, shoulder),
        (cx + bw / 2, body_top), (cx + bw / 2, body_bottom),
    ]
    sd.polygon([rotate_point(x, y, cx, cy, angle) for x, y in bottle_outline], fill=GOLD + (170,))
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.025 * scale))
    layer.alpha_composite(shadow)
    d = ImageDraw.Draw(layer)

    # linke (helle) und rechte (dunkle) Hälfte wie bei einer Kompassnadel
    left = [
        (cx - bw / 2, body_bottom), (cx - bw / 2, body_top), (cx - neck_w / 2, shoulder),
        (cx - neck_w / 2, neck_top), (cx, neck_top), (cx, body_bottom),
    ]
    right = [
        (cx, body_bottom), (cx, neck_top), (cx + neck_w / 2, neck_top),
        (cx + neck_w / 2, shoulder), (cx + bw / 2, body_top), (cx + bw / 2, body_bottom),
    ]
    poly(left, GOLD + (255,))
    poly(right, GOLD_DEEP + (255,))
    # Kronkorken
    cap_h = r * 0.07
    poly([(cx - neck_w * 0.62, neck_top), (cx + neck_w * 0.62, neck_top),
          (cx + neck_w * 0.62, neck_top - cap_h), (cx - neck_w * 0.62, neck_top - cap_h)], ACCENT + (255,))
    # Etikett
    lab_top = cy + r * 0.02
    lab_bot = cy + r * 0.30
    poly([(cx - bw / 2, lab_bot), (cx - bw / 2, lab_top), (cx + bw / 2, lab_top), (cx + bw / 2, lab_bot)], (14, 14, 18, 235))
    poly([(cx - bw * 0.30, lab_bot - r * 0.08), (cx - bw * 0.30, lab_top + r * 0.08),
          (cx + bw * 0.30, lab_top + r * 0.08), (cx + bw * 0.30, lab_bot - r * 0.08)], ACCENT + (255,))
    # Nord-Markierung oben
    tri = r * 0.10
    d.polygon([(cx, cy - r - tri * 0.2 + tri * 1.3), (cx - tri * 0.7, cy - r - tri * 0.6), (cx + tri * 0.7, cy - r - tri * 0.6)], fill=WHITE + (255,))
    return layer


def save(img, name):
    img.resize((SIZE, SIZE), Image.LANCZOS).save(OUT / name)


OUT.mkdir(parents=True, exist_ok=True)
full = background()
full.alpha_composite(compass(1.0))
save(full.convert("RGB").convert("RGBA"), "icon.png")
# Adaptives Android-Icon: Motiv kleiner (sichere Zone ~66 %), transparenter Hintergrund
save(compass(0.72), "icon_foreground.png")
print("ok", OUT)
