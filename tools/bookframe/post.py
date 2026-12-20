import io
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))
PREFIX = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'render')
OUT_DIR = os.path.dirname(os.path.abspath(PREFIX))
OUT_W, OUT_H = 300, 398
KEY = (0.0, 1.0, 0.0)

a = Image.open(PREFIX + '-a.png').convert('RGBA')
b = Image.open(PREFIX + '-b.png').convert('L')
w, h = a.size

silhouette = a.getchannel('A').point(lambda v: 255 if v >= 128 else 0)
shadow = ImageChops.offset(silhouette.filter(ImageFilter.GaussianBlur(48)), 6, 10)
shadow = shadow.point(lambda v: int(v * 0.80))
paper = Image.new('RGB', (w, h), 'white')
paper.paste(Image.new('RGB', (w, h), (0, 0, 0)), (0, 0), shadow)
paper.paste(a.convert('RGB'), (0, 0), a.getchannel('A'))
base = list(paper.getdata())
mask = list(b.resize((w, h)).getdata())

color = []
for (r, g, bl), m8 in zip(base, mask):
    m = m8 / 255.0
    if m >= 0.995:
        color.append((0.30, 0.30, 0.30))
        continue
    inv = 1.0 - m
    color.append(tuple(
        max(0.0, min(1.0, (ch / 255.0 - m * k) / inv)) for ch, k in zip((r, g, bl), KEY)
    ))

alpha = [1.0 - m / 255.0 for m in mask]
small_a = Image.new('L', (w, h))
small_a.putdata([int(round(x * 255)) for x in alpha])
small_a = small_a.resize((OUT_W, OUT_H), Image.LANCZOS)

pre = Image.new('RGB', (w, h))
pre.putdata([tuple(int(round(c * 255 * al)) for c in col) for col, al in zip(color, alpha)])
pre = pre.resize((OUT_W, OUT_H), Image.LANCZOS)

pa = list(small_a.getdata())
pp = list(pre.getdata())
rgb = []
for al, (r, g, bl) in zip(pa, pp):
    if al < 2:
        rgb.append((255, 255, 255))
    else:
        rgb.append(tuple(min(255, int(round(v * 255 / al))) for v in (r, g, bl)))

lum = Image.new('L', (OUT_W, OUT_H))
lum.putdata([int(round(0.299 * r + 0.587 * g + 0.114 * bl)) for r, g, bl in rgb])
frame = Image.composite(lum, Image.new('L', (OUT_W, OUT_H), 255), small_a)

hole = small_a.point(lambda v: 255 if v < 128 else 0).getbbox()
ImageDraw.Draw(frame).rectangle(hole, fill=255)
book_mask = a.getchannel('A').resize((OUT_W, OUT_H), Image.LANCZOS)
dark = Image.composite(frame, ImageOps.invert(frame), book_mask)
ImageDraw.Draw(dark).rectangle(hole, fill=0)
book = a.getchannel('A').point(lambda v: 255 if v >= 128 else 0).resize((OUT_W, OUT_H)).getbbox()
print('HOLE', hole, 'BOOK', book)
ratios = [hole[i] / (OUT_W if i % 2 == 0 else OUT_H) for i in range(4)]
print('WINDOW', [round(v, 4) for v in ratios])

lp = lum.load()
book_a = a.getchannel('A').point(lambda v: 255 if v >= 128 else 0).resize((OUT_W, OUT_H), Image.BOX)
bp = book_a.load()
rows = []
for y in range(OUT_H):
    xs = [x for x in range(hole[0]) if bp[x, y] > 128 and lp[x, y] < 170]
    if xs:
        rows.append((y, min(xs), max(xs), (min(xs) + max(xs)) / 2))
mid = [r for r in rows if 0.2 * OUT_H < r[0] < 0.8 * OUT_H]
my = sum(r[0] for r in mid) / len(mid)
mc = sum(r[3] for r in mid) / len(mid)
slope_px = sum((r[0] - my) * (r[3] - mc) for r in mid) / sum((r[0] - my) ** 2 for r in mid)
center0 = (mc + slope_px * (OUT_H / 2 - my)) / OUT_W
spine = round(center0, 4)
slope = round(slope_px * OUT_H / OUT_W, 4)
print('SPINE %.4f (px %.1f) SLOPE %.4f' % (spine, center0 * OUT_W, slope))

quad = small_a.load()
top_rows = [y for y in range(OUT_H) if any(quad[x, y] < 128 for x in range(OUT_W))]
yt, yb = top_rows[0], top_rows[-1]
tw = [x for x in range(OUT_W) if quad[x, yt] < 128]
bw = [x for x in range(OUT_W) if quad[x, yb] < 128]
print('QUAD top %d..%d (%d)  bottom %d..%d (%d)' % (tw[0], tw[-1], tw[-1] - tw[0], bw[0], bw[-1], bw[-1] - bw[0]))
frame.save(os.path.join(OUT_DIR, 'frame-ltr.png'))
rtl = ImageOps.mirror(frame)
rtl.save(os.path.join(OUT_DIR, 'frame-rtl.png'))
dark_rtl = ImageOps.mirror(dark)
dark.save(os.path.join(OUT_DIR, 'frame-dark-ltr.png'))
dark_rtl.save(os.path.join(OUT_DIR, 'frame-dark-rtl.png'))

lines = [
    'local Frame = {}',
    '',
    'Frame.W = %d' % OUT_W,
    'Frame.H = %d' % OUT_H,
    'Frame.WINDOW = { %.4f, %.4f, %.4f, %.4f }' % tuple(ratios),
    'Frame.SPINE = %.4f' % spine,
    'Frame.SPINE_SLOPE = %.4f' % slope,
    '',
]
for name, im in (('LTR', frame), ('RTL', rtl), ('DARK_LTR', dark), ('DARK_RTL', dark_rtl)):
    buf = io.BytesIO()
    im.save(buf, 'PNG', optimize=True)
    hexs = buf.getvalue().hex()
    lines.append('Frame.%s = [[' % name)
    lines += [hexs[i:i + 96] for i in range(0, len(hexs), 96)]
    lines += [']]', '']
lines.append('return Frame')
open(os.path.join(HERE, '..', '..', 'src', 'views', 'bookframe.lua'), 'w').write('\n'.join(lines) + '\n')
print('saved', frame.mode, frame.size, 'spine', spine)
