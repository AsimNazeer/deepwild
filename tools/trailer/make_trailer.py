"""Cuts the recorded gameplay into the ~30 second store trailer.

  python3 tools/trailer/make_trailer.py <rec_dir>[,<rec_dir>...] <music.wav> <out.mp4>

<rec_dir> is the --dw-demo folder of a --dw-trailer run: raw.avi (Movie
Maker, 30 fps, with the game's own sound) and cues.json (frame ranges).
With several folders, a take in a later folder replaces the same take in
an earlier one (for re-shooting a single shot with DW_SHOTS=<name>).
Each shot gets a caption; shots are joined with short cross-fades, the
game's sound is mixed with a piece of the game's generated music, and the
trailer ends on a title card.
"""
import json
import os
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import style  # noqa: E402

W, H, FPS = 1920, 1080, 30
XF = 0.3  # cross-fade length (s)
# Movie Maker writes one frame per drawn frame; frame N of the run is
# frame N - OFFSET of raw.avi.
OFFSET = int(os.environ.get("DW_FRAME_OFFSET", "1"))

# cue, seconds into the take, length, caption, sub-caption
SHOTS = [
    ("aerial", 0.2, 3.6, None, None),
    ("mine", 0.2, 3.0, "Dig deep for treasure", "Coal, iron, gold, diamonds"),
    ("build", 0.2, 3.0, "Build anything", "Alone or with friends"),
    ("village", 0.3, 2.8, "Visit villages", "Trade with the Wayfolk"),
    ("ride", 0.2, 3.2, "Tame and ride", "Duskpaws and Gallopers"),
    ("bow", 0.3, 2.6, "Defend the night", "Bows and arrows"),
    ("circuit", 0.3, 2.8, "Wire it with Glowdust", "Levers, lamps and doors"),
    ("sea", 0.3, 2.8, "Dive into living oceans", None),
    ("temple", 0.2, 2.4, "Find sunken temples", None),
    ("emberdeep", 0.9, 1.9, "Three other realms", "The Emberdeep"),
    ("skylands", 0.2, 1.9, "Three other realms", "The Skylands"),
    ("hollow_reach", 0.2, 2.4, "Face the Hollow King", None),
]
END_LEN = 3.6


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        print(" ".join(cmd))
        print(r.stderr[-3000:])
        raise SystemExit(1)


