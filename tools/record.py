import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from harness import FONT, HEIGHT, WIDTH, Host, paint
from demo import (
    BOOK_URL,
    EPUB_URL,
    OSD_URL,
    ROOT_URL,
    SEARCH_URL,
    SHELF_URL,
    WOLNE_URL,
    catalog,
    fixture,
    seeded,
    workdir,
)

OUT = ROOT / 'screenshots' / 'flows'


class Recorder:
    def __init__(self, host, scale=0.5, duration=650):
        self.host = host
        self.scale = scale
        self.duration = duration
        self.frames = []

    def snap(self):
        self.host.draw()
        im = paint(self.host, self.host.calls())
        size = (int(WIDTH * self.scale), int(HEIGHT * self.scale))
        self.frames.append(im.resize(size).convert('P', palette=Image.ADAPTIVE, colors=16))

    def save(self, name):
        OUT.mkdir(parents=True, exist_ok=True)
        path = OUT / name
        self.frames[0].save(path, save_all=True, append_images=self.frames[1:],
                            duration=self.duration, loop=0, optimize=True)
        print(f'{path}  ({len(self.frames)} frames, {path.stat().st_size // 1024} KB)')


def browse_flow():
    payload = b'PK\x03\x04' + b'epub ' * 4000
    routes = {
        ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
        SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
        BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
        EPUB_URL: (200, payload, {}),
    }
    host = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog(routes))
    rec = Recorder(host)
    rec.snap()
    host.tap_label('Gutenberg')
    rec.snap()
    host.tap_label('Popular')
    rec.snap()
    host.tap_label("Alice's Adventures in Wonderland")
    rec.snap()
    host.tap_label("Alice's Adventures in Wonderland")
    rec.snap()
    host.tap_label('Download')
    rec.snap()
    rec.save('01-browse-and-download.gif')


def search_flow():
    routes = {
        ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
        OSD_URL: (200, fixture('osd_books.xml'), {}),
        SEARCH_URL: (200, fixture('library.opds'), {}),
    }
    host = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog(routes))
    rec = Recorder(host)
    rec.snap()
    host.tap_label('Gutenberg')
    host.tap_label('Book, author, subject…')
    host.type_text('alice')
    host.texts()
    rec.snap()
    host.tap_label('Pride and Prejudice')
    rec.snap()
    rec.save('02-search.gif')


def marquee_flow():
    routes = {ROOT_URL: (200, fixture('marquee.opds'), {})}
    host = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog(routes))
    rec = Recorder(host, duration=120)
    host.tap_label('Gutenberg')
    long = [t for t in host.texts() if t.endswith('…') and t != 'Book, author, subject…']
    if not long:
        return
    host.long_press_label(long[0])
    for i in range(14):
        host.advance(400)
        host.draw()
        if i % 2 == 0:
            rec.snap()
    rec.save('03-marquee.gif')


def dark_flow():
    host = Host(ROOT, workdir(), net=catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}), dark=True)
    rec = Recorder(host)
    rec.snap()
    host.tap_label('Settings')
    rec.snap()
    host.key('back')
    rec.snap()
    rec.save('04-dark-mode.gif')


def sources_flow():
    stored = ('v=2\nactive=1\nfolder=Downloads\ns.1.name=Gutenberg\ns.1.url=' + ROOT_URL +
              '\ns.2.name=Wolne\ns.2.url=' + WOLNE_URL + '\n')
    routes = {
        ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
        WOLNE_URL: (200, fixture('wolne.opds'), {}),
    }
    host = Host(ROOT, workdir(stored), net=catalog(routes))
    rec = Recorder(host)
    rec.snap()
    host.tap_label('Gutenberg')
    rec.snap()
    host.tap_label('Popular')
    rec.snap()
    host.key('back')
    host.key('back')
    rec.snap()
    host.tap_label('Wolne')
    rec.snap()
    rec.save('05-multiple-sources.gif')


