"""Draw the 1200x630 Open Graph card for the landing page.

Rendered at 2x and downsampled for clean type. Uses the same e-ink palette and
library screenshot as the site.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'site' / 'og-banner.png'
SCREENSHOT = ROOT / 'screenshots' / '10-list-covers.png'
ICON = ROOT / 'icon.png'

W, H = 1200, 630
S = 2

PAPER = (245, 241, 232)
INK = (18, 18, 16)
MUTED = (57, 54, 47)
WHITE = (255, 255, 255)

SERIF_BOLD = '/usr/share/fonts/truetype/noto/NotoSerif-Bold.ttf'
SERIF_ITALIC = '/usr/share/fonts/truetype/noto/NotoSerif-Italic.ttf'
SANS = '/usr/share/fonts/truetype/lato/Lato-Regular.ttf'
SANS_BOLD = '/usr/share/fonts/truetype/lato/Lato-Bold.ttf'
MONO = '/usr/share/fonts/truetype/noto/NotoSansMono-Bold.ttf'


def font(path, size):
    return ImageFont.truetype(path, round(size * S))


def track(draw, x, y, text, fnt, fill, spacing=0, anchor='ls'):
    cursor = x * S
    for ch in text:
        draw.text((cursor, y * S), ch, font=fnt, fill=fill, anchor=anchor)
        cursor += draw.textlength(ch, font=fnt) + spacing * S
    return cursor / S


def halftone(draw, cx, cy, radius):
    step = 14
    r_max = math.hypot(radius, radius)
    for gy in range(round(cy - radius), round(cy + radius) + 1, step):
        for gx in range(round(cx - radius), round(cx + radius) + 1, step):
            d = math.hypot(gx - cx, gy - cy)
            if d > radius:
                continue
            t = d / r_max
            r = 3.1 * (1 - t) ** 1.15 + 0.55
            draw.ellipse(
                ((gx - r) * S, (gy - r) * S, (gx + r) * S, (gy + r) * S),
                fill=INK,
            )


def draw_banner():
    canvas = Image.new('RGB', (W * S, H * S), PAPER)
    draw = ImageDraw.Draw(canvas)

    device_x, device_y = 826, 57
    device_w, device_h = 324, 516
    halftone(draw, device_x + device_w // 2 + 10, device_y + device_h // 2, 262)

    shadow = (device_x + 10, device_y + 10, device_x + device_w + 10, device_y + device_h + 10)
    draw.rounded_rectangle(
        tuple(v * S for v in shadow), radius=22 * S, fill=INK
    )
    draw.rounded_rectangle(
        (device_x * S, device_y * S, (device_x + device_w) * S, (device_y + device_h) * S),
        radius=22 * S,
        fill=INK,
    )
    bezel = (device_x + 8, device_y + 8, device_x + device_w - 8, device_y + device_h - 8)
    draw.rounded_rectangle(tuple(v * S for v in bezel), radius=15 * S, fill=WHITE)

    screen_w, screen_h = 288, 480
    screen_x = device_x + (device_w - screen_w) // 2
    screen_y = device_y + (device_h - screen_h) // 2
    draw.rounded_rectangle(
        ((screen_x - 3) * S, (screen_y - 3) * S, (screen_x + screen_w + 3) * S, (screen_y + screen_h + 3) * S),
        radius=4 * S,
        fill=INK,
    )
    shot = Image.open(SCREENSHOT).convert('L').resize((screen_w * S, screen_h * S), Image.LANCZOS)
    canvas.paste(Image.merge('RGB', (shot, shot, shot)), (screen_x * S, screen_y * S))

    draw.rounded_rectangle((68 * S, 59 * S, 118 * S, 109 * S), radius=9 * S, fill=INK)
    icon = Image.open(ICON).convert('L').point(lambda v: 255 if v > 160 else 0)
    inv = Image.new('RGB', (96, 96), PAPER)
    inv_mask = icon.point(lambda v: 255 if v < 128 else 0).resize((42 * S, 42 * S), Image.NEAREST)
    canvas.paste(inv.resize((42 * S, 42 * S), Image.NEAREST), (72 * S, 63 * S), inv_mask)
    track(draw, 136, 91, 'OPDS BROWSER', font(MONO, 22), INK, spacing=3.4)

    draw.rectangle((68 * S, 148 * S, 82 * S, 162 * S), fill=INK)
    track(draw, 96, 162, 'INKAPP  ·  XTEINK X4 PRO', font(MONO, 17), INK, spacing=2.6)

    draw.text((68 * S, 254 * S), 'Your whole library,', font=font(SERIF_BOLD, 70), fill=INK, anchor='ls')
    draw.text((68 * S, 334 * S), 'on e-ink.', font=font(SERIF_ITALIC, 70), fill=INK, anchor='ls')

    body = font(SANS, 25)
    draw.text(
        (68 * S, 392 * S),
        'Browse, search and download books from your OPDS',
        font=body,
        fill=MUTED,
        anchor='ls',
    )
    draw.text(
        (68 * S, 425 * S),
        'catalogs — straight to your e-reader.',
        font=body,
        fill=MUTED,
        anchor='ls',
    )

    pills = ['CALIBRE-WEB', 'PROJECT GUTENBERG', '24 LANGUAGES']
    pill_font = font(MONO, 13)
    px, py, ph = 68, 461, 34
    for label in pills:
        tw = sum(draw.textlength(ch, font=pill_font) for ch in label) / S + (len(label) - 1) * 1.1
        pw = tw + 28
        draw.rounded_rectangle(
            (px * S, py * S, (px + pw) * S, (py + ph) * S),
            radius=17 * S,
            outline=INK,
            width=2 * S,
        )
        track(draw, px + 14, py + 22, label, pill_font, INK, spacing=1.1)
        px += pw + 10

    button_y, button_h = 527, 48
    button_text = 'Try the live demo →'
    bf = font(SANS_BOLD, 20)
    button_w = draw.textlength(button_text, font=bf) / S + 44
    draw.rounded_rectangle(
        (68 * S, button_y * S, (68 + button_w) * S, (button_y + button_h) * S),
        radius=button_h * S // 2,
        fill=INK,
    )
    draw.text(
        ((68 + button_w / 2) * S, (button_y + button_h / 2 + 1) * S),
        button_text,
        font=bf,
        fill=WHITE,
        anchor='mm',
    )
    draw.text(
        ((68 + button_w + 18) * S, (button_y + button_h / 2 + 1) * S),
        'dylanlangston.github.io/opds-browser',
        font=font(MONO, 15),
        fill=INK,
        anchor='lm',
    )

    return canvas.resize((W, H), Image.LANCZOS)


if __name__ == '__main__':
    OUT.parent.mkdir(parents=True, exist_ok=True)
    draw_banner().save(OUT, optimize=True)
    print(f'wrote {OUT.relative_to(ROOT)} ({OUT.stat().st_size} bytes)')
