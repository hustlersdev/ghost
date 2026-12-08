"""Draws the GHOST wordmark and icon.

The wordmark sets "GH" in white and "OST" in black on a rounded box in the game's own gold, on a black ground or a clear one. The
icon squeezes that into "G" and a boxed "H" on a black rounded square, which still reads at minimap size. Every
size is drawn from the same measurements, and the SVG copies use the same positions with the text set in Arial
Bold, so they match the PNGs wherever that font exists.

Run it from anywhere with Python and Pillow on a Windows machine, since it reads Arial Bold from the system fonts:
    python docs/brand/make_logo.py
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
FONT = "C:/Windows/Fonts/arialbd.ttf"
GOLD, BLACK, WHITE = (255, 209, 0, 255), (0, 0, 0, 255), (255, 255, 255, 255)


def wordmark(height, ground):
    """Returns the wordmark as an image `height` pixels tall, with `ground` as the background colour or None."""
    size = int(height * 0.62)
    font = ImageFont.truetype(FONT, size)
    pad, gap, box_pad = int(height * 0.16), int(height * 0.035), int(height * 0.07)
    left = font.getbbox("GH")
    right = font.getbbox("OST")
    width = pad + (left[2] - left[0]) + gap + box_pad * 2 + (right[2] - right[0]) + pad
    img = Image.new("RGBA", (width, height), ground or (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    top = (height - (left[3] - left[1])) // 2 - left[1]
    d.text((pad - left[0], top), "GH", font=font, fill=WHITE if ground else BLACK)
    bx = pad + (left[2] - left[0]) + gap
    bh = int(height * 0.68)
    by = (height - bh) // 2
    d.rounded_rectangle((bx, by, bx + box_pad * 2 + (right[2] - right[0]), by + bh), radius=int(bh * 0.16), fill=GOLD)
    d.text((bx + box_pad - right[0], top), "OST", font=font, fill=BLACK)
    return img, dict(size=size, pad=pad, top=top, bx=bx, by=by, bw=box_pad * 2 + (right[2] - right[0]), bh=bh,
                     gx=pad - left[0], ox=bx + box_pad - right[0], width=width, rad=int(bh * 0.16))


def icon(px):
    """Returns the square icon `px` pixels wide: a white G and a boxed black H on a black rounded square."""
    s = px * 4
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, s - 1, s - 1), radius=int(s * 0.18), fill=BLACK)
    font = ImageFont.truetype(FONT, int(s * 0.52))
    g, h = font.getbbox("G"), font.getbbox("H")
    box_pad, gap = int(s * 0.045), int(s * 0.02)
    total = (g[2] - g[0]) + gap + box_pad * 2 + (h[2] - h[0])
    x = (s - total) // 2
    top = (s - (g[3] - g[1])) // 2 - g[1]
    d.text((x - g[0], top), "G", font=font, fill=WHITE)
    bx = x + (g[2] - g[0]) + gap
    bh = int(s * 0.56)
    d.rounded_rectangle((bx, (s - bh) // 2, bx + box_pad * 2 + (h[2] - h[0]), (s + bh) // 2), radius=int(bh * 0.16),
                        fill=GOLD)
    d.text((bx + box_pad - h[0], top), "H", font=font, fill=BLACK)
    return img.resize((px, px), Image.LANCZOS)


def wordmark_svg(m, height, ground):
    fill = "#fff" if ground else "#000"
    bg = f'<rect width="{m["width"]}" height="{height}" fill="#000"/>' if ground else ""
    base = m["top"] + m["size"] * 0.905
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {m["width"]} {height}" width="{m["width"]}" '
            f'height="{height}">{bg}<g font-family="Arial, Helvetica, sans-serif" font-weight="700" '
            f'font-size="{m["size"]}"><text x="{m["gx"]}" y="{base:.0f}" fill="{fill}">GH</text>'
            f'<rect x="{m["bx"]}" y="{m["by"]}" width="{m["bw"]}" height="{m["bh"]}" rx="{m["rad"]}" fill="#ffd100"/>'
            f'<text x="{m["ox"]}" y="{base:.0f}" fill="#000">OST</text></g></svg>\n')


def main():
    out = HERE
    for ground, name in ((BLACK, "ghost-logo"), (None, "ghost-logo-clear")):
        img, m = wordmark(200, ground)
        img.save(out / f"{name}.png")
        (out / f"{name}.svg").write_text(wordmark_svg(m, 200, ground), encoding="utf-8")
    for px in (512, 256, 64):
        icon(px).save(out / f"ghost-icon-{px}.png")
    # The game reads addon art as 32-bit TGA in power-of-two sizes; 64 px serves the addon list, the minimap
    # button and the guild window button.
    icon(64).save(out / "ghost-icon-64.tga")
    print("wrote", sorted(p.name for p in out.iterdir() if p.suffix in (".png", ".svg", ".tga")))


if __name__ == "__main__":
    main()