def scroll_flow():
    summary = ' '.join(f'line{i}' for i in range(400))
    feed = ('<feed><title>Long reads</title><entry><title>Long Book</title>'
            '<author><name>A. Author</name></author>'
            f'<content type="text">{summary}</content>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            'href="https://books.example.com/1.epub"/></entry></feed>').encode()
    host = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog({ROOT_URL: (200, feed, {})}))
    rec = Recorder(host)
    rec.snap()
    host.tap_label('Gutenberg')
    host.tap_label('Long Book')
    rec.snap()
    for _ in range(3):
        host.fire('pointer', 'down', 240, 600)
        host.fire('pointer', 'up', 240, 300, 'swipe')
        host.draw()
        rec.snap()
    rec.save('06-book-scroll.gif')


def paging_flow():
    parts = ['<feed><title>Long shelf</title>']
    for i in range(1, 61):
        parts.append(
            f'<entry><title>Book {i}</title><author><name>Author {i}</name></author>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            f'href="https://books.example.com/{i}.epub"/></entry>'
        )
    parts.append('</feed>')
    host = Host(
        ROOT,
        workdir(seeded('Gutenberg', ROOT_URL)),
        net=catalog({ROOT_URL: (200, ''.join(parts).encode(), {})}),
    )
    rec = Recorder(host)
    rec.snap()
    host.tap_label('Gutenberg')
    rec.snap()
    for dy in (-260, -260, 260):
        host.fire('pointer', 'down', 240, 500)
        host.fire('pointer', 'up', 240, 500 + dy, 'swipe')
        host.draw()
        rec.snap()
        host.advance(400)
        host.draw()
        rec.snap()
    rec.save('07-shelf-paging.gif')


def notification_flow():
    payload = b'PK\x03\x04' + b'epub ' * 4000
    routes = {
        ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
        SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
        BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
        EPUB_URL: (200, payload, {}),
    }
    host = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog(routes))
    rec = Recorder(host)
    rec.snap()
    host.tap_label('Gutenberg')
    host.tap_label('Popular')
    host.tap_label("Alice's Adventures in Wonderland")
    host.tap_label("Alice's Adventures in Wonderland")
    host.tap_label('Download')
    host.advance(360)
    rec.snap()
    host.tap_label('Saved')
    rec.snap()
    host.tap_label('Download')
    rec.snap()
    host.tap_label('Yes')
    host.advance(360)
    rec.snap()
    host.advance(3000)
    host.draw()
    rec.snap()
    rec.save('08-notification.gif')


def wrap_text(text, font, width):
    lines, line = [], ''
    for word in text.split():
        trial = (line + ' ' + word).strip()
        if line and font.getlength(trial) > width:
            lines.append(line)
            line = word
        else:
            line = trial
    if line:
        lines.append(line)
    return lines


def caption_card(title, body):
    im = Image.new('RGB', (240, 400), 'white')
    d = ImageDraw.Draw(im)
    ft = ImageFont.truetype(FONT, 24)
    fb = ImageFont.truetype(FONT, 14)
    y = 150
    for line in wrap_text(title, ft, 200):
        d.text((20, y), line, font=ft, fill=0)
        y += 30
    y += 6
    d.line((20, y, 220, y), fill=0, width=2)
    y += 12
    for line in wrap_text(body, fb, 200):
        d.text((20, y), line, font=fb, fill=0)
        y += 20
    return im


def build_demo(shots, name):
    palette = Image.new('P', (1, 1))
    palette.putpalette([v for i in range(256) for v in (i, i, i)])
    frames, durations = [], []

    def add(im, ms):
        frames.append(im.convert('L').quantize(palette=palette))
        durations.append(ms)

    for i, (title, body, im) in enumerate(shots):
        card = caption_card(title, body)
        if i:
            for t in (0.35, 0.7):
                add(Image.blend(shots[i - 1][2], card, t), 220)
        add(card, 1600)
        for t in (0.35, 0.7):
            add(Image.blend(card, im, t), 220)
        add(im, 3200)
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / name
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=durations,
                   loop=0, optimize=True)
    print(f'{path}  ({len(frames)} frames, {path.stat().st_size // 1024} KB)')


