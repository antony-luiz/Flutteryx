"""Renders the Flutteryx logo in the app's design tokens (see DESIGN.md).

    python tool/make_icon.py

Writes branding/ (svg, 1024/256 png, .ico), assets/branding/ (icon and the
light badge used in the title bar) and windows/runner/resources/app_icon.ico.
"""
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

# Design tokens (DESIGN.md)
BG = '#0c0d0f'
BORDER = '#24262b'
TEXT = '#e7e8ea'
TEXT_SECONDARY = '#b4b8bf'
ACCENT = '#51cade'          # oklch(0.78 0.11 210)
ACCENT_ON_LIGHT = '#1f8fa6'  # same hue, darker for light backgrounds

# Geometry (1024 grid, same as the original mark)
LONG = ((322, 322), (702, 702))
SHORT = ((702, 322), (540, 484))
DOT = ((330, 694), 75)
STROKE = 150


def svg(bg, long_c, short_c, dot_c, ring=None):
    ring_el = (
        f'<rect x="8" y="8" width="1008" height="1008" rx="216" fill="none" '
        f'stroke="{ring}" stroke-width="16"/>' if ring else ''
    )
    (x1, y1), (x2, y2) = LONG
    (a1, b1), (a2, b2) = SHORT
    (cx, cy), r = DOT
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">\n'
        f'<rect width="1024" height="1024" rx="224" fill="{bg}"/>\n{ring_el}\n'
        f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{long_c}" stroke-width="{STROKE}" stroke-linecap="round"/>\n'
        f'<line x1="{a1}" y1="{b1}" x2="{a2}" y2="{b2}" stroke="{short_c}" stroke-width="{STROKE}" stroke-linecap="round"/>\n'
        f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{dot_c}"/>\n</svg>\n'
    )


def render(size, bg, long_c, short_c, dot_c, ring=None):
    ss = 4  # supersampling
    s = 1024 * ss
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, s - 1, s - 1), radius=224 * ss, fill=bg)
    if ring:
        w = 16 * ss
        d.rounded_rectangle((w // 2, w // 2, s - 1 - w // 2, s - 1 - w // 2),
                            radius=216 * ss, outline=ring, width=w)

    def line(p, q, col):
        p = (p[0] * ss, p[1] * ss)
        q = (q[0] * ss, q[1] * ss)
        w = STROKE * ss
        d.line((p, q), fill=col, width=w)
        for (x, y) in (p, q):
            d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=col)

    line(*LONG, long_c)
    line(*SHORT, short_c)
    (cx, cy), r = DOT
    d.ellipse(((cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss), fill=dot_c)
    return img.resize((size, size), Image.LANCZOS)


def make_splash(icon1024, text='Abrindo…', name='splash.bmp'):
    """Native splash (windows/runner/resources/splash.bmp, splash_en.bmp in
    English), 2x for HiDPI: dark card, logo, name and a loading line, in the
    design tokens. The runner picks the one of the app's language."""
    from PIL import ImageFont
    w, h = 840, 520  # shown at 420x260 (scaled by DPI)
    img = Image.new('RGB', (w, h), BG)
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, w - 1, h - 1), outline=BORDER, width=2)
    logo = icon1024.resize((176, 176), Image.LANCZOS)
    img.paste(logo, ((w - 176) // 2, 96), logo)
    fonts = Path('C:/Windows/Fonts')
    title = ImageFont.truetype(str(fonts / 'seguisb.ttf'), 52)
    small = ImageFont.truetype(str(fonts / 'segoeui.ttf'), 26)
    def centered(text, y, font, fill):
        tw = d.textlength(text, font=font)
        d.text(((w - tw) / 2, y), text, font=font, fill=fill)
    centered('Flutteryx', 300, title, TEXT)
    centered(text, 378, small, '#7a7f88')
    # Accent progress hint.
    d.rounded_rectangle((w // 2 - 120, 440, w // 2 + 120, 446), radius=3, fill='#1f2125')
    d.rounded_rectangle((w // 2 - 120, 440, w // 2 - 20, 446), radius=3, fill=ACCENT)
    img.save(ROOT / 'windows/runner/resources' / name)


def main():
    dark = (BG, TEXT, TEXT_SECONDARY, ACCENT, BORDER)
    light = ('#e7e8ea', BG, '#3a3d44', ACCENT_ON_LIGHT, None)

    (ROOT / 'branding').mkdir(exist_ok=True)
    (ROOT / 'assets/branding').mkdir(parents=True, exist_ok=True)
    s = svg(*dark)
    (ROOT / 'branding/flutteryx_icon.svg').write_text(s, encoding='utf-8')
    (ROOT / 'assets/branding/flutteryx_icon.svg').write_text(s, encoding='utf-8')
    (ROOT / 'assets/branding/flutteryx_badge.svg').write_text(svg(*light), encoding='utf-8')

    big = render(1024, *dark)
    big.save(ROOT / 'branding/flutteryx_icon_1024.png')
    render(256, *dark).save(ROOT / 'branding/flutteryx_icon_256.png')
    render(256, *dark).save(ROOT / 'assets/branding/flutteryx_icon_256.png')
    render(128, *light).save(ROOT / 'assets/branding/flutteryx_badge_128.png')

    make_splash(big)
    make_splash(big, 'Opening…', 'splash_en.bmp')

    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    for out in ('branding/flutteryx.ico', 'windows/runner/resources/app_icon.ico'):
        render(256, *dark).save(ROOT / out, sizes=sizes)
    print('ok')


if __name__ == '__main__':
    main()
