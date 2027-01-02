"""Makes every Tivoo brand file from the one approved logo image (branding/tivoo_logo_source.png).

The source is a glowing logo with its dark violet background built in, a red "LIVE" badge and a
row of feature icons. Cutting a soft glow out of its background leaves artefacts, and Tivoo's
screens are dark, so this script keeps the original pixels:
  1. paints the LIVE badge and the icon row over with the surrounding background;
  2. extends the background beyond the image edges, so icons can give the logo room;
  3. writes square icons from that (Android adaptive/legacy/round, iOS, web), the in-app logo
     and splash logo with softly faded edges, a white crown push icon, and the Play Store files
     (the banner keeps the full design, LIVE and icons included).

Run from the project root (needs numpy and Pillow):
    python3 tool/branding/make_brand_assets.py [--preview-dir DIR]
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "branding" / "tivoo_logo_source.png"

# Regions of the 1254 x 1254 source, in pixels (x0, y0, x1, y1).
MARK_BOX = (140, 300, 1105, 870)  # crown + Tivoo + play shape + swoosh
LIVE_BOX = (844, 421, 1106, 509)  # red LIVE pill
ICONS_BOX = (240, 895, 1020, 1020)  # row of feature icons
PAD = 400  # background added around the image for icons that need room around the logo


def _box(shape, box, grow=0) -> np.ndarray:
    m = np.zeros(shape[:2], dtype=bool)
    x0, y0, x1, y1 = box
    m[max(0, y0 - grow):y1 + grow, max(0, x0 - grow):x1 + grow] = True
    return m


def smooth_fill(img: np.ndarray, unknown: np.ndarray, factor: int = 6, steps: int = 3000) -> np.ndarray:
    """Fills the unknown pixels from their surroundings by repeated neighbour averaging on a
    small copy (a smooth background guess), then scales back up."""
    h, w, _ = img.shape
    sw, sh = w // factor, h // factor
    s = np.asarray(Image.fromarray(img.astype(np.uint8)).resize((sw, sh), Image.BILINEAR), dtype=np.float64).copy()
    unk = np.asarray(Image.fromarray(unknown.astype(np.uint8) * 255).resize((sw, sh), Image.NEAREST)) > 0
    s[unk] = s[~unk].mean(axis=0)
    for _ in range(steps):
        p = np.pad(s, ((1, 1), (1, 1), (0, 0)), mode="edge")
        s[unk] = ((p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) / 4)[unk]
    big = Image.fromarray(np.clip(s, 0, 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    return np.asarray(big.filter(ImageFilter.GaussianBlur(6)), dtype=np.float64)


def feathered(shape, box, grow, blur, rounded=True) -> np.ndarray:
    m = Image.new("L", (shape[1], shape[0]), 0)
    x0, y0, x1, y1 = box
    r = (y1 - y0) // 2 if rounded else 0
    ImageDraw.Draw(m).rounded_rectangle((x0 - grow, y0 - grow, x1 + grow, y1 + grow), radius=r + grow, fill=255)
    return np.asarray(m.filter(ImageFilter.GaussianBlur(blur)), dtype=np.float64)[..., None] / 255


def grain(shape, amount=2.0, seed=7) -> np.ndarray:
    """A little noise so painted areas match the fine texture of the rest of the image."""
    rng = np.random.default_rng(seed)
    n = rng.normal(0, amount, shape[:2])[..., None]
    return np.repeat(n, 3, axis=2)


def clean_source(img: np.ndarray) -> np.ndarray:
    """The source with the LIVE badge and the icon row painted over with background."""
    unknown = _box(img.shape, LIVE_BOX, 14) | _box(img.shape, ICONS_BOX, 18)
    fill = smooth_fill(img, unknown, factor=4, steps=4000) + grain(img.shape)
    m = np.maximum(feathered(img.shape, LIVE_BOX, 10, 5), feathered(img.shape, ICONS_BOX, 12, 8, rounded=False))
    return img * (1 - m) + fill * m


def extend(img: np.ndarray, pad: int = PAD) -> np.ndarray:
    """Background beyond the image edges: the edge colours stretched outwards and blurred,
    blended smoothly into the real image."""
    ext = np.pad(img, ((pad, pad), (pad, pad), (0, 0)), mode="edge")
    blurred = np.asarray(Image.fromarray(np.clip(ext, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(90)), dtype=np.float64)
    h, w, _ = img.shape
    inner = Image.new("L", (w + 2 * pad, h + 2 * pad), 0)
    ImageDraw.Draw(inner).rectangle((pad + 40, pad + 40, pad + w - 40, pad + h - 40), fill=255)
    k = np.asarray(inner.filter(ImageFilter.GaussianBlur(30)), dtype=np.float64)[..., None] / 255
    return ext * k + blurred * (1 - k) + grain(ext.shape, 1.5, seed=3) * (1 - k)


def to_img(a: np.ndarray) -> Image.Image:
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


MARK_CX = (MARK_BOX[0] + MARK_BOX[2]) / 2
MARK_CY = (MARK_BOX[1] + MARK_BOX[3]) / 2
MARK_W = MARK_BOX[2] - MARK_BOX[0]


def square_icon(ext_img: Image.Image, size: int, mark_width: float) -> Image.Image:
    """Square crop centred on the logo, sized so the logo spans `mark_width` of it."""
    side = MARK_W / mark_width
    cx, cy = MARK_CX + PAD, MARK_CY + PAD
    box = (round(cx - side / 2), round(cy - side / 2), round(cx + side / 2), round(cy + side / 2))
    return ext_img.crop(box).resize((size, size), Image.LANCZOS)


def faded_logo(clean: Image.Image, grow: int = 45, fade: int = 38) -> Image.Image:
    """The logo with its own background, edges fading to transparent (for dark screens)."""
    x0, y0, x1, y1 = MARK_BOX
    box = (x0 - grow - fade, y0 - grow - fade, x1 + grow + fade, y1 + grow + fade)
    # The logo's own purple background is lighter than Tivoo's screens, which showed as a faint
    # box. Dark background pixels fade out (become transparent); the logo and its glow stay.
    rgb = np.asarray(clean.crop(box), dtype=np.float64)
    light = rgb.max(axis=2)
    keep = np.clip((light - 75) / 95, 0, 1) ** 0.8
    crop = Image.fromarray(rgb.astype(np.uint8)).convert("RGBA")
    m = Image.new("L", crop.size, 0)
    ImageDraw.Draw(m).rounded_rectangle((fade, fade, crop.width - fade, crop.height - fade), radius=160, fill=255)
    edge = np.asarray(m.filter(ImageFilter.GaussianBlur(fade * 0.6)), dtype=np.float64) / 255
    crop.putalpha(Image.fromarray((edge * keep * 255).astype(np.uint8)))
    return crop


def rounded(im: Image.Image, radius_frac: float) -> Image.Image:
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, im.width - 1, im.height - 1), radius=round(im.width * radius_frac), fill=255)
    out = im.convert("RGBA")
    out.putalpha(mask)
    return out


def circle(im: Image.Image) -> Image.Image:
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).ellipse((0, 0, im.width - 1, im.height - 1), fill=255)
    out = im.convert("RGBA")
    out.putalpha(mask)
    return out


def crown_silhouette(size: int) -> Image.Image:
    """Plain white crown for the push icon (Android shows push icons in one colour)."""
    s = size * 8
    im = Image.new("L", (s, s), 0)
    d = ImageDraw.Draw(im)
    w = s
    d.polygon([(0.16 * w, 0.78 * w), (0.08 * w, 0.36 * w), (0.33 * w, 0.55 * w), (0.5 * w, 0.24 * w),
               (0.67 * w, 0.55 * w), (0.92 * w, 0.36 * w), (0.84 * w, 0.78 * w)], fill=255)
    d.rounded_rectangle((0.16 * w, 0.8 * w, 0.84 * w, 0.9 * w), radius=0.03 * w, fill=255)
    r = 0.065 * w
    for cx, cy in [(0.08 * w, 0.33 * w), (0.5 * w, 0.19 * w), (0.92 * w, 0.33 * w)]:
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    out = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    out.putalpha(im.resize((size, size), Image.LANCZOS))
    return out


def save(im: Image.Image, path: Path, rgb: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    (im.convert("RGB") if rgb else im).save(path, optimize=True)


def edge_colour(im: Image.Image) -> tuple[int, int, int]:
    a = np.asarray(im.convert("RGB"), dtype=np.float64)
    ring = np.concatenate([a[:8].reshape(-1, 3), a[-8:].reshape(-1, 3), a[:, :8].reshape(-1, 3), a[:, -8:].reshape(-1, 3)])
    return tuple(int(v) for v in ring.mean(axis=0))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview-dir", type=Path)
    args = ap.parse_args()

    src = np.asarray(Image.open(SOURCE).convert("RGB"), dtype=np.float64)
    clean = clean_source(src)
    clean_img = to_img(clean)
    ext_img = to_img(extend(clean))

    res = ROOT / "android" / "app" / "src" / "main" / "res"
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}

    # In-app logo: the logo with its own background, faded edges (LuxeTivooLogo shows it).
    logo = faded_logo(clean_img)
    save(logo, ROOT / "assets" / "branding" / "tivoo_logo.png")
    save(logo, ROOT / "branding" / "tivoo_logo_faded.png")

    # Android adaptive icon (Android 8+): 108dp layers, of which only the middle 72dp shows and
    # the middle 66dp circle is never cut, so the wide logo spans about 60% of the layer. The
    # whole picture is the background layer; the foreground is empty.
    for name, k in densities.items():
        px = round(108 * k)
        save(square_icon(ext_img, px, 0.60), res / f"mipmap-{name}" / "ic_launcher_background.png", rgb=True)
        save(Image.new("RGBA", (px, px), (0, 0, 0, 0)), res / f"mipmap-{name}" / "ic_launcher_foreground.png")
        lp = round(48 * k)  # legacy icons (before Android 8)
        save(rounded(square_icon(ext_img, lp * 4, 0.84), 0.18).resize((lp, lp), Image.LANCZOS), res / f"mipmap-{name}" / "ic_launcher.png")
        save(circle(square_icon(ext_img, lp * 4, 0.74)).resize((lp, lp), Image.LANCZOS), res / f"mipmap-{name}" / "ic_launcher_round.png")
        save(crown_silhouette(round(24 * k)), res / f"drawable-{name}" / "ic_stat_tivoo.png")
    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@mipmap/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        "</adaptive-icon>\n"
    )
    (anydpi / "ic_launcher.xml").write_text(adaptive)
    (anydpi / "ic_launcher_round.xml").write_text(adaptive)

    # Splash before Android 12: the faded logo, 260dp wide, centred on the splash colour.
    save(logo.resize((1040, round(logo.height * 1040 / logo.width)), Image.LANCZOS), res / "drawable-xxxhdpi" / "splash_logo.png")
    # Android 12+: a 288dp square whose middle 192dp circle shows.
    save(square_icon(ext_img, 1152, 0.56), res / "drawable-xxxhdpi" / "splash_icon.png", rgb=True)
    splash_rgb = edge_colour(square_icon(ext_img, 1152, 0.84))

    # iOS app icon: every size listed in Contents.json, square, no transparency.
    master = square_icon(ext_img, 1024, 0.84)
    ios = ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for entry in json.loads((ios / "Contents.json").read_text())["images"]:
        fn = entry.get("filename")
        if fn:
            px = round(float(entry["size"].split("x")[0]) * float(entry["scale"].rstrip("x")))
            save(master.resize((px, px), Image.LANCZOS), ios / fn, rgb=True)

    # Web (tab icons).
    web = ROOT / "web"
    if web.exists():
        save(master.resize((192, 192), Image.LANCZOS), web / "icons" / "Icon-192.png", rgb=True)
        save(master.resize((512, 512), Image.LANCZOS), web / "icons" / "Icon-512.png", rgb=True)
        maskable = square_icon(ext_img, 512, 0.62)
        save(maskable.resize((192, 192), Image.LANCZOS), web / "icons" / "Icon-maskable-192.png", rgb=True)
        save(maskable, web / "icons" / "Icon-maskable-512.png", rgb=True)
        save(master.resize((64, 64), Image.LANCZOS), web / "favicon.png", rgb=True)

    # Play Store: 512 icon, 1024 master, and the 1024 x 500 banner with the full design.
    store = ROOT / "branding" / "store"
    save(master.resize((512, 512), Image.LANCZOS), store / "play_icon_512.png", rgb=True)
    save(master, store / "app_icon_1024.png", rgb=True)
    full_ext = to_img(extend(src))
    band_h = 760
    band_w = round(band_h * 1024 / 500)
    cx, top = 627 + PAD, 285 + PAD
    banner = full_ext.crop((cx - band_w // 2, top, cx + band_w // 2, top + band_h)).resize((1024, 500), Image.LANCZOS)
    save(banner, store / "feature_graphic_1024x500.png", rgb=True)

    (ROOT / "branding" / "splash_colour.txt").write_text("#%02X%02X%02X\n" % splash_rgb)
    print("splash colour #%02X%02X%02X" % splash_rgb, "logo", logo.size)

    if args.preview_dir:
        p = args.preview_dir
        p.mkdir(parents=True, exist_ok=True)
        clean_img.save(p / "clean.png")
        for name, colour in [("app_bg", (8, 7, 26)), ("grey", (128, 128, 128))]:
            c = Image.new("RGBA", logo.size, colour + (255,))
            c.alpha_composite(logo)
            c.convert("RGB").save(p / f"logo_on_{name}.png")
        sheet = Image.new("RGB", (1500, 600), (43, 43, 48))
        x = 20
        for im, px in [(rounded(master, 0.22), 320), (circle(square_icon(ext_img, 1024, 0.6)), 320), (rounded(master, 0.22), 144), (circle(square_icon(ext_img, 1024, 0.6)), 96), (rounded(master, 0.22), 48)]:
            t = im.resize((px, px), Image.LANCZOS)
            sheet.paste(t, (x, 20 + (320 - px) // 2), t)
            x += px + 30
        crown = crown_silhouette(96)
        sheet.paste(crown, (x + 10, 132), crown)
        sheet.paste(banner.resize((512, 250), Image.LANCZOS), (20, 350))
        sheet.save(p / "icon_sheet.png")


if __name__ == "__main__":
    main()
