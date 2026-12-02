#!/usr/bin/env python3
"""Render the Finder background for the P1100 Utility Driver disk image."""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
WIDTH, HEIGHT = 700, 420
PANEL_WIDTH = 296
FONT = '/System/Library/Fonts/HelveticaNeue.ttc'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=ROOT / 'packaging/dmg-background.png')
    out = parser.parse_args().out

    scale = 2
    image = Image.new('RGB', (WIDTH * scale, HEIGHT * scale), '#f6f5ef')
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, PANEL_WIDTH * scale - 1, HEIGHT * scale), fill='#203e38')

    def text(x, y, label, size, color, *, bold=False, anchor='lt'):
        font = ImageFont.truetype(FONT, size * scale, index=int(bold))
        draw.text((x * scale, y * scale), label, font=font, fill=color, anchor=anchor)

    text(32, 35, 'P1100', 58, '#f8f7ef', bold=True)
    text(34, 91, 'Utility Driver', 29, '#f8f7ef')
    text(34, 135, 'For HP LaserJet Professional', 15, '#cee0d2')
    text(34, 155, 'P1100-series printers', 15, '#cee0d2')

    with Image.open(ROOT / 'assets/p1102-photo.webp') as photo:
        printer = photo.crop(photo.getbbox())
    printer.thumbnail((232 * scale, 172 * scale), Image.Resampling.LANCZOS)
    image.paste(printer, ((PANEL_WIDTH * scale - printer.width) // 2, 187 * scale), printer)

    draw.line((34 * scale, 371 * scale, 262 * scale, 371 * scale), fill='#607d70', width=scale)
    text(34, 385, 'Apple Silicon  ·  macOS 13+', 13, '#cee0d2')

    center = (PANEL_WIDTH + WIDTH) // 2
    text(center, 37, 'Install the driver', 24, '#203e38', bold=True, anchor='mt')
    text(center, 69, 'Double-click the package below.', 14, '#42594f', anchor='mt')
    draw.line((330 * scale, 234 * scale, 666 * scale, 234 * scale), fill='#cdd6ca', width=scale)
    text(center, 253, 'Documentation', 15, '#203e38', bold=True, anchor='mt')

    # Finder displays the backdrop at 1x. Supersampling keeps the artwork and lettering sharp.
    out.parent.mkdir(parents=True, exist_ok=True)
    image.resize((WIDTH, HEIGHT), Image.Resampling.LANCZOS).save(out)
    print(out)


if __name__ == '__main__':
    main()
