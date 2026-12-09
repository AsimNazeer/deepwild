"""Shared look for the store trailer captions and captioned screenshots.

Teal on deep navy, like the Deepwild icon and feature graphic. Fonts: Inter
(SIL Open Font License), installed system-wide in the build container.
"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ICON = os.path.join(ROOT, "assets", "branding", "icon.png")
TEAL = (60, 207, 196)
NAVY = (8, 20, 34)
WHITE = (255, 255, 255)
SOFT = (214, 236, 240)

_FONT_DIRS = ["/usr/share/fonts/opentype/inter"]


def font(name, size):
    for d in _FONT_DIRS:
        p = os.path.join(d, name)
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.truetype("DejaVuSans-Bold.ttf", size)


def bold(size):
    return font("InterDisplay-ExtraBold.otf", size)


def regular(size):
    return font("Inter-Medium.otf", size)


def shadow_text(img, xy, text, fnt, fill, blur=6, offset=(0, 3), alpha=170, anchor="la"):
    """Text with a soft dark shadow so it reads on any background."""
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).text((xy[0] + offset[0], xy[1] + offset[1]), text, font=fnt, fill=(0, 0, 0, alpha), anchor=anchor)
    sh = sh.filter(ImageFilter.GaussianBlur(blur))
    img.alpha_composite(sh)
    ImageDraw.Draw(img).text(xy, text, font=fnt, fill=fill, anchor=anchor)


def top_band(size, height, strength=215):
    """A navy gradient from the top edge, fading out downwards."""
    w, h = size
    band = Image.new("RGBA", size, (0, 0, 0, 0))
    px = band.load()
    for y in range(min(height, h)):
        a = int(strength * (1.0 - y / height) ** 1.6)
        for x in range(w):
            px[x, y] = NAVY + (a,)
    return band


def caption_overlay(size, title, sub=None, scale=1.0, tag=None):
    """Transparent overlay: lower-left caption on a translucent navy plate."""
    w, h = size
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    tf = bold(int(76 * scale))
    sf = regular(int(38 * scale))
    d = ImageDraw.Draw(img)
    tw = d.textlength(title, font=tf)
    sw = d.textlength(sub, font=sf) if sub else 0
    pad = int(34 * scale)
    bw = int(max(tw, sw) + pad * 2 + 14 * scale)
    bh = int(tf.size * 1.25 + (sf.size * 1.45 if sub else 0) + pad * 1.4)
    x0 = int(70 * scale)
    y0 = h - bh - int(150 * scale)
    plate = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(plate).rounded_rectangle([x0, y0, x0 + bw, y0 + bh], radius=int(22 * scale), fill=NAVY + (190,))
    ImageDraw.Draw(plate).rounded_rectangle([x0, y0, x0 + int(10 * scale), y0 + bh], radius=int(5 * scale), fill=TEAL + (255,))
    img.alpha_composite(plate)
    tx = x0 + pad + int(10 * scale)
    d.text((tx, y0 + pad * 0.6), title, font=tf, fill=WHITE)
    if sub:
        d.text((tx, y0 + pad * 0.6 + tf.size * 1.22), sub, font=sf, fill=SOFT)
    return img
