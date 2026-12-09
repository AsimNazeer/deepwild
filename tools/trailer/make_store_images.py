"""Captioned Play Store screenshots, one feature each (1920x1080).

  python3 tools/trailer/make_store_images.py <stills_dir> <out_dir>

<stills_dir> holds the still_*.png files that tools/trailer_driver.gd saves.
The languages card is put together from the Phase 11 menu screenshots.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import style  # noqa: E402

W, H = 1920, 1080

CARDS = [
    ("01_world", "still_01_world", "Endless worlds to explore", "Mountains, forests, rivers and caves in every new world"),
    ("02_mine", "still_02_mine", "Dig deep for treasure", "Mine coal, iron, gold, diamonds and emeralds"),
    ("03_build_together", "still_03_build_together", "Build anything, together", "Play with friends on your network"),
    ("04_village", "still_04_village", "Visit villages", "Meet the Wayfolk and trade with them"),
    ("05_companions", "still_05_companions", "Tame and ride", "A loyal Duskpaw and a saddled Galloper"),
    ("06_bows", "still_06_bows", "Defend the night", "Bows and arrows against original creatures"),
    ("07_circuits", "still_07_circuits", "Wire it with Glowdust", "Levers, lamps, doors, pushers and more"),
    ("08_sea_life", "still_08_sea_life", "Dive into living oceans", "Silverfin schools, Driftbells and glowing reefs"),
    ("09_tide_temple", "still_09_tide_temple", "Find sunken temples", "Tide Temples and shipwrecks hold treasure"),
    ("10_emberdeep", "still_10_emberdeep", "Journey to the Emberdeep", "A fiery realm reached through rifts you build"),
    ("11_skylands", "still_10_skylands", "Explore the Skylands", "Islands of frost-blue forest high in the sky"),
    ("12_hollow_king", "still_10_hollow_reach", "Face the Hollow King", "A giant boss waits in the dark Hollow Reach"),
]


def background():
    bg = Image.new("RGBA", (W, H), style.NAVY + (255,))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([W * 0.15, -H * 0.55, W * 0.85, H * 0.45], fill=style.TEAL + (60,))
    bg.alpha_composite(glow.filter(ImageFilter.GaussianBlur(160)))
    return bg


def rounded(img, r):
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, img.size[0] - 1, img.size[1] - 1], radius=r, fill=255)
    out = img.convert("RGBA")
    out.putalpha(m)
    return out


def frame_shot(canvas, shot, box):
    """Pastes a screenshot into box (x, y, w, h) with rounded corners and a shadow."""
    x, y, w, h = box
    s = rounded(shot.convert("RGB").resize((w, h), Image.LANCZOS), 22)
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([x, y + 10, x + w, y + h + 10], radius=26, fill=(0, 0, 0, 150))
    canvas.alpha_composite(sh.filter(ImageFilter.GaussianBlur(18)))
    ImageDraw.Draw(canvas).rounded_rectangle([x - 3, y - 3, x + w + 2, y + h + 2], radius=25, outline=style.TEAL + (200,), width=3)
    canvas.alpha_composite(s, (x, y))


def title(canvas, head, sub):
    style.shadow_text(canvas, (W // 2, 92), head, style.bold(74), style.WHITE, anchor="ms")
    style.shadow_text(canvas, (W // 2, 150), sub, style.regular(36), style.SOFT, blur=4, anchor="ms")


def card(shot, head, sub):
    c = background()
    title(c, head, sub)
    sw = 1536
    frame_shot(c, shot, ((W - sw) // 2, 188, sw, sw * 9 // 16))
    return c.convert("RGB")


def languages_card(docs):
    c = background()
    title(c, "Play in your language", "Menus and items in English, Urdu and Spanish")
    ur = Image.open(os.path.join(docs, "phase11_pause_ur.png"))
    es = Image.open(os.path.join(docs, "phase11_pause_es.png"))
    w = 860
    h = w * 9 // 16
    frame_shot(c, ur, (W // 2 - w - 30, 300, w, h))
    frame_shot(c, es, (W // 2 + 30, 300, w, h))
    style.shadow_text(c, (W // 2 - w // 2 - 30, 300 + h + 70), "Urdu", style.regular(40), style.TEAL, anchor="ms")
    style.shadow_text(c, (W // 2 + w // 2 + 30, 300 + h + 70), "Español", style.regular(40), style.TEAL, anchor="ms")
    return c.convert("RGB")


def main():
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    made = []
    for name, still, head, sub in CARDS:
        p = os.path.join(src, still + ".png")
        if not os.path.exists(p):
            print("missing", p)
            continue
        card(Image.open(p), head, sub).save(os.path.join(out, name + ".png"), optimize=True)
        made.append(name)
    docs = os.path.join(style.ROOT, "docs", "screenshots")
    languages_card(docs).save(os.path.join(out, "13_languages.png"), optimize=True)
    made.append("13_languages")
    print("made", len(made), made)


if __name__ == "__main__":
    main()