def title_overlay():
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    band = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(band).ellipse([W * 0.2, H * 0.28, W * 0.8, H * 0.72], fill=style.NAVY + (150,))
    img.alpha_composite(band.filter(ImageFilter.GaussianBlur(90)))
    style.shadow_text(img, (W // 2, H // 2 + 20), "DEEPWILD", style.bold(190), style.TEAL, blur=10, offset=(0, 6), alpha=200, anchor="ms")
    style.shadow_text(img, (W // 2, H // 2 + 100), "Explore. Dig. Build. Survive.", style.regular(54), style.WHITE, anchor="ms")
    return img


def end_card():
    img = Image.new("RGBA", (W, H), style.NAVY + (255,))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([W * 0.25, H * 0.05, W * 0.75, H * 0.75], fill=style.TEAL + (55,))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(170)))
    icon = Image.open(style.ICON).convert("RGBA").resize((300, 300), Image.LANCZOS)
    img.alpha_composite(icon, ((W - 300) // 2, 150))
    style.shadow_text(img, (W // 2, 620), "DEEPWILD", style.bold(150), style.TEAL, blur=8, anchor="ms")
    style.shadow_text(img, (W // 2, 700), "Explore. Dig. Build. Survive.", style.regular(50), style.WHITE, anchor="ms")
    style.shadow_text(img, (W // 2, 800), "Play solo or with friends  ·  English  ·  Urdu  ·  Español", style.regular(36), style.SOFT, anchor="ms")
    return img.convert("RGB")


def main():
    rec, music, out = sys.argv[1], sys.argv[2], sys.argv[3]
    cues = {}
    for d in rec.split(","):
        for c in json.load(open(os.path.join(d, "cues.json"))):
            c["raw"] = os.path.join(d, "raw.avi")
            cues[c["name"]] = c
    tmp = tempfile.mkdtemp(prefix="dwtrailer_")
    segs = []
    for i, (name, into, length, cap, sub) in enumerate(SHOTS):
        if name not in cues:
            print("skip (no take):", name)
            continue
        c = cues[name]
        raw = c["raw"]
        take = (c["end"] - c["start"]) / FPS
        start = (c["start"] - OFFSET) / FPS + into
        length = min(length, take - into - 0.05)
        ov = os.path.join(tmp, "cap%02d.png" % i)
        if name == "aerial":
            title_overlay().save(ov)
        elif cap:
            style.caption_overlay((W, H), cap, sub).save(ov)
        else:
            Image.new("RGBA", (W, H), (0, 0, 0, 0)).save(ov)
        seg = os.path.join(tmp, "seg%02d.mp4" % i)
        fade_in = 0.35 if name != "aerial" else 0.6
        vf = ("[1:v]format=rgba,fade=t=in:st=%.2f:d=0.3:alpha=1,fade=t=out:st=%.2f:d=0.3:alpha=1[o];"
              "[0:v]scale=%d:%d,setsar=1[b];[b][o]overlay=0:0,format=yuv420p[v]") % (
            fade_in, max(0.5, length - 0.45), W, H)
        run(["ffmpeg", "-y", "-ss", "%.3f" % start, "-i", raw, "-loop", "1", "-t", "%.3f" % length, "-i", ov,
             "-filter_complex", vf, "-map", "[v]", "-map", "0:a?", "-t", "%.3f" % length,
             "-r", str(FPS), "-c:v", "libx264", "-preset", "medium", "-crf", "16",
             "-c:a", "aac", "-ar", "48000", "-ac", "2", "-b:a", "192k", seg])
        segs.append((seg, length))
        print("shot %-12s %.2f s from %.2f" % (name, length, start))
    # End card with silent audio.
    ec = os.path.join(tmp, "end.png")
    end_card().save(ec)
    seg = os.path.join(tmp, "seg99.mp4")
    run(["ffmpeg", "-y", "-loop", "1", "-t", str(END_LEN), "-i", ec, "-f", "lavfi", "-t", str(END_LEN),
         "-i", "anullsrc=r=48000:cl=stereo", "-vf", "fade=t=out:st=%.2f:d=0.6,format=yuv420p" % (END_LEN - 0.6),
         "-r", str(FPS), "-c:v", "libx264", "-crf", "16", "-c:a", "aac", "-ar", "48000", "-ac", "2", "-shortest", seg])
    segs.append((seg, END_LEN))
    # Join with cross-fades.
    args = ["ffmpeg", "-y"]
    for s, _ in segs:
        args += ["-i", s]
    fc = []
    vprev, aprev, t = "[0:v]", "[0:a]", segs[0][1]
    for k in range(1, len(segs)):
        off = t - XF
        fc.append("%s[%d:v]xfade=transition=fade:duration=%.2f:offset=%.3f[v%d]" % (vprev, k, XF, off, k))
        fc.append("%s[%d:a]acrossfade=d=%.2f[a%d]" % (aprev, k, XF, k))
        vprev, aprev = "[v%d]" % k, "[a%d]" % k
        t = off + segs[k][1]
    joined = os.path.join(tmp, "joined.mp4")
    args += ["-filter_complex", ";".join(fc), "-map", vprev, "-map", aprev, "-c:v", "libx264", "-preset", "slow",
             "-crf", "19", "-profile:v", "high", "-pix_fmt", "yuv420p", "-c:a", "aac", "-ar", "48000", "-b:a", "192k", joined]
    run(args)
    total = t
    # Music under the game sound, fading out with the end card.
    fc = ("[0:a]volume=1.0[g];[1:a]aresample=48000,aformat=channel_layouts=stereo,atrim=0:%.3f,"
          "afade=t=in:d=0.8,afade=t=out:st=%.3f:d=1.5,volume=1.6[m];"
          "[g][m]amix=inputs=2:duration=first:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=11[a]") % (total, total - 1.5)
    run(["ffmpeg", "-y", "-i", joined, "-i", music, "-filter_complex", fc, "-map", "0:v", "-map", "[a]",
         "-c:v", "copy", "-c:a", "aac", "-ar", "48000", "-b:a", "192k", "-movflags", "+faststart", out])
    print("trailer %.1f s -> %s" % (total, out))


if __name__ == "__main__":
    main()
