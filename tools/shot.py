import io
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from harness import Host
from PIL import Image
from demo import (
    BOOK_URL,
    EPUB_URL,
    OSD_URL,
    ROOT_URL,
    SEARCH_URL,
    SHELF_URL,
    catalog,
    fixture,
    seeded,
    workdir,
)

SHOTS = ROOT / 'screenshots'
LIB_URL = 'https://calibre.example.com/opds/'


def main():
    subprocess.run([sys.executable, str(ROOT / 'bundle.py')], check=True)
    SHOTS.mkdir(exist_ok=True)
    payload = b'PK\x03\x04' + b'epub ' * 4000
    routes = {
        ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
        SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
        BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
        OSD_URL: (200, fixture('osd_books.xml'), {}),
        SEARCH_URL: (200, fixture('library.opds'), {}),
        EPUB_URL: (200, payload, {}),
    }
    host = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog(routes))

    def shot(name, h=None):
        path = (h or host).screenshot(SHOTS / name)
        print('shot', path)

    shot('01-home.png')
    host.tap_label('Gutenberg')
    shot('02-catalog.png')
    host.tap_label('Popular')
    shot('03-shelf.png')
    host.tap_label("Alice's Adventures in Wonderland")
    shot('04-book-page.png')
    host.tap_label("Alice's Adventures in Wonderland")
    shot('05-book-detail.png')
    host.tap_label('Download')
    host.advance(800)
    host.draw()
    shot('06-downloaded.png')
    host.key('back')
    host.key('back')
    host.tap_label('Book, author, subject…')
    host.type_text('alice')
    shot('07-search-results.png')
    host.key('back')
    host.tap_label('Settings')
    shot('08-settings.png')
    host.tap_label('Edit')
    shot('09-source-editor.png')

    lib = Host(ROOT, workdir(seeded('Calibre', LIB_URL)), net=catalog({LIB_URL: (200, fixture('library.opds'), {})}))
    lib.tap_label('Calibre')
    shot('10-list-covers.png', lib)

    dark = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), dark=True, net=catalog(routes))
    dark.tap_label('Gutenberg')
    shot('11-dark-mode.png', dark)

    tr = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), locale='tr', net=catalog(routes))
    tr.tap_label('Gutenberg')
    shot('12-turkish.png', tr)

    ar = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), locale='ar', net=catalog(routes))
    ar.tap_label('Gutenberg')
    shot('15-arabic.png', ar)

    def sample(fmt, seed):
        im = Image.new('L', (60, 80))
        px = im.load()
        for y in range(80):
            for x in range(60):
                px[x, y] = (x * (4 + seed) + y * (3 + seed * 2)) % 256
        buf = io.BytesIO()
        im.save(buf, fmt)
        return buf.getvalue()

    mixed_routes, entries = {}, []
    for i, (title, name, fmt) in enumerate(
        [('JPEG cover', 'a.jpg', 'JPEG'), ('PNG cover', 'b.png', 'PNG'), ('BMP cover', 'c.bmp', 'BMP'),
         ('GIF cover', 'd.gif', 'GIF'), ('WebP cover', 'e.webp', 'WEBP')], 1
    ):
        url = f'https://covers.example.com/{name}'
        mixed_routes[url] = (200, sample(fmt, i), {})
        entries.append(
            f'<entry><title>{title}</title>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            f'href="https://books.example.com/{i}.epub"/>'
            f'<link rel="http://opds-spec.org/image" type="image/jpeg" href="{url}"/></entry>'
        )
    mixed_routes[ROOT_URL] = (200, ('<feed><title>Cover formats</title>' + ''.join(entries) + '</feed>').encode(), {})
    formats = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog(mixed_routes))
    formats.tap_label('Gutenberg')
    shot('16-cover-formats.png', formats)

    marq = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog({ROOT_URL: (200, fixture('marquee.opds'), {})}))
    marq.tap_label('Gutenberg')
    long = [t for t in marq.texts() if t.endswith('…') and t != 'Book, author, subject…']
    if long:
        marq.long_press_label(long[0])
        for _ in range(8):
            marq.advance(400)
        marq.draw()
        shot('13-marquee-a.png', marq)
        for _ in range(12):
            marq.advance(400)
        marq.draw()
        shot('14-marquee-b.png', marq)


if __name__ == '__main__':
    main()