def demo_flow():
    lib_url = 'https://calibre.example.com/opds/'
    stored = ('v=2\nactive=1\nfolder=Downloads\ns.1.name=Gutenberg\ns.1.url=' + ROOT_URL +
              '\ns.2.name=My Library\ns.2.url=' + lib_url + '\n')
    payload = b'PK\x03\x04' + b'epub ' * 4000
    routes = {
        ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
        SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
        BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
        EPUB_URL: (200, payload, {}),
        OSD_URL: (200, fixture('osd_books.xml'), {}),
        SEARCH_URL: (200, fixture('library.opds'), {}),
        lib_url: (200, fixture('library.opds'), {}),
    }
    host = Host(ROOT, workdir(stored), net=catalog(routes))
    shots = []

    def snap(title, body, h=None):
        h = h or host
        shots.append((title, body, paint(h, h.calls()).resize((240, 400)).convert('RGB')))

    snap('Your libraries', 'Keep every catalog you read from in one place, and jump between them.')
    host.tap_label('Gutenberg')
    snap('Browse', 'Move through a catalog the same way you would on the server.')
    host.tap_label('Popular')
    snap('Long shelves', 'Alternating rows are easy to scan, and a swipe turns the page.')
    host.tap_label("Alice's Adventures in Wonderland")
    host.tap_label("Alice's Adventures in Wonderland")
    snap('A closer look', 'See the cover, title, author and blurb before you commit, with Download always in reach.')
    host.tap_label('Download')
    snap('Download', 'Your book is checked as it arrives. The notification tells you it is ready, and you can tap it away.')
    host.tap_label('Saved')
    host.key('back')
    host.tap_label('Book, author, subject…')
    host.type_text('alice')
    host.texts()
    snap('Search', 'Find a book without remembering which shelf it lives on.')
    host.key('back')
    for _ in range(4):
        host.key('back')
    host.tap_label('My Library')
    snap('More than one library', 'Home and work catalogs can use different logins; each source remembers its own.')
    host.tap_label('Settings')
    snap('Settings', 'Choose where books go, how the app looks, and the language you read it in.')
    host.key('back')
    host.dark = True
    host.draw()
    snap('Dark mode', 'Easy on the eyes at night, and it follows your reader setting.')
    host.dark = False
    ar = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), locale='ar', net=catalog(routes))
    ar.tap_label('Gutenberg')
    snap('Right to left', 'Arabic gets a layout that reads naturally, not a mirrored afterthought.', ar)
    build_demo(shots, '00-demo.gif')


def download_flow():
    payload = b'PK\x03\x04' + b'epub data ' * 40000

    def ranged(url, headers):
        r = headers.get('Range')
        if not r:
            return 200, payload, {}
        a, b = r.replace('bytes=', '').split('-')
        a, b = int(a), min(int(b), len(payload) - 1)
        host.advance(250)
        host.draw()
        rec.snap()
        return 206, payload[a:b + 1], {'content-range': f'bytes {a}-{b}/{len(payload)}'}

    routes = {
        ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
        SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
        BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
        EPUB_URL: ranged,
    }
    host = Host(ROOT, workdir(seeded('Gutenberg', ROOT_URL)), net=catalog(routes))
    rec = Recorder(host, duration=600)
    rec.snap()
    host.tap_label('Gutenberg')
    host.tap_label('Popular')
    host.tap_label("Alice's Adventures in Wonderland")
    host.tap_label("Alice's Adventures in Wonderland")
    host.tap_label('Download')
    rec.snap()
    rec.save('09-download-progress.gif')


def main():
    subprocess.run([sys.executable, str(ROOT / 'bundle.py')], check=True, capture_output=True)
    browse_flow()
    search_flow()
    marquee_flow()
    dark_flow()
    sources_flow()
    scroll_flow()
    paging_flow()
    notification_flow()
    demo_flow()
    download_flow()


if __name__ == '__main__':
    main()
