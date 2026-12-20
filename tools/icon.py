"""Draw the app icon: a book with a globe in the corner.

Scale 4 draws oversized, then the result is thresholded down to the 96x96
1-bit PNG the packer turns into the Ink App grid icon.
"""
from PIL import Image, ImageDraw

SIZE = 96
SCALE = 4
W = SIZE * SCALE


def draw():
    im = Image.new('L', (W, W), 255)
    d = ImageDraw.Draw(im)

    def box(x0, y0, x1, y1, width, radius=0, fill=None):
        d.rounded_rectangle(
            (x0 * SCALE, y0 * SCALE, x1 * SCALE, y1 * SCALE),
            radius=radius * SCALE,
            outline=0,
            width=width * SCALE,
            fill=fill,
        )

    def line(coords, width):
        d.line([(x * SCALE, y * SCALE) for x, y in coords], fill=0, width=width * SCALE)

    def ellipse(x0, y0, x1, y1, width, fill=None):
        d.ellipse(
            (x0 * SCALE, y0 * SCALE, x1 * SCALE, y1 * SCALE),
            outline=0,
            width=width * SCALE,
            fill=fill,
        )

    box(7, 14, 60, 82, 4, radius=3)
    line([(18, 14), (18, 82)], 3)
    for y in (26, 37, 48, 59):
        line([(27, y), (50, y)], 2)

    ellipse(52, 48, 90, 86, 5, fill=255)
    ellipse(52, 48, 90, 86, 3)
    ellipse(62, 48, 80, 86, 2)
    line([(53, 67), (89, 67)], 2)
    line([(57, 57), (85, 57)], 2)
    line([(57, 77), (85, 77)], 2)

    return im.resize((SIZE, SIZE), Image.LANCZOS).point(lambda v: 0 if v < 140 else 255).convert('1')


if __name__ == '__main__':
    draw().save('icon.png')
    print('wrote icon.png')
