#!/usr/bin/env python3
"""Bake the new TITLE label from bundled OFL fonts; no original pixels are copied."""
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1] / "aquarium-godot" / "installation"
SCALE = 4
SIZE = (201, 124)  # Room for the halo above and below the text.
TOP_PAD = 12  # Keep in sync with the draw offset in mod_title_button.gd.
RIGHT = 175


def mask(label, filename, width, height, weight=None):
    font = ImageFont.truetype(str(ROOT / "fonts" / filename), 58 * SCALE)
    if weight is not None:
        font.set_variation_by_axes([
            weight if axis["name"].lower() == b"weight" else axis["default"]
            for axis in font.get_variation_axes()
        ])
    x, y, x2, y2 = font.getbbox(label)
    bitmap = Image.new("L", (x2 - x + 16, y2 - y + 16))
    ImageDraw.Draw(bitmap).text((8 - x, 8 - y), label, fill=255, font=font)
    return bitmap.crop(bitmap.getbbox()).resize((width * SCALE, height * SCALE), Image.Resampling.LANCZOS)


def make_label():
    ink = Image.new("L", tuple(n * SCALE for n in SIZE))
    # TITLE OFF/ON: 28–30px uppercase ink, 15–17px kana, 44px row step
    # and a common right edge 26–27px from the end of the BONUS atlas cell.
    for name, face, weight, y, w, h in [
        ("MOD", "Fredoka.ttf", 700, 18, 99, 30),
        ("モッド", "GenJyuuGothic-P-Heavy.ttf", None, 63, 54, 17),
    ]:
        ink.paste(mask(name, face, w, h, weight), ((RIGHT - w) * SCALE, (y + TOP_PAD) * SCALE))
    # Native OFF/ON use the same white glow, not a hard solid stroke.
    # Match the falloff measured on BONUS and END, including their softer rim.
    rim = ink.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(0.65 * SCALE))
    bloom = ink.filter(ImageFilter.MaxFilter(57)).filter(ImageFilter.GaussianBlur(6.5 * SCALE))
    halo = ImageChops.screen(rim, bloom)
    for suffix, fill in [("off", (245, 135, 170)), ("on", (85, 180, 231))]:
        sprite = Image.new("RGBA", ink.size, (255, 255, 255, 255))
        sprite.putalpha(halo)
        color = Image.new("RGBA", ink.size, (*fill, 255))
        color.putalpha(ink)
        sprite.alpha_composite(color)
        sprite.resize(SIZE, Image.Resampling.LANCZOS).save(ROOT / "original_art" / f"mod_title_{suffix}.png")


if __name__ == "__main__":
    make_label()
