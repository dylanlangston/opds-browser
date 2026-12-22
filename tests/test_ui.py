import base64
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TMP = '/tmp/opencode' if Path('/tmp/opencode').is_dir() else None

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from harness import Host

FIXTURES = ROOT / 'fixtures'
ROOT_URL = 'https://www.gutenberg.org/ebooks.opds/'
OSD_URL = 'https://www.gutenberg.org/catalog/osd-books.xml'
SEARCH_URL = 'https://www.gutenberg.org/ebooks/search.opds/?query=alice'
SHELF_URL = 'https://www.gutenberg.org/ebooks/search.opds/?sort_order=downloads'
LATEST_URL = 'https://www.gutenberg.org/ebooks/search.opds/?sort_order=release_date'
BOOK_URL = 'https://www.gutenberg.org/ebooks/11.opds'
COVER_URL = 'https://www.gutenberg.org/cache/epub/11/pg11.cover.medium.jpg'
EPUB_URL = 'https://www.gutenberg.org/ebooks/11.epub'
CALIBRE_URL = 'https://calibre.example.com/opds/'
WOLNE_URL = 'https://wolnelektury.pl/opds/'
IMAGE_ACCEPT = 'image/png, image/jpeg, image/bmp, image/gif, image/svg+xml, */*;q=0.1'

SEARCH_FEED = b'''<feed xmlns="http://www.w3.org/2005/Atom"><title>Search: alice</title>
<entry><title>Alice in Wonderland</title><author><name>Lewis Carroll</name></author>
<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://covers.example.com/1.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/1.epub" length="2048"/>
</entry>
<entry><title>Go Ask Alice</title><author><name>Anonymous</name></author>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/2.epub"/>
</entry></feed>'''

OSD = b'''<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
<Url type="application/atom+xml" template="https://www.gutenberg.org/ebooks/search.opds/?query={searchTerms}"/>
</OpenSearchDescription>'''


def fixture(name):
    return (FIXTURES / name).read_bytes()


def jpeg(w=60, h=80, value=120):
    buf = io.BytesIO()
    Image.new('L', (w, h), value).save(buf, 'JPEG')
    return buf.getvalue()


def webp(w=60, h=80, value=120, lossless=False):
    buf = io.BytesIO()
    Image.new('L', (w, h), value).save(buf, 'WEBP', lossless=lossless)
    return buf.getvalue()


def png(w=60, h=80, value=120):
    buf = io.BytesIO()
    Image.new('L', (w, h), value).save(buf, 'PNG')
    return buf.getvalue()


def bmp(w=60, h=80, value=120):
    buf = io.BytesIO()
    Image.new('L', (w, h), value).save(buf, 'BMP')
    return buf.getvalue()


def gif(w=60, h=80, value=120):
    buf = io.BytesIO()
    Image.new('L', (w, h), value).save(buf, 'GIF')
    return buf.getvalue()


def catalog(overrides, log=None):
    def fetch(url, headers, method='GET', payload=None):
        if log is not None:
            log.append((url, dict(headers)))
        for prefix, answer in overrides.items():
            if url.startswith(prefix):
                if callable(answer):
                    if method != 'GET' or payload is not None:
                        return answer(url, headers, method, payload)
                    return answer(url, headers)
                return answer
        return 404, b'not found', {}
    return fetch


def tap_first_source(host):
    for c in host.calls():
        if c[0] == b'text' and int(c[2]) >= 52:
            host.tap(int(c[1]) + 4, int(c[2]) + 8)
            return


def boot(net, locale='en', settings=None, dark=False, enter=True, occlusion=None, pattern=True,
         fail_requires=None, cache_requires=False):
    work = Path(tempfile.mkdtemp(dir=TMP, prefix='opds-host-'))
    (work / 'app').mkdir()
    if settings is not None:
        (work / 'app' / 'settings.txt').write_text(settings)
    host = Host(ROOT, work, net=net, locale=locale, dark=dark, occlusion=occlusion, pattern=pattern,
                fail_requires=fail_requires, cache_requires=cache_requires)
    if enter:
        tap_first_source(host)
    return host, work


def settings_text(url=ROOT_URL, user=None, password=None, folder=None, log=None):
    lines = [f'url={url}']
    if user:
        lines.append(f'user={user}')
    if password:
        lines.append(f'pass={password}')
    if folder:
        lines.append(f'folder={folder}')
    if log:
        lines.append(f'log={log}')
    return '\n'.join(lines)


def kinds(host):
    return [str(c[0].decode()) if isinstance(c[0], bytes) else str(c[0]) for c in host.calls()]


def image_sizes(host):
    out = []
    for c in host.calls():
        if c[0] in (b'image', 'image') and c[4] is not None:
            out.append((int(c[4][b'w']), int(c[4][b'h'])))
    return out


def setUpModule():
    subprocess.run([sys.executable, str(ROOT / 'bundle.py')], check=True)


class Browse(unittest.TestCase):

    def test_harness_matches_sandbox_restrictions(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}))
        hidden = host.L.eval(
            '(function() return load == nil and loadstring == nil and collectgarbage == nil '
            'and debug == nil and dofile == nil and io == nil and os == nil '
            'and package == nil end)()'
        )
        self.assertTrue(hidden, 'forbidden sandbox globals are absent')
        self.assertEqual(host.L.eval('type(require)'), b'function')
        res = host.L.eval(
            "(function() return ctx.storage:read('settings.txt', 0, 70000) end)()"
        )
        self.assertIsInstance(res, tuple)
        self.assertIsNone(res[0])

    def test_home_lists_the_catalog(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}))
        texts = host.texts()
        self.assertTrue(any('Project Gutenberg' in t for t in texts), texts)
        for label in ('Popular', 'Latest', 'Random'):
            self.assertIn(label, texts)

    def test_latest_hides_social_follow_entries(self):
        detail_url = 'https://www.gutenberg.org/ebooks/80012.opds'
        detail = b'''<feed><title>Corografia</title>
<entry><title>Corografia detail</title>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://www.gutenberg.org/ebooks/80012.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            LATEST_URL: (200, fixture('gutenberg_latest.opds'), {}),
            detail_url: (200, detail, {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Latest')
        texts = host.texts()
        self.assertFalse(any(t.startswith('Follow new books on') for t in texts), texts)
        self.assertIn('Corografia portugueza', ' '.join(texts))
        self.assertIn('1/4', texts)
        host.tap_label('Corografia portugueza')
        self.assertIn('Corografia detail', host.texts())
        host.tap_label('Corografia detail')
        self.assertIn('Download', host.texts())

    def test_back_chevron_shows_and_navigates(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes), enter=False)
        self.assertIn('www.gutenberg.org', host.texts())
        host.tap(34, 30)
        self.assertIn('www.gutenberg.org', host.texts(), 'home has no back chevron')
        tap_first_source(host)
        self.assertIn('Book, author, subject…', host.texts())
        host.tap(34, 30)
        self.assertNotIn('Book, author, subject…', host.texts(), 'feed chevron returns home')
        tap_first_source(host)
        host.tap_label('Settings')
        host.tap(34, 30)
        self.assertIn('Book, author, subject…', host.texts(), 'settings chevron returns to the feed')
        host.tap_label('Settings')
        host.tap_label('Edit')
        self.assertIn('Catalog address', host.texts())
        host.tap(34, 30)
        self.assertIn('Sources', host.texts(), 'source editor chevron returns to settings')
        host.tap_label('Diagnostics')
        self.assertIn('Log level', host.texts())
        host.tap(34, 30)
        self.assertIn('Sources', host.texts(), 'diagnostics chevron returns to settings')
        host.tap(34, 30)
        self.assertIn('Book, author, subject…', host.texts(), 'settings chevron returns to feed')
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        self.assertIn('Download', host.texts())
        host.tap(34, 30)
        self.assertNotIn('Download', host.texts(), 'book chevron returns to the book feed')
        host.tap(34, 30)
        self.assertIn('Books: alice', host.texts(), 'book feed chevron returns to the shelf')
        host.tap(34, 30)
        self.assertIn('Project Gutenberg', host.texts(), 'shelf chevron returns to the root feed')
        host.tap(34, 30)
        self.assertIn('www.gutenberg.org', host.texts(), 'root feed chevron returns home')

    def test_back_chevron_on_search_and_fullscreen_cover(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, OSD, {}),
            SEARCH_URL: (200, SEARCH_FEED, {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(300, 450), {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        self.assertIn('Alice in Wonderland', host.texts())
        host.tap(34, 30)
        self.assertIn('Popular', host.texts())
        self.assertNotIn('Alice in Wonderland', host.texts(), 'search chevron returns to the feed')
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        self.assertIn('Download', host.texts())
        img = [c for c in host.calls() if c[0] == b'image'][0]
        w, h = int(img[4][b'w']), int(img[4][b'h'])
        host.tap(int(img[2]) + w // 2, int(img[3]) + h // 2)
        self.assertNotIn('Download', host.texts())
        host.tap(34, 30)
        self.assertIn('Download', host.texts(), 'fullscreen cover chevron closes the cover')

    def test_back_key_returns_false_on_home(self):
        routes = {ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}
        host, _ = boot(catalog(routes), enter=False)
        back = '(function() return on_input(ctx, {type="key", key="back", phase="up"}) end)()'
        self.assertFalse(host.L.eval(back))
        tap_first_source(host)
        self.assertTrue(host.L.eval(back))
        host.draw()
        self.assertIn('www.gutenberg.org', host.texts())

    def test_walks_shelf_then_book_and_back(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        texts = host.texts()
        self.assertIn('Download', texts)
        self.assertIn('Carroll, Lewis', ' '.join(texts))
        self.assertIn('image', kinds(host))
        host.key('back')
        host.key('back')
        host.key('back')
        self.assertIn('Popular', host.texts())

    def test_cover_takes_the_space_it_needs(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(300, 450), {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        sizes = image_sizes(host)
        self.assertTrue(any(w >= 200 and h >= 300 for w, h in sizes), sizes)


    def test_the_cover_opens_full_screen_and_closes(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(300, 450), {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        self.assertIn('Download', host.texts())
        img = [c for c in host.calls() if c[0] == b'image'][0]
        w, h = int(img[4][b'w']), int(img[4][b'h'])
        cx, cy = int(img[2]) + w // 2, int(img[3]) + h // 2
        host.tap(cx, cy)
        self.assertNotIn('Download', host.texts())
        self.assertGreater(image_sizes(host)[0][0], w)
        host.tap(cx, cy)
        self.assertIn('2x', host.texts())
        zoomed = [c for c in host.calls() if c[0] == b'image'][0]
        self.assertGreater(int(zoomed[4][b'w']), 480)
        before = (int(zoomed[2]), int(zoomed[3]))
        host.fire('pointer', 'down', 240, 400)
        host.fire('pointer', 'move', 200, 370)
        host.fire('pointer', 'up', 200, 370, 'swipe')
        host.draw()
        moved = [c for c in host.calls() if c[0] == b'image'][0]
        self.assertNotEqual((int(moved[2]), int(moved[3])), before, 'dragging pans the zoomed cover')
        host.tap(240, 400)
        self.assertNotIn('2x', host.texts())
        self.assertEqual(image_sizes(host)[0][0], 480)
        host.tap(240, 10)
        self.assertIn('Download', host.texts())
        host.tap(cx, cy)
        self.assertNotIn('Download', host.texts())
        host.key('back')
        self.assertIn('Download', host.texts())

    def test_book_page_draws_the_cover_under_the_frame(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(300, 450), {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        images = [c for c in host.calls() if c[0] in (b'image', 'image')]
        self.assertEqual(len(images), 2, [str(c) for c in images])
        frame, cover = images[0], images[1]
        self.assertEqual((int(frame[4][b'w']), int(frame[4][b'h'])), (300, 398))
        self.assertFalse(frame[4][b'gray'], 'the frame is already grayscale')
        win = (int(cover[2]), int(cover[3]), int(cover[4][b'w']), int(cover[4][b'h']))
        self.assertGreater(win[2], 200, win)
        self.assertGreater(win[3], 300, win)
        self.assertLess(int(frame[2]), int(cover[2]), 'the frame is drawn under the cover')
        self.assertLess(int(frame[3]), int(cover[3]), 'the frame is drawn under the cover')
        frame_im = host.images[str(images[0][1][b'key'])]
        self.assertEqual(frame_im.getpixel((0, 0)), 255, 'the light frame has a white background')

    def test_a_coverless_book_still_draws_the_book(self):
        list_feed = b'''<feed><title>Library</title>
<entry><title>No Cover Here</title><author><name>Ann Author</name></author>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        host, _ = boot(catalog({ROOT_URL: (200, list_feed, {})}))
        host.tap_label('No Cover Here')
        images = [c for c in host.calls() if c[0] in (b'image', 'image')]
        self.assertEqual(len(images), 1, [str(c) for c in images])
        self.assertEqual(host.images[str(images[0][1][b'key'])].mode, 'L')
        self.assertIn('pattern', kinds(host), 'the placeholder fills the cover window')
        self.assertIn('NC', ' '.join(host.texts()))
        plain, _ = boot(catalog({ROOT_URL: (200, list_feed, {})}), pattern=False)
        plain.tap_label('No Cover Here')
        self.assertEqual(kinds(plain).count('pattern'), 0, 'placeholder honors missing pattern capability')
        self.assertIn('NC', ' '.join(plain.texts()))

    def test_a_short_title_book_page_draws_initials(self):
        feed = b'''<feed><title>Library</title>
<entry><title>Dune</title><author><name>Frank Herbert</name></author>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/d.epub"/>
</entry></feed>'''
        host, _ = boot(catalog({ROOT_URL: (200, feed, {})}))
        host.tap_label('Dune')
        self.assertIn('Download', host.texts())
        self.assertIn('D', ' '.join(host.texts()))

    def test_the_constitution_book_page_opens(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_constitution.opds'), {}),
            'https://www.gutenberg.org/cache/epub/5/pg5.cover.medium.jpg': (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes))
        rows = [(int(c[1]), int(c[2])) for c in host.calls()
                if c[0] in (b'text', 'text') and c[3] == b'The United States Constitution' and int(c[2]) > 60]
        self.assertTrue(rows, host.texts())
        host.tap(rows[0][0] + 4, rows[0][1] + 8)
        self.assertIn('Download', host.texts(), 'the book page opens')
        sizes = [(int(c[4][b'w']), int(c[4][b'h'])) for c in host.calls()
                 if c[0] in (b'image', 'image') and c[4] is not None]
        self.assertTrue(sizes, 'the cover decodes on the book page')
        host.key('back')
        self.assertIn('The United States Constitution', host.texts(), 'and back returns to the feed')

    def test_a_huge_gif_cover_is_not_decoded(self):
        list_feed = b'''<feed><title>Library</title>
<entry><title>Big Gif</title>
<link rel="http://opds-spec.org/image/thumbnail" type="image/gif" href="https://covers.example.com/big.gif"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (200, list_feed, {}),
            'https://covers.example.com/big.gif': (200, gif(300, 300), {}),
        }
        host, _ = boot(catalog(routes))
        self.assertEqual(image_sizes(host), [], 'the 90000-pixel GIF is refused before the host')

    def test_an_oversized_cover_body_is_rejected(self):
        list_feed = b'''<feed><title>Library</title>
<entry><title>Huge Cover</title>
<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://covers.example.com/huge.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (200, list_feed, {}),
            'https://covers.example.com/huge.jpg': (200, b'\xff\xd8' + b'x' * (2 << 20), {}),
        }
        host, _ = boot(catalog(routes))
        self.assertEqual(image_sizes(host), [], 'a 2 MB cover body is not decoded')
        self.assertIn('Huge Cover', host.texts())

    def test_a_book_page_opens_without_fonts_size(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes))
        host.g.ctx.fonts.size = None
        row = [c for c in host.calls() if c[0] in (b'text', 'text')
               and (c[3].decode() if isinstance(c[3], bytes) else c[3]).startswith('Alice')
               and int(c[2]) > 60]
        host.tap(int(row[0][1]) + 4, int(row[0][2]) + 8)
        self.assertIn('Download', host.texts(), 'the fallback fonts keep the page alive')

    def test_seven_feed_covers_stay_cached_together(self):
        entries, routes = [], {}
        for i in range(1, 8):
            url = f'https://covers.example.com/{i}.jpg'
            routes[url] = (200, jpeg(), {})
            entries.append(
                f'<entry><title>Covered {i}</title>'
                '<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" '
                f'href="{url}"/>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                f'href="https://books.example.com/{i}.epub"/></entry>')
        routes[ROOT_URL] = (200, f'<feed><title>Seven</title>{"".join(entries)}</feed>'.encode(), {})
        host, _ = boot(catalog(routes))
        for i in range(1, 8):
            self.assertIn(f'Covered {i}', host.texts())
        shown = [c for c in host.calls() if c[0] in (b'image', 'image')]
        self.assertEqual(len(shown), 7, 'all seven visible rows keep their covers')

    def test_fullscreen_cover_upgrades_to_the_full_image(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(300, 450), {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        book_cover = [c for c in host.calls() if c[0] == b'image'][-1]
        low = host.images[str(book_cover[1][b'key'])].size
        host.tap(int(book_cover[2]) + int(book_cover[4][b'w']) // 2,
                 int(book_cover[3]) + int(book_cover[4][b'h']) // 2)
        for _ in range(10):
            host.advance(50)
            host.draw()
        full = [c for c in host.calls() if c[0] == b'image'][-1]
        high = host.images[str(full[1][b'key'])].size
        self.assertGreater(high[0], low[0], 'fullscreen reloads the cover at screen resolution')
        self.assertEqual(high, (300, 450))

    def test_a_large_native_cover_above_the_old_cap_decodes(self):
        base = jpeg(300, 450)
        body = base + b'\0' * (270000 - len(base))
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, body, {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.draw()
        images = [c for c in host.calls() if c[0] == b'image']
        self.assertTrue(images, 'the 270 KB cover decodes natively for the book page')
        low = images[-1]
        self.assertEqual(tuple(host.images[str(low[1][b'key'])].size), (260, 390))
        host.tap(int(low[2]) + int(low[4][b'w']) // 2,
                 int(low[3]) + int(low[4][b'h']) // 2)
        for _ in range(10):
            host.advance(50)
            host.draw()
        full = [c for c in host.calls() if c[0] == b'image'][-1]
        self.assertEqual(tuple(host.images[str(full[1][b'key'])].size), (300, 450))

    def test_fullscreen_webp_cover_decodes_larger_and_caches_it(self):
        feed = ('<feed><title>CWA</title><entry><title>Zoom Book</title>'
                '<id>urn:uuid:11111111-2222-3333-4444-555555555555</id>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                'href="https://calibre.example.com/opds/cover/7"/></entry></feed>').encode()
        big = webp(340, 510)
        small = webp(140, 140)

        def cwa(url, headers, method='GET', payload=None):
            if url == 'https://calibre.example.com/login' and method == 'GET':
                return 200, b'<input type="hidden" name="csrf_token" value="tok">', {
                    'set-cookie': 'session=anon; Path=/; HttpOnly'
                }
            if url == 'https://calibre.example.com/login' and method == 'POST':
                return 302, b'', {'set-cookie': 'remember_token=r1; Path=/; HttpOnly'}
            if url == 'https://calibre.example.com/cover/7/sm':
                return 200, small, {'content-type': 'image/webp'}
            if url == 'https://calibre.example.com/opds/cover/7':
                return 200, big, {'content-type': 'image/webp'}
            return 404, b'no', {}

        def library(url, headers, method='GET', payload=None):
            return 200, feed, {'set-cookie': 'session=auth; Path=/; HttpOnly'}

        routes = {
            'https://calibre.example.com/opds/cover/7': cwa,
            'https://calibre.example.com/cover/7/sm': cwa,
            'https://calibre.example.com/login': cwa,
            CALIBRE_URL: library,
        }
        host, work = boot(catalog(routes), settings=settings_text(CALIBRE_URL, 'u', 'p'))
        row = [c for c in host.calls() if c[0] == b'text' and c[3] == b'Zoom Book'][0]
        host.tap(int(row[1]) + 4, int(row[2]) + 8)
        book_cover = [c for c in host.calls() if c[0] == b'image'][-1]
        host.tap(int(book_cover[2]) + int(book_cover[4][b'w']) // 2,
                 int(book_cover[3]) + int(book_cover[4][b'h']) // 2)
        for _ in range(80):
            if any(host.images[str(c[1][b'key'])].size == (340, 510)
                   for c in host.calls() if c[0] == b'image'):
                break
            host.advance(100)
            host.draw()
        full = [c for c in host.calls() if c[0] == b'image'][-1]
        self.assertEqual(host.images[str(full[1][b'key'])].size, (340, 510))
        index = work / 'app' / 'cpack.idx'
        self.assertTrue(index.exists() and '759018_7f ' in index.read_text(),
                        'the higher-resolution cover is cached')

    def test_book_list_shows_cover_thumbnails(self):
        list_feed = b'''<feed><title>Library</title>
<entry><title>A Covered Book</title><author><name>Ann Author</name></author>
<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://covers.example.com/a.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (200, list_feed, {}),
            'https://covers.example.com/a.jpg': (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes))
        self.assertIn('image', kinds(host))

    def test_long_press_scrolls_a_long_title(self):
        long_title = 'The Extremely Long and Winding Title of a Book That Cannot Fit on One Line at All'
        list_feed = ('<feed><title>Library</title><entry><title>' + long_title + '</title>'
                     '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                     'href="https://books.example.com/a.epub"/></entry></feed>').encode()
        host, _ = boot(catalog({ROOT_URL: (200, list_feed, {})}))
        truncated = [t for t in host.texts() if t.endswith('…') and t.startswith('The Extremely')]
        self.assertTrue(truncated, host.texts())
        host.long_press_label(truncated[0])
        seen = set()
        for _ in range(30):
            host.advance(400)
            seen.update(host.texts())
        self.assertTrue(any('Winding' in t for t in seen), sorted(seen))
        host.tap(240, 700)
        self.assertIn(truncated[0], host.texts())

    def test_dark_mode_inverts_the_canvas(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}),
                       settings=settings_text(ROOT_URL) + '\ntheme=dark')
        calls = host.calls()
        fills = [c for c in calls if c[0] in (b'rect', 'rect') and c[5] is not None and c[5][b'fill']]
        self.assertTrue(fills, 'a filled background rect')
        colors = [c[4][b'color'] for c in calls
                  if c[0] in (b'text', 'text') and c[4] is not None and b'color' in c[4]]
        self.assertTrue(any(int(v) == 0 for v in colors), colors)

    def test_dark_mode_does_not_invert_covers(self):
        list_feed = b'''<feed><title>Library</title>
<entry><title>A Covered Book</title>
<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://covers.example.com/a.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (200, list_feed, {}),
            'https://covers.example.com/a.jpg': (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes), settings=settings_text(ROOT_URL) + '\ntheme=dark')
        call = [c for c in host.calls() if c[0] in (b'image', 'image')][0]
        x, y = int(call[2]), int(call[3])
        w, h = int(call[4][b'w']), int(call[4][b'h'])
        path = Path(tempfile.mkdtemp(dir=TMP)) / 'dark-cover.png'
        host.screenshot(path)
        shown = Image.open(path).crop((x, y, x + w, y + h))
        expected = Image.open(io.BytesIO(jpeg())).convert('L').resize((w, h))
        self.assertIsNone(ImageChops.difference(shown, expected).getbbox(), 'the cover is untouched')

    def test_system_dark_mode_keeps_covers_original(self):
        list_feed = b'''<feed><title>Library</title>
<entry><title>A Covered Book</title>
<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://covers.example.com/a.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (200, list_feed, {}),
            'https://covers.example.com/a.jpg': (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes), dark=True)
        call = [c for c in host.calls() if c[0] in (b'image', 'image')][0]
        self.assertTrue(call[4][b'invert'], 'the cover asks the host not to invert it')
        x, y = int(call[2]), int(call[3])
        w, h = int(call[4][b'w']), int(call[4][b'h'])
        path = Path(tempfile.mkdtemp(dir=TMP)) / 'dark-host-cover.png'
        host.screenshot(path)
        shown = Image.open(path).crop((x, y, x + w, y + h))
        expected = Image.open(io.BytesIO(jpeg())).convert('L').resize((w, h))
        self.assertIsNone(ImageChops.difference(shown, expected).getbbox(), 'the cover is not inverted')

    def test_system_dark_mode_keeps_frame_and_cover_original(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(300, 450), {}),
        }
        host, _ = boot(catalog(routes), dark=True)
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        images = [c for c in host.calls() if c[0] in (b'image', 'image')]
        self.assertEqual(len(images), 2, 'the book frame and cover are drawn')
        for call in images:
            self.assertTrue(call[4][b'invert'], 'frame and cover keep their original colors')
        frame = host.images[str(images[0][1][b'key'])]
        self.assertEqual(frame.getpixel((0, 0)), 0, 'the dark frame has a black background')

    def test_system_dark_mode_is_left_to_the_host(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}), dark=True)
        calls = host.calls()
        fills = [c for c in calls if c[0] in (b'rect', 'rect') and c[5] is not None and c[5][b'fill']]
        full = [c for c in fills if int(c[3]) * int(c[4]) >= host.width * host.height]
        self.assertFalse(full, 'the app must not invert on top of the host')
        path = Path(tempfile.mkdtemp(dir=TMP)) / 'dark.png'
        host.screenshot(path)
        self.assertEqual(Image.open(path).getpixel((5, 5)), 0, 'the host inverts the frame')

    def test_light_mode_overrides_a_dark_host(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}),
                       settings=settings_text(ROOT_URL) + '\ntheme=light', dark=True)
        path = Path(tempfile.mkdtemp(dir=TMP)) / 'light.png'
        host.screenshot(path)
        self.assertEqual(Image.open(path).getpixel((5, 5)), 255, 'an explicit light theme wins over the host')

    def test_the_inverted_background_is_explicit_ink(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}),
                       settings=settings_text(ROOT_URL) + '\ntheme=dark')
        full = [c for c in host.calls()
                if c[0] in (b'rect', 'rect') and c[5] is not None and c[5][b'fill']
                and int(c[3]) * int(c[4]) >= host.width * host.height]
        self.assertTrue(full, 'the inverted view paints a full background')
        self.assertEqual(int(full[0][5][b'color']), 15, 'the background is explicit ink, not a device default')

    def test_a_non_opds_page_explains_itself(self):
        login = b'<html><head><title>Login</title><body>Please log in'
        host, _ = boot(catalog({ROOT_URL: (200, login, {})}), enter=False)
        tap_first_source(host)
        self.assertIn('This address is not an OPDS catalog', host.texts())

    def test_empty_catalog_is_friendly(self):
        host, _ = boot(catalog({ROOT_URL: (200, b'<feed><title>Empty shelf</title></feed>', {})}))
        texts = host.texts()
        self.assertIn('Empty shelf', texts)

    def test_malformed_feed_shows_an_error(self):
        host, _ = boot(catalog({ROOT_URL: (200, b'<feed><entry>broken', {})}))
        texts = host.texts()
        self.assertIn('This address is not an OPDS catalog', texts)
        self.assertIn('Try again', texts)

    def test_opds2_feed_by_content_type_opens_navigation_and_publication(self):
        log = []
        root_url = 'https://example.org/opds/'
        nav = json.dumps({
            'metadata': {'title': 'New Shelf'},
            'publications': [{
                'metadata': {'title': 'Nav Book', 'author': 'N. Author'},
                'links': [{
                    'rel': 'download',
                    'href': 'https://example.org/nav.epub',
                    'type': 'application/epub+zip',
                }],
            }],
        }).encode()
        payload = b'PK\x03\x04' + b'epub data ' * 200
        routes = {
            root_url: (200, fixture('opds2_feed.json'), {'content-type': 'application/opds+json'}),
            'https://example.org/new': (200, nav, {'content-type': 'application/opds+json'}),
            'https://example.org/covers/moby.jpg': (200, jpeg(), {}),
            'https://example.org/covers/moby-small.png': (200, png(), {}),
            'https://example.org/books/moby.epub': (200, payload, {}),
        }
        host, work = boot(catalog(routes, log), settings=settings_text(root_url))
        texts = host.texts()
        self.assertIn('OPDS 2 Test Catalog', texts)
        for title in ('New Publications', 'Popular', 'Moby-Dick', 'Multi Author',
                      'Null Fields', 'Grouped Nav', 'Grouped Book'):
            self.assertIn(title, texts)
        feed_accepts = [h.get('Accept', '') for u, h in log if u == root_url]
        self.assertTrue(feed_accepts)
        self.assertIn('application/opds+json', feed_accepts[0])
        self.assertIn('application/atom+xml', feed_accepts[0])
        self.assertIn('image', kinds(host))
        host.tap_label('New Publications')
        self.assertIn('New Shelf', host.texts())
        self.assertIn('Nav Book', host.texts())
        host.key('back')
        self.assertIn('OPDS 2 Test Catalog', host.texts())
        host.tap_label('Moby-Dick')
        texts = host.texts()
        self.assertIn('Download', texts)
        self.assertIn('Herman Melville', ' '.join(texts))
        self.assertIn('A whale of a tale.', ' '.join(texts))
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].name, 'Moby-Dick.epub')
        self.assertEqual(saved[0].read_bytes(), payload)

    def test_opds2_publication_without_acquisition_opens_disabled_book_page(self):
        root_url = 'https://openlibrary.example/opds/catalog.json'
        work_url = 'https://openlibrary.example/works/OL1W.json'
        feed = json.dumps({
            'metadata': {'title': 'Open Library'},
            'publications': [{
                'metadata': {'title': 'Borrow Only', 'author': 'Internet Archive'},
                'links': [
                    {
                        'rel': 'alternate',
                        'href': work_url,
                        'type': 'application/json',
                    },
                    {
                        'rel': 'alternate',
                        'href': 'https://archive.org/services/loans/loan/?action=webpub&identifier=book&opds=1',
                        'type': 'application/opds-publication+json',
                    },
                ],
            }],
        }).encode()
        work = json.dumps({
            'title': 'Borrow Only',
            'description': {
                'type': '/type/text',
                'value': '<p>A work description &amp; more.</p><p>Second paragraph.</p>',
            },
        }).encode()
        routes = {
            root_url: (200, feed, {'content-type': 'application/opds+json'}),
            work_url: (200, work, {'content-type': 'application/json'}),
        }
        host, workdir = boot(catalog(routes), settings=settings_text(root_url))
        texts = host.texts()
        self.assertIn('Borrow Only', texts)
        self.assertIn('No downloadable file', texts)
        self.assertNotIn('Download', texts)
        host.tap_label('Borrow Only')
        texts = host.texts()
        self.assertIn('A work description & more.', texts)
        self.assertIn('Second paragraph.', texts)
        self.assertFalse(any('<p>' in t for t in texts), texts)
        self.assertIn('Download', texts)
        self.assertNotIn('No downloadable file', texts)
        host.tap_label('Download')
        texts = host.texts()
        self.assertIn('A work description & more.', texts, 'the book page stays open')
        self.assertNotIn('No downloadable file', texts, 'the disabled download button has no action')
        downloads = workdir / 'user' / 'Downloads'
        self.assertFalse(downloads.exists() and list(downloads.iterdir()))

    def test_opds2_open_access_links_resolve_to_direct_download(self):
        root_url = 'https://openlibrary.example/opds/catalog.json'
        edition_url = 'https://openlibrary.example/opds/books/OL1M'
        direct_url = 'https://opds.example/books/OL1M'
        borrow_url = 'https://archive.org/services/loans/loan/?action=webpub&identifier=borrow&opds=1'
        payload = b'PK\x03\x04' + b'epub data ' * 200
        feed = json.dumps({
            'metadata': {'title': 'Open Library'},
            'publications': [
                {
                    'metadata': {'title': 'Free Book', 'author': 'Author'},
                    'links': [
                        {
                            'rel': 'alternate',
                            'href': edition_url,
                            'type': 'application/opds-publication+json',
                            'properties': {
                                'edition': {
                                    'offer': {'rel': 'http://opds-spec.org/acquisition/open-access'}
                                }
                            },
                        },
                        {
                            'rel': 'alternate',
                            'href': direct_url,
                            'type': 'application/opds-publication+json',
                            'properties': {
                                'edition': {
                                    'offer': {'rel': 'http://opds-spec.org/acquisition/open-access'}
                                }
                            },
                        },
                        {
                            'rel': 'alternate',
                            'href': borrow_url,
                            'type': 'application/opds-publication+json',
                            'properties': {
                                'edition': {
                                    'offer': {'rel': 'http://opds-spec.org/acquisition/borrow'}
                                }
                            },
                        },
                    ],
                },
                {
                    'metadata': {'title': 'Borrow Book', 'author': 'Author'},
                    'links': [{
                        'rel': 'alternate',
                        'href': borrow_url,
                        'type': 'application/opds-publication+json',
                        'properties': {
                            'edition': {
                                'offer': {'rel': 'http://opds-spec.org/acquisition/borrow'}
                            }
                        },
                    }],
                },
            ],
        }).encode()
        edition = json.dumps({
            'metadata': {'title': 'Free Book'},
            'links': [{
                'rel': 'http://opds-spec.org/acquisition/open-access',
                'href': 'https://standard.example/free.epub',
                'type': 'application/epub+zip',
                'properties': {
                    'availability': 'available',
                    'indirectAcquisition': [{'type': 'application/epub+zip'}],
                },
            }],
        }).encode()
        direct = json.dumps({
            'metadata': {'title': 'Free Book'},
            'links': [
                {
                    'rel': 'http://opds-spec.org/acquisition/open-access',
                    'href': 'https://opds.example/details/free',
                    'type': 'text/html',
                    'properties': {'availability': {'state': 'ready'}},
                },
                {
                    'rel': 'http://opds-spec.org/acquisition/open-access',
                    'href': 'https://opds.example/download/free.epub',
                    'type': 'application/epub+zip',
                    'properties': {'availability': {'state': 'ready'}},
                },
                {
                    'rel': 'http://opds-spec.org/acquisition/open-access',
                    'href': 'https://opds.example/download/free.pdf',
                    'type': 'application/pdf',
                    'properties': {'availability': {'state': 'ready'}},
                },
            ],
        }).encode()
        log = []
        routes = {
            root_url: (200, feed, {'content-type': 'application/opds+json'}),
            edition_url: (200, edition, {'content-type': 'application/opds-publication+json'}),
            direct_url: (200, direct, {'content-type': 'application/opds-publication+json'}),
            'https://opds.example/download/free.epub': (200, payload, {}),
        }
        host, workdir = boot(catalog(routes, log), settings=settings_text(root_url))
        texts = host.texts()
        self.assertIn('Free Book', texts)
        self.assertEqual(texts.count('No downloadable file'), 1, 'only the borrow-only row is marked')
        self.assertNotIn(borrow_url, [url for url, _ in log])
        host.tap_label('Free Book')
        self.assertIn('Download', host.texts())
        host.tap_label('Download')
        saved = list((workdir / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].name, 'Free Book.epub')
        self.assertEqual(saved[0].read_bytes(), payload)
        self.assertIn(direct_url, [url for url, _ in log])

    def test_opds2_open_library_archive_item_prefers_metadata_epub(self):
        root_url = 'https://openlibrary.example/opds/catalog.json'
        edition_url = 'https://openlibrary.example/opds/books/OL1M'
        archive_url = 'https://archive.org/services/loans/loan/?action=webpub&identifier=mrsdallowayharbr0000virg&opds=1'
        metadata_url = 'https://archive.org/metadata/mrsdallowayharbr0000virg/metadata'
        files_url = 'https://archive.org/metadata/mrsdallowayharbr0000virg/files'
        epub_url = 'https://archive.org/download/mrsdallowayharbr0000virg/mrsdallowayharbr0000virg.epub'
        payload = b'PK\x03\x04' + b'epub data ' * 200
        feed = json.dumps({
            'metadata': {'title': 'Open Library'},
            'publications': [{
                'metadata': {'title': 'Mrs. Dalloway', 'author': 'Virginia Woolf'},
                'links': [
                    {
                        'rel': 'alternate',
                        'href': edition_url,
                        'type': 'application/opds-publication+json',
                        'properties': {
                            'edition': {
                                'offer': {'rel': 'http://opds-spec.org/acquisition/open-access'}
                            }
                        },
                    },
                    {
                        'rel': 'alternate',
                        'href': archive_url,
                        'type': 'application/opds-publication+json',
                        'properties': {
                            'edition': {
                                'offer': {'rel': 'http://opds-spec.org/acquisition/open-access'}
                            }
                        },
                    },
                ],
            }],
        }).encode()
        metadata = json.dumps({
            'result': {
                'identifier': 'mrsdallowayharbr0000virg',
                'title': 'Mrs. Dalloway. Harbrace Modern Classics',
            },
        }).encode()
        files = json.dumps({
            'result': [
                {
                    'name': 'mrsdallowayharbr0000virg.pdf',
                    'format': 'Text PDF',
                    'size': '12061152',
                },
                {
                    'name': 'mrsdallowayharbr0000virg.epub',
                    'format': 'EPUB',
                    'size': str(len(payload)),
                },
            ],
        }).encode()
        log = []
        routes = {
            root_url: (200, feed, {'content-type': 'application/opds+json'}),
            metadata_url: (200, metadata, {'content-type': 'application/json'}),
            files_url: (200, files, {'content-type': 'application/json'}),
            epub_url: (200, payload, {}),
        }
        host, workdir = boot(catalog(routes, log), settings=settings_text(root_url))
        host.tap_label('Mrs. Dalloway')
        texts = host.texts()
        self.assertIn('EPUB', ' '.join(texts))
        self.assertIn('Download', texts)
        host.tap_label('Download')
        saved = list((workdir / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].name, 'Mrs. Dalloway.epub')
        self.assertEqual(saved[0].read_bytes(), payload)
        urls = [url for url, _ in log]
        self.assertNotIn(archive_url, urls, 'metadata endpoints avoid the CORS-blocked webpub endpoint')
        self.assertIn(metadata_url, urls)
        self.assertIn(files_url, urls)
        self.assertNotIn(edition_url, urls, 'the archive edition is used without fetching other editions')

    def test_opds2_nested_navigation_uses_link_title_when_feed_title_repeats(self):
        root_url = 'https://openlibrary.example/opds/catalog.json'
        category_url = 'https://openlibrary.example/opds/sci-fi'
        sub_url = 'https://openlibrary.example/opds/space-opera'

        def publication(title):
            return {
                'metadata': {'title': title},
                'links': [{
                    'rel': 'download',
                    'href': 'https://openlibrary.example/' + title.replace(' ', '-') + '.epub',
                    'type': 'application/epub+zip',
                }],
            }

        root = json.dumps({
            'metadata': {'title': 'Open Library'},
            'navigation': [{
                'title': 'Sci-fi',
                'href': category_url,
                'type': 'application/opds+json',
            }],
        }).encode()
        category = json.dumps({
            'metadata': {'title': 'Sci-fi'},
            'navigation': [{
                'title': 'Space opera',
                'href': sub_url,
                'type': 'application/opds+json',
            }],
            'publications': [publication('Solaris')],
        }).encode()
        sub = json.dumps({
            'metadata': {'title': 'Sci-fi'},
            'publications': [publication('Star Wars')],
        }).encode()
        routes = {
            root_url: (200, root, {'content-type': 'application/opds+json'}),
            category_url: (200, category, {'content-type': 'application/opds+json'}),
            sub_url: (200, sub, {'content-type': 'application/opds+json'}),
        }
        host, _ = boot(catalog(routes), settings=settings_text(root_url))
        host.tap_label('Sci-fi')
        self.assertIn('Solaris', host.texts())
        host.tap_label('Space opera')
        texts = host.texts()
        self.assertIn('Space opera', texts, 'nested navigation shows the destination title')
        self.assertIn('Star Wars', texts)
        self.assertNotIn('Solaris', texts)

    def test_opds2_json_is_sniffed_without_a_json_content_type(self):
        for headers in ({}, {'content-type': 'application/octet-stream'}):
            with self.subTest(headers=headers):
                url = 'https://min.example/opds'
                routes = {url: (200, fixture('opds2_minimal.json'), headers)}
                host, _ = boot(catalog(routes), settings=settings_text(url))
                self.assertIn('Minimal OPDS 2', host.texts())
                self.assertIn('Plain Book', host.texts())

    def test_opds2_fallback_parser_when_native_json_is_missing(self):
        url = 'https://min.example/opds'
        routes = {url: (200, fixture('opds2_minimal.json'), {'content-type': 'application/opds+json'})}
        host, _ = boot(catalog(routes), settings=settings_text(url), enter=False)
        host.g.ctx[b'json'] = None
        tap_first_source(host)
        texts = host.texts()
        self.assertIn('Minimal OPDS 2', texts)
        self.assertIn('Plain Book', texts)

    def test_opds2_search_template_and_covers(self):
        root_url = 'https://example.org/opds/index.json'
        search_url = 'https://example.org/opds/search?query=alice'
        root = json.dumps({
            'metadata': {'title': 'Search Catalog'},
            'links': [{
                'rel': 'search',
                'href': 'https://example.org/opds/search{?query}',
                'type': 'application/opds+json',
                'templated': True,
            }],
            'navigation': [{
                'title': 'Browse',
                'href': 'https://example.org/opds/all',
                'type': 'application/opds+json',
            }],
        }).encode()
        results = json.dumps({
            'metadata': {'title': 'Search: alice'},
            'publications': [{
                'metadata': {'title': 'Alice JSON', 'author': {'name': 'Lewis Carroll'}},
                'links': [{
                    'rel': 'download',
                    'href': 'https://example.org/books/alice.epub',
                    'type': 'application/epub+zip',
                }],
                'images': [{
                    'href': 'https://example.org/covers/alice.jpg',
                    'type': 'image/jpeg',
                    'width': 120,
                    'height': 180,
                }],
            }],
        }).encode()
        log = []
        routes = {
            root_url: (200, root, {'content-type': 'application/opds+json'}),
            search_url: (200, results, {'content-type': 'application/opds+json'}),
            'https://example.org/covers/alice.jpg': (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes, log), settings=settings_text(root_url))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        texts = host.texts()
        self.assertIn('Alice JSON', texts)
        self.assertIn('Lewis Carroll', texts)
        self.assertIn('image', kinds(host))
        self.assertTrue(any(u == search_url for u, _ in log), log)

    def test_opds2_json_pages_locally(self):
        root_url = 'https://example.org/opds/index.json'
        publications = [{
            'metadata': {'title': f'Page Book {i}'},
            'links': [{
                'rel': 'download',
                'href': f'https://example.org/{i}.epub',
                'type': 'application/epub+zip',
            }],
        } for i in range(1, 11)]
        root = json.dumps({'metadata': {'title': 'Paged JSON'}, 'publications': publications}).encode()
        routes = {root_url: (200, root, {'content-type': 'application/opds+json'})}
        host, _ = boot(catalog(routes), settings=settings_text(root_url))
        texts = host.texts()
        self.assertIn('Page Book 1', texts)
        self.assertFalse(any('Page Book 8' in t for t in texts), texts)
        self.assertIn('Next', texts)
        host.tap_label('Next')
        texts = host.texts()
        self.assertIn('Page Book 8', texts)
        self.assertNotIn('Page Book 1', texts)
        self.assertIn('2/2', texts)
        host.tap_label('Previous')
        self.assertIn('Page Book 1', host.texts())

    def test_opds2_json_follows_server_next_and_previous(self):
        root_url = 'https://example.org/opds/index.json'
        page2_url = 'https://example.org/opds/page2.json'
        page1 = json.dumps({
            'metadata': {'title': 'Server Page 1'},
            'links': [{'rel': 'next', 'href': page2_url, 'type': 'application/opds+json'}],
            'publications': [{
                'metadata': {'title': 'Server Book 1'},
                'links': [{'rel': 'download', 'href': 'https://example.org/1.epub'}],
            }],
        }).encode()
        page2 = json.dumps({
            'metadata': {'title': 'Server Page 2'},
            'links': [{'rel': 'previous', 'href': root_url, 'type': 'application/opds+json'}],
            'publications': [{
                'metadata': {'title': 'Server Book 2'},
                'links': [{'rel': 'download', 'href': 'https://example.org/2.epub'}],
            }],
        }).encode()
        routes = {
            root_url: (200, page1, {'content-type': 'application/opds+json'}),
            page2_url: (200, page2, {'content-type': 'application/opds+json'}),
        }
        host, _ = boot(catalog(routes), settings=settings_text(root_url))
        self.assertIn('Server Book 1', host.texts())
        host.tap_label('Next')
        self.assertIn('Server Page 2', host.texts())
        self.assertIn('Server Book 2', host.texts())
        host.tap_label('Previous')
        self.assertIn('Server Page 1', host.texts())
        self.assertIn('Server Book 1', host.texts())

    def test_opds2_relative_links_use_the_redirected_url(self):
        start_url = 'https://redirect.example/start'
        final_url = 'https://final.example/opds/feed.json'
        shelf_url = 'https://final.example/opds/shelf.json'
        root = json.dumps({
            'metadata': {'title': 'Redirected Feed'},
            'navigation': [{
                'title': 'Shelf',
                'href': 'shelf.json',
                'type': 'application/opds+json',
            }],
        }).encode()
        shelf = json.dumps({
            'metadata': {'title': 'Shelf Page'},
            'publications': [{
                'metadata': {'title': 'Final Host Book'},
                'links': [{'rel': 'download', 'href': 'book.epub'}],
            }],
        }).encode()
        log = []
        routes = {
            start_url: (302, b'', {'Location': final_url}),
            final_url: (200, root, {'content-type': 'application/opds+json'}),
            shelf_url: (200, shelf, {'content-type': 'application/opds+json'}),
        }
        host, _ = boot(catalog(routes, log), settings=settings_text(start_url))
        self.assertIn('Redirected Feed', host.texts())
        host.tap_label('Shelf')
        self.assertIn('Shelf Page', host.texts())
        self.assertIn('Final Host Book', host.texts())
        self.assertTrue(any(u == shelf_url for u, _ in log), log)

    def test_malformed_json_shows_a_feed_error(self):
        root_url = 'https://example.org/opds/'
        routes = {
            root_url: (200, b'{"metadata":', {'content-type': 'application/opds+json'}),
        }
        host, _ = boot(catalog(routes), settings=settings_text(root_url))
        texts = host.texts()
        self.assertIn('This address is not an OPDS catalog', texts)
        self.assertIn('Try again', texts)

    def test_network_error_can_retry(self):
        count = {'n': 0}

        def flaky(url, headers):
            count['n'] += 1
            if count['n'] == 1:
                return 500, b'boom', {}
            return 200, fixture('gutenberg_root.opds'), {}

        host, _ = boot(catalog({ROOT_URL: flaky}))
        self.assertIn('Server error 500', host.texts())
        host.tap_label('Try again')
        self.assertIn('Popular', host.texts())


    def test_http_errors_are_localized(self):
        host, _ = boot(catalog({ROOT_URL: (404, b'not found', {})}), enter=False)
        tap_first_source(host)
        self.assertIn('Server error 404', host.texts())

    def test_missing_catalog_address_is_explained(self):
        stored = 'v=2\nactive=1\nfolder=Downloads\ns.1.name=Empty\ns.1.url=\n'
        host, _ = boot(catalog({}), settings=stored, enter=False)
        host.tap_label('Empty')
        self.assertIn('No catalog address', host.texts())

    def test_failed_search_explains_itself(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, OSD, {}),
            SEARCH_URL: (500, b'no', {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        self.assertIn('Server error 500', host.texts())

    def test_failed_download_leaves_no_partial_file(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (404, b'missing', {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        self.assertIn('Download failed', host.texts())
        self.assertEqual(list((work / 'user' / 'Downloads').iterdir()), [])

    def test_search_keeps_the_open_catalog_file(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, fixture('osd_books.xml'), {}),
            SEARCH_URL: (200, fixture('library.opds'), {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Gutenberg')
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        files = sorted(p.name for p in (work / 'app').glob('*.tmp'))
        self.assertIn('search.tmp', files)
        self.assertIn('feed1.tmp', files, 'the open catalog keeps its own file')

    def test_search_results_page_locally(self):
        entries = ''.join(
            f'<entry><title>Found {i}</title>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            f'href="https://books.example.com/{i}.epub"/></entry>' for i in range(1, 20))
        feed = f'<feed xmlns="http://www.w3.org/2005/Atom"><title>Search</title>{entries}</feed>'.encode()
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, OSD, {}),
            SEARCH_URL: (200, feed, {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        self.assertIn('Found 1', host.texts())
        self.assertNotIn('Found 8', host.texts())
        host.tap_label('Next')
        self.assertIn('Found 8', host.texts(), 'the next local page is reachable')

    def test_every_source_is_reachable(self):
        urls = [f'https://src{i}.example/opds/' for i in range(1, 10)]
        stored = 'v=2\nactive=1\nfolder=Downloads\n' + ''.join(
            f's.{i}.name=Source {i}\ns.{i}.url={url}\n' for i, url in enumerate(urls, 1))
        log = []
        routes = {url: (200, fixture('gutenberg_root.opds'), {}) for url in urls}
        host, _ = boot(catalog(routes, log), settings=stored, enter=False)
        self.assertIn('Source 8', host.texts())
        self.assertNotIn('Source 9', host.texts())
        host.tap_label('1/2')
        self.assertIn('Source 9', host.texts())
        host.tap_label('Source 9')
        self.assertTrue(any(u.startswith(urls[8]) for u, _ in log), log)
        host.key('back')
        host.tap_label('Settings')
        self.assertIn('Source 4', host.texts())
        self.assertNotIn('Source 5', host.texts())
        host.tap_label('1/3')
        self.assertIn('Source 5', host.texts(), 'later sources can still be edited')

    def test_the_source_cap_hides_add(self):
        stored = 'v=2\nactive=1\nfolder=Downloads\n' + ''.join(
            f's.{i}.name=Source {i}\ns.{i}.url=https://src{i}.example/opds/\n' for i in range(1, 65))
        host, _ = boot(catalog({}), settings=stored, enter=False)
        host.tap_label('Settings')
        self.assertNotIn('Add source', host.texts(), 'the cap matches what the store reloads')

    def test_search_discovers_the_server_template_and_shows_covers(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, OSD, {}),
            SEARCH_URL: (200, SEARCH_FEED, {}),
            'https://covers.example.com/1.jpg': (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        texts = host.texts()
        self.assertIn('Alice in Wonderland', texts)
        self.assertIn('Lewis Carroll', texts)
        self.assertIn('Go Ask Alice', texts)
        self.assertTrue(any('alice' in t for t in texts), 'the query stays visible')
        self.assertIn('image', kinds(host))

    def test_search_description_uses_opensearch_accept_and_relative_template(self):
        log = []
        osd = b'''<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
<Url type="text/html" template="https://www.gutenberg.org/html?q={searchTerms}"/>
<Url type="application/atom+xml;profile=opds-catalog;kind=acquisition" method="POST" template="https://www.gutenberg.org/post?q={searchTerms}"/>
<Url type="application/atom+xml;profile=opds-catalog;kind=acquisition" template="../ebooks/search.opds/?query={searchTerms}"/>
</OpenSearchDescription>'''
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, osd, {}),
            SEARCH_URL: (200, SEARCH_FEED, {}),
        }
        host, _ = boot(catalog(routes, log))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        self.assertIn('Alice in Wonderland', host.texts())
        osd_headers = [headers for url, headers in log if url == OSD_URL]
        self.assertEqual(len(osd_headers), 1, log)
        self.assertEqual(osd_headers[0].get('Accept'), 'application/opensearchdescription+xml')

    def test_back_from_search_clears_the_feed_search_bar(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, OSD, {}),
            SEARCH_URL: (200, SEARCH_FEED, {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        self.assertIn('alice', host.texts())
        host.key('back')
        texts = host.texts()
        self.assertIn('Book, author, subject…', texts)
        self.assertNotIn('alice', texts, 'the feed search bar clears when leaving search')

    def test_search_results_navigate_and_come_back(self):
        search_feed = b'''<feed xmlns="http://www.w3.org/2005/Atom"><title>Search: alice</title>
<entry><title>More Alice</title>
<link rel="subsection" type="application/atom+xml" href="https://www.gutenberg.org/ebooks/search.opds/?sort_order=downloads"/>
</entry>
<entry><title>Alice in Wonderland</title><author><name>Lewis Carroll</name></author>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/1.epub"/>
</entry></feed>'''
        nav_feed = (b'<feed><title>Alice Shelf</title><entry><title>Alice Book</title>'
                    b'<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                    b'href="https://books.example.com/2.epub"/></entry></feed>')
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            OSD_URL: (200, OSD, {}),
            SEARCH_URL: (200, search_feed, {}),
            SHELF_URL: (200, nav_feed, {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        host.tap_label('More Alice')
        self.assertIn('Alice Shelf', host.texts(), 'a navigation entry opens its feed')
        host.key('back')
        self.assertIn('More Alice', host.texts(), 'back returns to the search results')
        self.assertTrue(any('alice' in t for t in host.texts()), 'the query is restored')
        host.tap_label('Alice in Wonderland')
        self.assertIn('Download', host.texts())
        host.key('back')
        self.assertIn('More Alice', host.texts(), 'back from a book returns to the search results')
        host.key('back')
        self.assertIn('Project Gutenberg', host.texts())

    def test_retry_reopens_the_feed_that_failed(self):
        attempts = []

        def shelf(url, headers):
            attempts.append(url)
            if len(attempts) == 1:
                return 500, b'boom', {}
            return 200, b'<feed><title>Shelf Again</title></feed>', {}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: shelf,
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        self.assertIn('Try again', host.texts())
        host.tap_label('Try again')
        self.assertIn('Shelf Again', host.texts())
        self.assertEqual(attempts, [SHELF_URL, SHELF_URL])

    def test_a_slow_response_after_back_is_ignored(self):
        holder = {'fired': False, 'error': None}

        def slow(url, headers):
            host = holder.get('host')
            if host is not None:
                try:
                    host.fire('key', 'up', key='back')
                    holder['fired'] = True
                except Exception as err:
                    holder['error'] = err
            return 200, fixture('gutenberg_search.opds'), {}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: slow,
        }
        host, _ = boot(catalog(routes))
        holder['host'] = host
        host.tap_label('Popular')
        if not holder['fired']:
            self.skipTest(f'cannot re-enter the app from the net stub: {holder["error"]}')
        texts = host.texts()
        self.assertIn('Project Gutenberg', texts)
        self.assertNotIn('Books: alice', texts, 'the late response must not replace the feed')

    def test_the_shelf_loader_fills_the_view(self):
        holder, seen = {}, {}

        def slow(url, headers):
            host = holder['host']
            host.draw()
            seen['calls'] = host.calls()
            return 200, fixture('gutenberg_search.opds'), {}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: slow,
        }
        host, _ = boot(catalog(routes))
        holder['host'] = host
        try:
            host.tap_label('Popular')
        except Exception as err:
            self.skipTest(f'cannot re-enter the app from the net stub: {err}')
        labels = [c for c in seen['calls'] if c[0] == b'text' and c[3] == 'Loading…'.encode()]
        self.assertEqual(len(labels), 1, 'only the full-view loader is drawn')
        self.assertLess(int(labels[0][2]), 600, 'the loader sits in the middle, not the footer')

    def test_basic_auth_is_sent_and_a_401_is_explained(self):
        log = []
        good = catalog({CALIBRE_URL: (200, fixture('gutenberg_root.opds'), {})}, log)
        host, _ = boot(good, settings=settings_text(CALIBRE_URL, 'dylan', 'secret'))
        self.assertIn('Popular', host.texts())
        auth = [h.get('Authorization') for u, h in log if u.startswith(CALIBRE_URL)][0]
        self.assertEqual(auth, 'Basic ' + base64.b64encode(b'dylan:secret').decode())

        host2, _ = boot(catalog({CALIBRE_URL: (401, b'', {})}),
                        settings=settings_text(CALIBRE_URL, 'dylan', 'wrong'))
        self.assertIn('Wrong user name or password', host2.texts())

    def test_download_requests_the_acquisition_type(self):
        payload = b'PK\x03\x04' + b'epub data ' * 100
        typed = 'https://books.example.com/typed.epub'
        untyped = 'https://books.example.com/untyped.fb2'
        feed = (
            b'<feed><title>Types</title>'
            b'<entry><title>Typed Book</title>'
            b'<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="'
            + typed.encode()
            + b'"/></entry>'
            b'<entry><title>Untyped Book</title>'
            b'<link rel="http://opds-spec.org/acquisition" href="' + untyped.encode() + b'"/></entry>'
            b'</feed>'
        )
        log = []
        routes = {
            ROOT_URL: (200, feed, {}),
            typed: (200, payload, {}),
            untyped: (200, b'<FictionBook/>', {}),
        }
        host, work = boot(catalog(routes, log))
        host.tap_label('Typed Book')
        host.tap_label('Download')
        host.key('back')
        host.tap_label('Untyped Book')
        host.tap_label('Download')
        accepts = {url: headers.get('Accept') for url, headers in log if url in (typed, untyped)}
        self.assertEqual(accepts.get(typed), 'application/epub+zip')
        self.assertEqual(accepts.get(untyped), '*/*')
        self.assertEqual(len(list((work / 'user' / 'Downloads').iterdir())), 2)

    def test_redirected_feed_resolves_relative_links_against_final_url(self):
        final_url = 'https://www.gutenberg.org/moved/feed.opds'
        payload = b'PK\x03\x04' + b'redirected data ' * 100
        feed = b'''<feed><title>Moved</title>
<entry><title>Moved Book</title>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="book.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (302, b'', {'Location': final_url}),
            final_url: (200, feed, {}),
            'https://www.gutenberg.org/moved/book.epub': (200, payload, {}),
        }
        host, work = boot(catalog(routes))
        self.assertIn('Moved Book', host.texts())
        host.tap_label('Moved Book')
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].read_bytes(), payload)

    def test_download_writes_to_the_chosen_folder(self):
        payload = b'PK\x03\x04' + b'epub data ' * 200
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, payload, {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].read_bytes(), payload)
        self.assertTrue(any('Saved' in t for t in host.texts()))
        self.assertEqual(saved[0].name, "Alice's Adventures in Wonderland.epub")
        panel = [c for c in host.calls() if c[0] == b'rect' and c[5] is not None and c[5][b'fill']
                 and c[5][b'color'] == 0]
        self.assertTrue(panel, 'the notification has a paper background')
        border = [c for c in host.calls() if c[0] == b'rect' and c[5] is not None
                  and c[5][b'line_width'] == 3]
        self.assertTrue(border, 'the notification has a border')
        host.advance(3000)
        self.assertFalse(any('Saved' in t for t in host.texts()))
        self.assertTrue(saved[0].name.endswith('.epub'))


    def test_leaving_cancels_work_and_flushes_logs(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (404, b'missing', {}),
        }
        host, work = boot(catalog(routes), settings=settings_text(ROOT_URL, log='debug'))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        host.leave()
        logfile = work / 'app' / 'opds.log'
        self.assertTrue(logfile.exists(), 'leave flushes the log file')
        self.assertIn('leaving', logfile.read_text())

    def test_leaving_releases_runtime_images_and_allows_reuse(self):
        list_feed = b'''<feed><title>Lifecycle</title>
<entry><title>Lifecycle Book</title><author><name>Ann Author</name></author>
<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://covers.example.com/lifecycle.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/lifecycle.epub"/>
</entry></feed>'''
        routes = {
            ROOT_URL: (200, list_feed, {}),
            'https://covers.example.com/lifecycle.jpg': (200, jpeg(300, 450), {}),
        }
        host, _ = boot(catalog(routes))
        self.assertIn('image', kinds(host))
        host.tap_label('Lifecycle Book')
        self.assertIn('Download', host.texts())
        images = [c for c in host.calls() if c[0] in (b'image', 'image')]
        self.assertEqual(len(images), 2, 'the frame and cover are drawn')
        cover = images[1]
        host.tap(
            int(cover[2]) + int(cover[4][b'w']) // 2,
            int(cover[3]) + int(cover[4][b'h']) // 2,
        )
        for _ in range(10):
            host.advance(50)
            host.draw()
        self.assertNotIn('Download', host.texts(), 'the cover is open fullscreen')
        self.assertEqual(len(host.live_images), 3, 'row, frame and fullscreen covers are live')
        host.leave()
        self.assertEqual(host.live_images, set(), 'leave releases all runtime images')
        host.g.on_load(host.g.ctx)
        host.draw()
        self.assertIn('www.gutenberg.org', host.texts())
        back = '(function() return on_input(ctx, {type="key", key="back", phase="up"}) end)()'
        self.assertFalse(host.L.eval(back), 'leave clears stale fullscreen cover state')
        tap_first_source(host)
        self.assertIn('Lifecycle Book', host.texts())
        host.tap_label('Lifecycle Book')
        images = [c for c in host.calls() if c[0] in (b'image', 'image')]
        self.assertEqual(len(images), 2, 'the frame and cover decode again after release')
        self.assertEqual(len(host.live_images), 2, 'fresh runtime images are tracked again')
        self.assertIn('Download', host.texts())

    def test_a_notification_slides_in(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, b'PK\x03\x04' + b'epub data ' * 200, {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')

        def note_y():
            for c in host.calls():
                if c[0] == b'text' and b'Saved' in c[3]:
                    return int(c[2])

        first = note_y()
        host.advance(120)
        host.draw()
        self.assertGreater(note_y(), first)


    def test_a_malformed_content_range_is_refused(self):
        payload = b'PK\x03\x04' + b'epub data ' * 200
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (206, payload, {'content-range': 'bytes 0-*/100'}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        self.assertIn('Download failed', host.texts())
        self.assertEqual(list((work / 'user' / 'Downloads').iterdir()), [])

    def test_a_non_zip_epub_is_refused(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, b'not an epub at all', {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        self.assertIn('Download failed', host.texts())
        self.assertEqual(list((work / 'user' / 'Downloads').iterdir()), [])

    def test_a_failed_redownload_keeps_the_old_file(self):
        old = b'PK\x03\x04' + b'old data ' * 200
        big = b'PK\x03\x04' + b'new data ' * 40000
        state = {'mode': 'old'}

        def epub(url, headers):
            if state['mode'] == 'old':
                return 200, old, {}
            r = headers.get('Range', '')
            a, _ = map(int, r.replace('bytes=', '').split('-'))
            if a == 0:
                return 206, big[:131072], {'content-range': f'bytes 0-131071/{len(big)}'}
            return 500, b'boom', {}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: epub,
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(saved[0].read_bytes(), old)
        host.advance(3000)
        state['mode'] = 'fail'
        host.tap_label('Download')
        host.tap_label('Yes')
        self.assertIn('Download failed', host.texts())
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, 'the temp file is removed')
        self.assertEqual(saved[0].read_bytes(), old, 'the old copy survives a failed redownload')

    def test_back_cancels_a_running_download(self):
        holder = {'fired': False, 'error': None}

        def slow(url, headers):
            host = holder.get('host')
            if host is not None and not holder['fired']:
                try:
                    host.fire('key', 'up', key='back')
                    holder['fired'] = True
                except Exception as err:
                    holder['error'] = err
            return 200, b'PK\x03\x04' + b'x' * 100, {}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: slow,
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        holder['host'] = host
        host.tap_label('Download')
        if not holder['fired']:
            self.skipTest(f'cannot re-enter the app from the net stub: {holder["error"]}')
        self.assertEqual(list((work / 'user' / 'Downloads').iterdir()), [], 'no partial download remains')
        self.assertNotIn('Downloading', ' '.join(host.texts()))

    def test_downloading_an_existing_file_asks_first(self):
        first = b'PK\x03\x04' + b'one ' * 300
        second = b'PK\x03\x04' + b'two ' * 400
        served = {'body': first}

        def epub(url, headers):
            return 200, served['body'], {}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: epub,
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(saved[0].read_bytes(), first)

        served['body'] = second
        host.tap_label('Download')
        self.assertIn('Redownload', ' '.join(host.texts()))
        host.tap_label('No')
        self.assertEqual(saved[0].read_bytes(), first, 'No leaves the file alone')

        host.tap_label('Download')
        host.tap_label('Yes')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, 'Yes replaces the file')
        self.assertEqual(saved[0].read_bytes(), second)

    def test_a_notification_can_be_tapped_away(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, b'PK\x03\x04' + b'epub data ' * 200, {}),
        }
        host, _ = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        label = [c for c in host.calls() if c[0] == b'text' and b'Saved' in c[3]][0]
        host.tap(int(label[1]) + 2, int(label[2]) + 2)
        self.assertFalse(any('Saved' in t for t in host.texts()))

    def test_downloads_every_supported_file_type(self):
        cases = [
            ('application/epub+zip', '.epub', b'PK\x03\x04' + b'epub data'),
            ('application/pdf', '.pdf', b'%PDF-1.4\n1 0 obj\n'),
            ('text/plain', '.txt', b'plain text\n'),
            ('text/html', '.html', b'<html><body>hi</body></html>'),
            ('application/x-mobipocket-ebook', '.mobi', b'BOOKMOBI' + b'\0' * 20),
            ('application/vnd.amazon.ebook', '.azw', b'BOOKMOBI' + b'\1' * 20),
            ('application/x-fictionbook+xml', '.fb2', b'<FictionBook/>'),
            ('application/vnd.comicbook+zip', '.cbz', b'PK\x03\x04' + b'comic'),
            ('application/x-djvu', '.djvu', b'AT&TFORM' + b'\0' * 20),
            ('application/rtf', '.rtf', b'{\\rtf1 hello}'),
        ]
        for i, (mime, ext, payload) in enumerate(cases):
            url = f'https://books.example.com/file{i}'
            title = f'Type {i}'
            feed = ('<feed><title>Types</title><entry>'
                    f'<title>{title}</title>'
                    f'<link rel="http://opds-spec.org/acquisition" type="{mime}" href="{url}"/>'
                    '</entry></feed>').encode()
            host, work = boot(catalog({ROOT_URL: (200, feed, {}), url: (200, payload, {})}))
            host.tap_label(title)
            host.tap_label('Download')
            saved = list((work / 'user' / 'Downloads').iterdir())
            self.assertEqual(len(saved), 1, (mime, saved, host.texts()))
            self.assertEqual(saved[0].name, title + ext, mime)
            self.assertEqual(saved[0].read_bytes(), payload, mime)

    def test_download_names_sanitize_the_full_title(self):
        cases = [
            ('A: B/C*D?"E<F>G|H~I.  ', 'A B C D E F G H I.epub'),
            ('.Hidden Book. ', 'Hidden Book.epub'),
            ('CON', 'CON_.epub'),
            ('COM1.foo', 'COM1_.foo.epub'),
            ('Café 😀', 'Café 😀.epub'),
            ('é' * 100, 'é' * 61 + '.epub'),
            ('😀' * 40, '😀' * 30 + '.epub'),
        ]
        reserved = {'CON', 'PRN', 'AUX', 'NUL',
                    *[f'COM{i}' for i in range(1, 10)], *[f'LPT{i}' for i in range(1, 10)]}
        payload = b'PK\x03\x04' + b'epub data'
        for i, (title, expected) in enumerate(cases):
            escaped = title.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
            url = f'https://books.example.com/file{i}.epub'
            feed = ('<feed><title>Names</title><entry>'
                    f'<title>{escaped}</title>'
                    f'<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="{url}"/>'
                    '</entry></feed>').encode()
            host, work = boot(catalog({ROOT_URL: (200, feed, {}), url: (200, payload, {})}))
            host.tap(200, 140)
            self.assertIn('Download', host.texts())
            host.tap_label('Download')
            saved = list((work / 'user' / 'Downloads').iterdir())
            self.assertEqual(len(saved), 1, (title, saved, host.texts()))
            name = saved[0].name
            self.assertEqual(name, expected, title)
            self.assertLessEqual(len(name.encode('utf-8')), 128)
            self.assertFalse(name.startswith('.'))
            self.assertFalse(name.endswith(('.', ' ')))
            self.assertFalse(any(c in name for c in '/\\:*?"<>|~'))
            self.assertNotIn(name.split('.', 1)[0].upper(), reserved)

    def test_octet_stream_falls_back_to_the_url_extension(self):
        url = 'https://books.example.com/book.fb2'
        payload = b'<FictionBook/>'
        feed = ('<feed><title>Types</title><entry><title>Fallback Book</title>'
                '<link rel="http://opds-spec.org/acquisition" type="application/octet-stream" '
                f'href="{url}"/></entry></feed>').encode()
        host, work = boot(catalog({ROOT_URL: (200, feed, {}), url: (200, payload, {})}))
        host.tap_label('Fallback Book')
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(saved[0].name, 'Fallback Book.fb2')
        self.assertEqual(saved[0].read_bytes(), payload)

    def test_a_redirected_download_saves_the_real_file(self):
        payload = b'PK\x03\x04' + b'epub data ' * 400
        real = 'https://cdn.example.com/alice.epub'
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (302, b'<html>moved</html>', {'Location': real}),
            real: (200, payload, {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].read_bytes(), payload)

    def test_an_html_error_page_is_not_saved_as_a_book(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, b'<!DOCTYPE HTML><html><title>302 Found</title></html>', {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        self.assertIn('Download failed', host.texts())
        self.assertEqual(list((work / 'user' / 'Downloads').iterdir()), [])

    def test_download_in_range_parts(self):
        payload = b'PK' + bytes(range(256)) * 2048
        part = 65536

        def ranged(url, headers):
            r = headers.get('Range')
            if not r:
                return 200, payload, {}
            a, b = r.replace('bytes=', '').split('-')
            a, b = int(a), min(int(b), len(payload) - 1)
            return 206, payload[a:b + 1], {'content-range': f'bytes {a}-{b}/{len(payload)}'}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: ranged,
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(saved[0].read_bytes(), payload)

    def test_download_survives_the_host_body_cap(self):
        payload = b'PK' + bytes(range(256)) * 1200

        def ranged(url, headers):
            r = headers.get('Range')
            if not r:
                return 200, payload, {}
            a, b = r.replace('bytes=', '').split('-')
            a, b = int(a), min(int(b), len(payload) - 1)
            return 206, payload[a:b + 1], {'content-range': f'bytes {a}-{b}/{len(payload)}'}

        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: ranged,
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(saved[0].read_bytes(), payload)

    def test_a_truncated_whole_file_download_is_refused(self):
        payload = b'PK' + b'x' * 300000
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, payload, {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        self.assertIn('Download failed', host.texts())
        self.assertEqual(list((work / 'user' / 'Downloads').iterdir()), [])

    def test_settings_edit_a_source(self):
        log = []
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            CALIBRE_URL: (200, fixture('gutenberg_root.opds'), {}),
        }
        host, work = boot(catalog(routes, log))
        host.tap_label('Settings')
        host.tap_label('Edit')
        host.tap_label(ROOT_URL)
        self.assertEqual(host.initial_text(), ROOT_URL)
        host.type_text(CALIBRE_URL)
        host.key('back')
        host.key('back')
        self.assertTrue(any(u.startswith(CALIBRE_URL) for u, _ in log), log)
        self.assertIn(CALIBRE_URL, (work / 'app' / 'settings.txt').read_text())

    def test_two_sources_and_switching(self):
        stored = ('v=2\nactive=1\nfolder=Downloads\ns.1.name=First\ns.1.url=' + ROOT_URL +
                  '\ns.2.name=Second\ns.2.url=' + CALIBRE_URL + '\n')
        log = []
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            CALIBRE_URL: (200, fixture('gutenberg_book.opds'), {}),
        }
        host, work = boot(catalog(routes, log), settings=stored, enter=False)
        self.assertIn('First', host.texts())
        self.assertIn('Second', host.texts())
        host.tap_label('Second')
        self.assertTrue(any(u.startswith(CALIBRE_URL) for u, _ in log), log)
        self.assertIn("Alice's Adventures in Wonderland", host.texts())
        self.assertIn('active=2', (work / 'app' / 'settings.txt').read_text(), 'the choice is saved')
        host.key('back')
        self.assertIn('First', host.texts())
        self.assertIn('Second', host.texts())
        host.tap_label('First')
        self.assertTrue(any(u.startswith(ROOT_URL) for u, _ in log), log)

    def test_two_real_catalogs_stay_listed(self):
        stored = ('v=2\nactive=1\nfolder=Downloads\ns.1.name=Gutenberg\ns.1.url=' + ROOT_URL +
                  '\ns.2.name=Wolne\ns.2.url=' + WOLNE_URL + '\n')
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            WOLNE_URL: (200, fixture('wolne.opds'), {}),
        }
        host, _ = boot(catalog(routes), settings=stored, enter=False)
        texts = host.texts()
        self.assertIn('Gutenberg', texts)
        self.assertIn('Wolne', texts)
        host.tap_label('Wolne')
        self.assertIn('Wolne Lektury', host.texts())
        host.key('back')
        texts = host.texts()
        self.assertIn('Gutenberg', texts)
        self.assertIn('Wolne', texts)
        host.tap_label('Gutenberg')
        self.assertIn('Project Gutenberg', host.texts())


    def test_deleting_a_source_asks_for_confirmation(self):
        stored = ('v=2\nactive=1\nfolder=Downloads\ns.1.name=First\ns.1.url=' + ROOT_URL +
                  '\ns.2.name=Second\ns.2.url=' + CALIBRE_URL + '\n')
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            CALIBRE_URL: (200, fixture('gutenberg_root.opds'), {}),
        }
        host, work = boot(catalog(routes), settings=stored, enter=False)
        host.tap_label('Settings')
        edits = [c for c in host.calls() if c[0] == b'text' and c[3] == b'Edit']
        host.tap(int(edits[0][1]) + 4, int(edits[0][2]) + 8)
        host.tap_label('Delete')
        self.assertIn('Delete First?', ' '.join(host.texts()))
        host.tap_label('No')
        self.assertIn('Second', (work / 'app' / 'settings.txt').read_text())
        host.tap_label('Delete')
        host.tap_label('Yes')
        stored = (work / 'app' / 'settings.txt').read_text()
        self.assertIn('s.1.name=Second', stored)
        self.assertNotIn('s.2.name=', stored)

    def test_adding_a_source_applies_when_selected(self):
        log = []
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            WOLNE_URL: (200, fixture('wolne.opds'), {}),
        }
        host, _ = boot(catalog(routes, log), enter=False)
        host.tap_label('Settings')
        host.tap_label('Add source')
        host.tap_label('Catalog address')
        host.type_text(WOLNE_URL)
        host.key('back')
        self.assertIn('New source', host.texts())
        host.key('back')
        host.tap_label('New source')
        self.assertTrue(any(u.startswith(WOLNE_URL) for u, _ in log), log)
        self.assertIn('Wolne Lektury', host.texts())

    def test_a_feed_bigger_than_the_host_body_cap_parses(self):
        parts = ['<feed><title>Big</title>']
        for i in range(1, 70):
            parts.append('<entry><title>Book %d</title><content>%s</content>'
                         '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                         'href="https://books.example.com/%d.epub"/></entry>' % (i, 'x' * 2500, i))
        parts.append('</feed>')
        big = ''.join(parts).encode()
        self.assertGreater(len(big), 131072)
        host, _ = boot(catalog({ROOT_URL: (200, big, {})}))
        texts = host.texts()
        self.assertIn('Book 1', texts)
        self.assertFalse(any(t.startswith('Error') for t in texts), texts)

    def test_a_huge_feed_pages_instead_of_failing(self):
        parts = ['<feed><title>Huge</title>']
        for i in range(1, 401):
            parts.append(
                '<entry><title>Book %d</title><content>%s</content>'
                '<link rel="http://opds-spec.org/acquisition" href="https://books.example.com/%d.epub"/>'
                '</entry>' % (i, 'x' * 2500, i)
            )
        parts.append('</feed>')
        host, _ = boot(catalog({ROOT_URL: (200, ''.join(parts).encode(), {})}))
        texts = host.texts()
        self.assertIn('Book 1', texts)
        self.assertIn('Next', texts)
        self.assertIn('1/', ' '.join(texts))
        self.assertEqual(host.longtask[0], 'start', 'long work announces itself')
        self.assertEqual(host.longtask[-1], 'stop', 'and releases the watchdog')
        self.assertGreater(host.longtask.count('feed'), 1, 'the scan feeds the watchdog as it goes')
        host.tap_label('Next')
        self.assertIn('Book 8', host.texts())
        self.assertNotIn('Book 1', host.texts())
        host.tap_label('Previous')
        self.assertIn('Book 1', host.texts())

    def test_a_huge_feed_extends_budget_without_longtask(self):
        parts = ['<feed><title>Huge</title>']
        for i in range(1, 31):
            parts.append(
                '<entry><title>Book %d</title><content>%s</content>'
                '<link rel="http://opds-spec.org/acquisition" href="https://books.example.com/%d.epub"/>'
                '</entry>' % (i, 'x' * 2500, i)
            )
        parts.append('</feed>')
        host, _ = boot(catalog({ROOT_URL: (200, ''.join(parts).encode(), {})}), enter=False)
        host.g.ctx.longtask = None
        tap_first_source(host)
        self.assertIn('Book 1', host.texts())
        self.assertGreater(host.longtask.count('budget'), 1, 'the scan extends the host budget as it goes')
        self.assertNotIn('start', host.longtask, 'no longtask is started when the host lacks it')

    def test_a_download_with_logging_exports_a_log(self):
        payload = b'PK\x03\x04' + b'epub data ' * 400
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, payload, {}),
        }
        host, work = boot(catalog(routes), settings=settings_text(ROOT_URL, log='debug'))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        self.assertEqual(len(list((work / 'user' / 'Downloads').iterdir())), 1)
        host.key('back')
        host.tap_label('Settings')
        host.tap_label('Diagnostics')
        self.assertIn('DEBUG', host.texts())
        host.tap_label('Export logs')
        logfile = work / 'app' / 'opds.log'
        self.assertTrue(logfile.exists())
        text = logfile.read_text()
        self.assertIn('net', text)
        self.assertIn(EPUB_URL, text)


    def test_cancelling_text_input_keeps_values(self):
        routes = {ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}
        host, work = boot(catalog(routes))
        host.tap_label('Settings')
        host.tap_label('Save to')
        host.cancel_text()
        host.tap_label('Edit')
        host.tap_label('Catalog address')
        host.cancel_text()
        host.key('back')
        host.tap_label('Theme')
        stored = (work / 'app' / 'settings.txt').read_text()
        self.assertIn('folder=Downloads', stored)
        self.assertIn('s.1.url=' + ROOT_URL, stored)
        self.assertNotIn('folder=', stored.replace('folder=Downloads', ''))

    def test_invalid_save_folder_is_ignored(self):
        routes = {ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}
        host, work = boot(catalog(routes))
        host.tap_label('Settings')
        host.tap_label('Save to')
        host.type_text('../escape')
        host.tap_label('Theme')
        stored = (work / 'app' / 'settings.txt').read_text()
        self.assertIn('folder=Downloads', stored)
        self.assertNotIn('escape', stored)

    def test_switching_sources_drops_the_old_search_template(self):
        a_feed = (b'<feed><title>A</title>'
                  b'<link rel="search" type="application/opensearchdescription+xml" href="https://a.example/osd.xml"/>'
                  b'</feed>')
        b_feed = (b'<feed><title>B</title>'
                  b'<link rel="search" type="application/opensearchdescription+xml" href="https://b.example/osd.xml"/>'
                  b'</feed>')
        osd = (b'<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">'
               b'<Url type="application/atom+xml" template="https://a.example/find?q={searchTerms}"/>'
               b'</OpenSearchDescription>')
        results = b'<feed><title>Results</title></feed>'
        stored = ('v=2\nactive=1\nfolder=Downloads\ns.1.name=Alpha\ns.1.url=https://a.example/opds/'
                  '\ns.2.name=Beta\ns.2.url=https://b.example/opds/\n')
        log = []
        routes = {
            'https://a.example/opds/': (200, a_feed, {}),
            'https://a.example/osd.xml': (200, osd, {}),
            'https://a.example/find?q=alice': (200, results, {}),
            'https://b.example/opds/': (200, b_feed, {}),
            'https://b.example/osd.xml': (500, b'no', {}),
            'https://b.example/opds/search?query=alice': (200, results, {}),
        }
        host, _ = boot(catalog(routes, log), settings=stored, enter=False)
        host.tap_label('Alpha')
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        self.assertTrue(any(u.startswith('https://a.example/find') for u, _ in log), log)
        host.key('back')
        host.key('back')
        host.tap_label('Beta')
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        urls = [u for u, _ in log]
        self.assertTrue(any(u.startswith('https://b.example/opds/search') for u in urls), urls)
        self.assertEqual(sum(1 for u in urls if u.startswith('https://a.example/find')), 1,
                         'the old source template is not reused')


    def test_a_failed_cover_is_retried_after_returning_to_the_feed(self):
        attempts = []
        list_feed = b'''<feed><title>Library</title>
<entry><title>Retry Cover</title>
<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="https://covers.example.com/retry.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''

        def cover(url, headers):
            attempts.append(url)
            if len(attempts) == 1:
                return 500, b'not yet', {}
            return 200, jpeg(), {}

        routes = {
            ROOT_URL: (200, list_feed, {}),
            'https://covers.example.com/retry.jpg': cover,
        }
        host, work = boot(catalog(routes))
        self.assertEqual(len(attempts), 1, 'the first cover fetch is attempted')
        self.assertEqual(list((work / 'app').glob('k*.tmp')), [], 'failed cover temp is removed')
        host.tap_label('Retry Cover')
        self.assertIn('Download', host.texts())
        host.key('back')
        self.assertIn('Retry Cover', host.texts())
        self.assertGreaterEqual(len(attempts), 2, 'returning to the feed retries the failed cover')
        self.assertIn('image', kinds(host))

    def test_a_coverless_book_back_returns_to_the_feed(self):
        list_feed = b'''<feed><title>Library</title>
<entry><title>Plain Book</title>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        host, _ = boot(catalog({ROOT_URL: (200, list_feed, {})}))
        host.tap_label('Plain Book')
        self.assertIn('Download', host.texts())
        host.tap(240, 200)
        self.assertIn('Download', host.texts(), 'tapping the placeholder keeps the book page')
        host.key('back')
        self.assertIn('Plain Book', host.texts(), 'one back press returns to the feed')

    def test_search_page_two_loads_covers(self):
        entries, routes = [], {}
        for i in range(1, 16):
            url = f'https://covers.example.com/{i}.jpg'
            routes[url] = (200, jpeg(), {})
            entries.append(
                f'<entry><title>Found {i}</title>'
                '<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" '
                f'href="{url}"/>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                f'href="https://books.example.com/{i}.epub"/></entry>')
        routes[ROOT_URL] = (200, fixture('gutenberg_root.opds'), {})
        routes[OSD_URL] = (200, OSD, {})
        routes[SEARCH_URL] = (200, f'<feed><title>Search</title>{"".join(entries)}</feed>'.encode(), {})
        log = []
        host, _ = boot(catalog(routes, log))
        host.tap_label('Book, author, subject…')
        host.type_text('alice')
        host.draw()
        self.assertIn('Found 1', host.texts())
        host.tap_label('Next')
        self.assertIn('Found 8', host.texts())
        self.assertTrue(any(u == 'https://covers.example.com/8.jpg' for u, _ in log),
                        'page two queues its cover thumbnails')
        self.assertIn('image', kinds(host))

    def test_login_failure_is_retried_for_the_next_cover(self):
        uuid = '89918438-a875-42e1-bad3-e1e9c56226ad'
        feed = ('<feed><title>CWA</title>'
                + ''.join(
                    f'<entry><title>Session Book {i}</title>'
                    f'<id>urn:uuid:{uuid[:-1]}{i}</id>'
                    '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                    f'href="https://books.example.com/{i}.epub"/>'
                    '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                    f'href="https://calibre.example.com/opds/cover/{i}"/></entry>'
                    for i in (7, 8))
                + '</feed>').encode()
        logins = []

        def cwa(url, headers, method='GET', payload=None):
            if url == 'https://calibre.example.com/login' and method == 'GET':
                logins.append(url)
                if len(logins) == 1:
                    return 503, b'no', {}
                return 200, b'<input type="hidden" name="csrf_token" value="tok">', {
                    'set-cookie': 'session=anon; Path=/'
                }
            if url == 'https://calibre.example.com/login' and method == 'POST':
                return 302, b'', {'set-cookie': 'remember_token=r1; Path=/; HttpOnly'}
            if url.endswith('/sm'):
                if 'session=auth' in (headers.get('Cookie') or ''):
                    return 200, webp(140, 140), {'content-type': 'image/webp'}
                return 404, b'no', {}
            return 200, webp(340, 510), {'content-type': 'image/webp'}

        def library(url, headers, method='GET', payload=None):
            return 200, feed, {'set-cookie': 'session=auth; Path=/; HttpOnly'}

        routes = {
            'https://calibre.example.com/opds/cover/7': cwa,
            'https://calibre.example.com/opds/cover/8': cwa,
            'https://calibre.example.com/cover/7/sm': cwa,
            'https://calibre.example.com/cover/8/sm': cwa,
            'https://calibre.example.com/login': cwa,
            CALIBRE_URL: library,
        }
        host, _ = boot(catalog(routes), settings=settings_text(CALIBRE_URL, 'u', 'p'))
        self.assertIn('Session Book 7', host.texts())
        self.assertGreaterEqual(len(logins), 2, 'a transient login failure is retried for the next cover')
        self.assertIn('image', kinds(host))

    def test_swiping_the_shelf_pages(self):
        parts = ['<feed><title>Long</title>']
        for i in range(1, 30):
            parts.append(
                f'<entry><title>Book {i}</title>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                f'href="https://books.example.com/{i}.epub"/></entry>'
            )
        parts.append('</feed>')
        host, _ = boot(catalog({ROOT_URL: (200, ''.join(parts).encode(), {})}))
        self.assertIn('Book 1', host.texts())
        host.fire('pointer', 'down', 240, 500)
        host.fire('pointer', 'up', 240, 240, 'swipe')
        host.draw()
        self.assertIn('Book 8', host.texts())
        self.assertNotIn('Book 1', host.texts())
        host.fire('pointer', 'down', 240, 240)
        host.fire('pointer', 'up', 240, 500, 'swipe')
        host.draw()
        self.assertIn('Book 1', host.texts())

    def test_a_long_description_scrolls(self):
        summary = ' '.join(f'line{i}' for i in range(900))
        feed = ('<feed><title>Shelf</title><entry><title>Long Book</title>'
                '<author><name>A. Author</name></author>'
                f'<content type="text">{summary}</content>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/></entry></feed>').encode()
        host, _ = boot(catalog({ROOT_URL: (200, feed, {})}))
        host.tap_label('Long Book')
        before = host.texts()
        host.fire('pointer', 'down', 240, 500)
        host.fire('pointer', 'up', 240, 300, 'swipe')
        host.draw()
        self.assertNotEqual(before, host.texts(), 'the description moved')
        for _ in range(20):
            host.fire('pointer', 'down', 240, 600)
            host.fire('pointer', 'up', 240, 100, 'swipe')
            host.draw()
        self.assertIn('Download', host.texts(), 'still on the book screen')

    def test_side_keys_page_lists(self):
        entries = ''.join(
            f'<entry><title>Book {i}</title>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            f'href="https://books.example.com/{i}.epub"/></entry>'
            for i in range(1, 16)
        )
        feed = f'<feed><title>Many Books</title>{entries}</feed>'.encode()
        host, _ = boot(catalog({ROOT_URL: (200, feed, {})}))
        self.assertIn('1/3', host.texts())
        self.assertIn('Book 1', host.texts())
        host.key('down')
        texts = host.texts()
        self.assertIn('2/3', texts)
        self.assertIn('Book 8', texts)
        self.assertNotIn('Book 1', texts)
        host.key('up')
        texts = host.texts()
        self.assertIn('1/3', texts)
        self.assertIn('Book 1', texts)
        state_event = (
            "(function() return on_input(ctx, {type='key', key='down', state='down'}) end)()"
        )
        host.L.eval(state_event)
        host.draw()
        self.assertIn('2/3', host.texts(), 'single state=down key events also page lists')

    def test_paging_collects_lua_garbage(self):
        entries = ''.join(
            f'<entry><title>Book {i}</title>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            f'href="https://books.example.com/{i}.epub"/></entry>'
            for i in range(1, 16)
        )
        feed = f'<feed><title>Many Books</title>{entries}</feed>'.encode()
        host, _ = boot(catalog({ROOT_URL: (200, feed, {})}))
        host.L.execute("gc_calls = 0; ctx.gc = { collect = function(self) gc_calls = gc_calls + 1 end }")
        host.key('down')
        self.assertGreater(host.L.eval('gc_calls'), 0, 'a page turn collects Lua garbage')
        host.L.execute('ctx.gc = nil')
        host.key('up')
        self.assertIn('Book 1', host.texts(), 'hosts without ctx.gc still page')

    def test_large_feed_scan_collects_lua_garbage(self):
        parts = ['<feed><title>Big</title>']
        for i in range(1, 70):
            parts.append('<entry><title>Book %d</title><content>%s</content>'
                         '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                         'href="https://books.example.com/%d.epub"/></entry>' % (i, 'x' * 2500, i))
        parts.append('</feed>')
        big = ''.join(parts).encode()
        self.assertGreater(len(big), 131072)
        host, _ = boot(catalog({ROOT_URL: (200, big, {})}), enter=False)
        host.L.execute("gc_calls = 0; ctx.gc = { collect = function(self) gc_calls = gc_calls + 1 end }")
        tap_first_source(host)
        self.assertIn('Book 1', host.texts())
        self.assertGreater(host.L.eval('gc_calls'), 1, 'large feeds collect while scanning')

    def test_cover_loads_collect_lua_garbage(self):
        entries, routes = [], {}
        for i in range(1, 16):
            url = f'https://covers.example.com/{i}.jpg'
            routes[url] = (200, jpeg(), {})
            entries.append(
                f'<entry><title>Covered {i}</title>'
                '<link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" '
                f'href="{url}"/>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                f'href="https://books.example.com/{i}.epub"/></entry>')
        routes[ROOT_URL] = (200, f'<feed><title>Many</title>{"".join(entries)}</feed>'.encode(), {})
        host, _ = boot(catalog(routes))
        host.L.execute("gc_calls = 0; ctx.gc = { collect = function(self) gc_calls = gc_calls + 1 end }")
        host.key('down')
        self.assertGreaterEqual(host.L.eval('gc_calls'), 8,
                                'page turns and their completing cover tasks collect')

    def test_side_keys_scroll_book(self):
        summary = ' '.join(f'line{i}' for i in range(900))
        feed = (
            '<feed><title>Shelf</title><entry><title>Long Book</title>'
            '<author><name>A. Author</name></author>'
            f'<content type="text">{summary}</content>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            'href="https://books.example.com/1.epub"/></entry></feed>'
        ).encode()
        host, _ = boot(catalog({ROOT_URL: (200, feed, {})}))
        host.tap_label('Long Book')
        before = host.texts()
        host.key('down')
        after = host.texts()
        self.assertNotEqual(before, after, 'the down key scrolls the book page down')
        host.key('up')
        self.assertEqual(before, host.texts(), 'the up key scrolls the book page back up')
        self.assertIn('Download', host.texts(), 'still on the book screen')

    def test_duplicate_titles_show_their_edition_id(self):
        feed = ('<feed><title>Dupes</title>'
                '<entry><title>Alice</title><id>https://www.gutenberg.org/ebooks/11.opds</id>'
                '<link rel="subsection" type="application/atom+xml" href="/ebooks/11.opds"/></entry>'
                '<entry><title>Alice</title><id>https://www.gutenberg.org/ebooks/928.opds</id>'
                '<link rel="subsection" type="application/atom+xml" href="/ebooks/928.opds"/></entry>'
                '<entry><title>Unique</title><id>https://www.gutenberg.org/ebooks/7.opds</id>'
                '<link rel="subsection" type="application/atom+xml" href="/ebooks/7.opds"/></entry>'
                '</feed>').encode()
        host, _ = boot(catalog({ROOT_URL: (200, feed, {})}))
        texts = host.texts()
        self.assertIn('#11', texts)
        self.assertIn('#928', texts)
        self.assertFalse(any('#7' in t for t in texts))

    def test_halftone_banding_is_used_when_available(self):
        routes = {ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}
        host, _ = boot(catalog(routes))
        self.assertGreater(kinds(host).count('pattern'), 0)
        plain, _ = boot(catalog(routes), pattern=False)
        self.assertEqual(kinds(plain).count('pattern'), 0)

    def test_shell_occlusion_shifts_content_and_taps(self):
        routes = {ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}
        plain, _ = boot(catalog(routes), enter=False)
        inset, _ = boot(catalog(routes), enter=False, occlusion={'top': 20, 'left': 10})

        def pos(host, label):
            for c in host.calls():
                if c[0] == b'text' and c[3] == label.encode():
                    return int(c[1]), int(c[2])

        px, py = pos(plain, 'OPDS Browser')
        ix, iy = pos(inset, 'OPDS Browser')
        self.assertEqual((ix, iy), (px + 10, py + 20))
        inset.tap_label('Settings')
        self.assertIn('Sources', inset.texts())

    def test_right_and_bottom_occlusion_stays_inside(self):
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
        }
        right, bottom = 40, 50
        host, _ = boot(catalog(routes), enter=False, occlusion={'right': right, 'bottom': bottom})
        width, height = 480 - right, 800 - bottom

        def outside(c):
            kind = c[0]
            if kind in (b'rect', b'pattern'):
                x, y, w, h = (int(c[i]) for i in range(1, 5))
                return x < 0 or y < 0 or x + w > width or y + h > height
            if kind == b'line':
                x1, y1, x2, y2 = (int(c[i]) for i in range(1, 5))
                return min(x1, x2) < 0 or min(y1, y2) < 0 or max(x1, x2) > width or max(y1, y2) > height
            if kind == b'text':
                return int(c[1]) < 0 or int(c[2]) < 0 or int(c[1]) > width or int(c[2]) > height
            if kind == b'image':
                x, y, opts = int(c[2]), int(c[3]), c[4]
                return x < 0 or y < 0 or x + int(opts[b'w']) > width or y + int(opts[b'h']) > height
            if kind == b'circle':
                x, y, r = int(c[1]), int(c[2]), int(c[3])
                return x - r < 0 or y - r < 0 or x + r > width or y + r > height
            return False

        def inside(where):
            bad = [c for c in host.calls() if outside(c)]
            self.assertEqual(bad, [], where)

        inside('home')
        tap_first_source(host)
        inside('feed')
        host.tap_label('Popular')
        inside('shelf')
        host.tap_label("Alice's Adventures in Wonderland")
        inside('book page')
        host.key('back')
        host.key('back')
        host.tap_label('Settings')
        inside('settings')

    def test_a_webp_cover_falls_back_to_the_og_jpeg(self):
        uuid = '89918438-a875-42e1-bad3-e1e9c56226ad'
        feed = ('<feed><title>CWA</title><entry><title>Session Book</title>'
                f'<id>urn:uuid:{uuid}</id>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                'href="https://calibre.example.com/opds/cover/7"/></entry></feed>').encode()
        real = jpeg(64, 48)
        seen = []

        def cwa(url, headers, method='GET', payload=None):
            seen.append((url, method, payload))
            if url == 'https://calibre.example.com/login' and method == 'GET':
                return 200, b'<input type="hidden" name="csrf_token" value="tok123">', {
                    'set-cookie': 'session=anon; Path=/; HttpOnly'
                }
            if url == 'https://calibre.example.com/login' and method == 'POST':
                return 302, b'', {'set-cookie': 'remember_token=r1; Path=/; HttpOnly'}
            if url == 'https://calibre.example.com/cover/7/og':
                if 'session=auth' in (headers.get('Cookie') or ''):
                    return 200, real, {'content-type': 'image/jpeg'}
                return 302, b'', {'Location': '/login'}
            return 200, webp(lossless=True), {'content-type': 'image/webp'}

        def library(url, headers, method='GET', payload=None):
            return 200, feed, {'set-cookie': 'session=auth; Path=/; HttpOnly'}

        routes = {
            'https://calibre.example.com/opds/cover/7': cwa,
            'https://calibre.example.com/login': cwa,
            'https://calibre.example.com/cover/7/og': cwa,
            CALIBRE_URL: library,
        }
        host, work = boot(catalog(routes), settings=settings_text(CALIBRE_URL, 'u', 'p'))
        self.assertIn('Session Book', host.texts())
        self.assertEqual(kinds(host).count('image'), 1)
        posts = [x for x in seen if x[1] == 'POST']
        self.assertEqual(len(posts), 1)
        self.assertIn(b'csrf_token=tok123', posts[0][2])
        index = work / 'app' / 'cpack.idx'
        self.assertTrue(index.exists(), 'the packed cache index exists')
        self.assertIn('759018_7 ', index.read_text(), 'the cover is cached under its origin key')
        self.assertTrue(list((work / 'app').glob('pack*.bin')), 'a pack file was written')

        again_log = []
        again_routes = {
            'https://calibre.example.com/opds/cover/7': (200, webp(lossless=True), {}),
            'https://calibre.example.com/login': (503, b'', {}),
            CALIBRE_URL: (200, feed, {}),
        }
        again = Host(ROOT, work, net=catalog(again_routes, again_log))
        tap_first_source(again)
        self.assertEqual(kinds(again).count('image'), 1)
        covers = [u for u, _ in again_log if u == 'https://calibre.example.com/opds/cover/7']
        self.assertEqual(len(covers), 0, 'a cached cover loads from disk without the network')
        again.tap_label('Settings')
        again.tap_label('Diagnostics')
        again.tap_label('Cover cache')
        self.assertFalse(list((work / 'app').glob('pack*.bin')), 'clear removes the pack files')
        self.assertFalse((work / 'app' / 'cpack.idx').exists(), 'clear removes the cache index')
        again.key('back')
        again.key('back')
        again.tap_label('Session Book')
        covers = [u for u, _ in again_log if u == 'https://calibre.example.com/opds/cover/7']
        self.assertEqual(len(covers), 1, 'a cleared cache is fetched again')

    def test_credentials_stay_on_the_source_host(self):
        feed = ('<feed><title>Lib</title><entry><title>Far Cover</title>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                'href="https://covers.example.com/cover/7"/></entry></feed>').encode()
        seen = []

        def far(url, headers, method='GET', payload=None):
            seen.append(dict(headers))
            return 200, webp(lossless=True), {'content-type': 'image/webp'}

        routes = {CALIBRE_URL: (200, feed, {}), 'https://covers.example.com': far}
        host, _ = boot(catalog(routes), settings=settings_text(CALIBRE_URL, 'u', 'p'))
        host.tap_label('Far Cover')
        self.assertTrue(seen, 'the cover host was contacted')
        for headers in seen:
            self.assertNotIn('Authorization', headers)
            self.assertFalse(headers.get('Cookie'))

    def test_a_jpeg_opds_cover_decodes_natively_without_web_login(self):
        feed = ('<feed><title>CWA</title><entry><title>Jpeg Cover</title>'
                '<id>urn:uuid:11111111-2222-3333-4444-555555555555</id>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                'href="https://calibre.example.com/opds/cover/7"/></entry></feed>').encode()
        seen = []

        def library(url, headers, method='GET', payload=None):
            seen.append(url)
            if url.endswith('/opds/cover/7'):
                return 200, jpeg(140, 200), {'content-type': 'image/jpeg'}
            if url == CALIBRE_URL:
                return 200, feed, {}
            return 404, b'no', {}

        host, _ = boot(catalog({CALIBRE_URL: library}), settings=settings_text(CALIBRE_URL))
        self.assertIn('Jpeg Cover', host.texts())
        self.assertEqual(kinds(host).count('image'), 1)
        self.assertFalse(any('/login' in u or u.endswith('/sm') for u in seen), seen)

    def test_a_big_webp_cover_prefers_the_small_variant(self):
        feed = ('<feed><title>CWA</title><entry><title>Small Book</title>'
                '<id>urn:uuid:11111111-2222-3333-4444-555555555555</id>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                'href="https://calibre.example.com/opds/cover/7"/></entry></feed>').encode()
        big = webp(340, 510)
        small = webp(140, 140)
        seen = []

        def cwa(url, headers, method='GET', payload=None):
            seen.append(url)
            if url == 'https://calibre.example.com/login' and method == 'GET':
                return 200, b'<input type="hidden" name="csrf_token" value="tok">', {
                    'set-cookie': 'session=anon; Path=/; HttpOnly'
                }
            if url == 'https://calibre.example.com/login' and method == 'POST':
                return 302, b'', {'set-cookie': 'remember_token=r1; Path=/; HttpOnly'}
            if url == 'https://calibre.example.com/cover/7/sm':
                if 'session=auth' in (headers.get('Cookie') or ''):
                    return 200, small, {'content-type': 'image/webp'}
                return 302, b'', {'Location': '/login'}
            if url == 'https://calibre.example.com/opds/cover/7':
                return 200, big, {'content-type': 'image/webp'}
            return 404, b'not found', {}

        def library(url, headers, method='GET', payload=None):
            return 200, feed, {'set-cookie': 'session=auth; Path=/; HttpOnly'}

        routes = {
            'https://calibre.example.com/opds/cover/7': cwa,
            'https://calibre.example.com/cover/7/sm': cwa,
            'https://calibre.example.com/login': cwa,
            CALIBRE_URL: library,
        }
        host, work = boot(catalog(routes), settings=settings_text(CALIBRE_URL, 'u', 'p'))
        self.assertIn('Small Book', host.texts())
        self.assertEqual(kinds(host).count('image'), 1, 'the small webp cover decodes')
        self.assertIn('https://calibre.example.com/cover/7/sm', seen)
        self.assertNotIn('https://calibre.example.com/cover/7/og', seen, 'the big original is not needed')
        index = work / 'app' / 'cpack.idx'
        self.assertTrue(index.exists() and '759018_7 ' in index.read_text(), 'the cover is cached in the pack')
        self.assertTrue(list((work / 'app').glob('pack*.bin')), 'a pack file was written')

    def test_cover_and_fullscreen_requests_prefer_native_image_formats(self):
        feed = b'''<feed><title>Library</title>
<entry><title>Accept Book</title>
<link rel="http://opds-spec.org/image" type="image/jpeg" href="https://covers.example.com/accept.jpg"/>
<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://books.example.com/a.epub"/>
</entry></feed>'''
        seen = []

        def cover(url, headers):
            seen.append(dict(headers))
            return 200, jpeg(), {}

        routes = {
            ROOT_URL: (200, feed, {}),
            'https://covers.example.com/accept.jpg': cover,
        }
        host, _ = boot(catalog(routes))
        self.assertIn('Accept Book', host.texts())
        self.assertEqual(len(seen), 1, 'the feed cover is fetched')
        host.tap_label('Accept Book')
        book_cover = [c for c in host.calls() if c[0] == b'image'][-1]
        host.tap(int(book_cover[2]) + int(book_cover[4][b'w']) // 2,
                 int(book_cover[3]) + int(book_cover[4][b'h']) // 2)
        for _ in range(10):
            host.advance(50)
            host.draw()
        self.assertGreaterEqual(len(seen), 2, 'fullscreen cover load fetches the image')
        for headers in seen:
            accept = headers.get('Accept', '')
            self.assertEqual(accept, IMAGE_ACCEPT)
            self.assertNotIn('image/webp', accept, 'webp is not explicitly preferred')

    def test_webcover_requests_prefer_native_image_formats(self):
        uuid = '89918438-a875-42e1-bad3-e1e9c56226ad'
        feed = ('<feed><title>CWA</title><entry><title>Session Book</title>'
                f'<id>urn:uuid:{uuid}</id>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                'href="https://calibre.example.com/opds/cover/7"/></entry></feed>').encode()
        real = jpeg(64, 48)
        seen = []

        def cwa(url, headers, method='GET', payload=None):
            seen.append((url, method, dict(headers)))
            if url == 'https://calibre.example.com/login' and method == 'GET':
                return 200, b'<input type="hidden" name="csrf_token" value="tok123">', {
                    'set-cookie': 'session=anon; Path=/; HttpOnly'
                }
            if url == 'https://calibre.example.com/login' and method == 'POST':
                return 302, b'', {'set-cookie': 'remember_token=r1; Path=/; HttpOnly'}
            if url == 'https://calibre.example.com/cover/7/og':
                if 'session=auth' in (headers.get('Cookie') or ''):
                    return 200, real, {'content-type': 'image/jpeg'}
                return 302, b'', {'Location': '/login'}
            return 200, webp(lossless=True), {'content-type': 'image/webp'}

        def library(url, headers, method='GET', payload=None):
            return 200, feed, {'set-cookie': 'session=auth; Path=/; HttpOnly'}

        routes = {
            'https://calibre.example.com/opds/cover/7': cwa,
            'https://calibre.example.com/login': cwa,
            'https://calibre.example.com/cover/7/sm': cwa,
            'https://calibre.example.com/cover/7/og': cwa,
            CALIBRE_URL: library,
        }
        host, _ = boot(catalog(routes), settings=settings_text(CALIBRE_URL, 'u', 'p'))
        self.assertIn('Session Book', host.texts())
        self.assertEqual(kinds(host).count('image'), 1)
        for url in ('https://calibre.example.com/opds/cover/7',
                    'https://calibre.example.com/cover/7/sm',
                    'https://calibre.example.com/cover/7/og'):
            requests = [headers for u, _, headers in seen if u == url]
            self.assertTrue(requests, f'{url} was requested')
            for headers in requests:
                accept = headers.get('Accept', '')
                self.assertEqual(accept, IMAGE_ACCEPT)
                self.assertNotIn('image/webp', accept, 'webp is not explicitly preferred')
        for suffix in ('/sm', '/og'):
            url = 'https://calibre.example.com/cover/7' + suffix
            for u, _, headers in seen:
                if u == url:
                    self.assertIn('session=auth', headers.get('Cookie') or '',
                                  'the web cover keeps its session cookie')

    def test_a_loaded_cover_is_not_fetched_again(self):
        log = []
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes, log))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.key('back')
        host.tap_label("Alice's Adventures in Wonderland")
        covers = [u for u, _ in log if u == COVER_URL]
        self.assertEqual(len(covers), 1, 'the memory cache is reused')

    def test_evicted_covers_are_fetched_again(self):
        log = []
        parts = ['<feed><title>Shelf</title>']
        routes = {}
        for i in range(1, 22):
            url = f'https://covers.example.com/{i}.jpg'
            routes[url] = (200, jpeg(), {})
            parts.append(f'<entry><title>Book {i}</title>'
                         '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                         f'href="https://books.example.com/{i}.epub"/>'
                         f'<link rel="http://opds-spec.org/image" type="image/jpeg" href="{url}"/></entry>')
        parts.append('</feed>')
        routes[ROOT_URL] = (200, ''.join(parts).encode(), {})
        host, _ = boot(catalog(routes, log))
        host.fire('pointer', 'down', 240, 500)
        host.fire('pointer', 'up', 240, 240, 'swipe')
        host.draw()
        host.fire('pointer', 'down', 240, 240)
        host.fire('pointer', 'up', 240, 500, 'swipe')
        host.draw()
        first = [u for u, _ in log if u == 'https://covers.example.com/1.jpg']
        self.assertEqual(len(first), 2, 'the evicted cover is fetched again')

    def test_every_cover_format_renders_or_skips_cleanly(self):
        formats = [
            ('JPEG Book', 'j1.jpg', jpeg()),
            ('PNG Book', 'p1.png', png()),
            ('BMP Book', 'b1.bmp', bmp()),
            ('GIF Book', 'g1.gif', gif()),
            ('WEBP Book', 'w1.webp', webp()),
            ('SVG Book', 's1.svg', b'<svg xmlns="http://www.w3.org/2000/svg"/>'),
        ]
        entries, routes = [], {}
        for i, (title, name, body) in enumerate(formats, 1):
            url = f'https://covers.example.com/{name}'
            routes[url] = (200, body, {})
            entries.append(f'<entry><title>{title}</title>'
                           '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                           f'href="https://books.example.com/{i}.epub"/>'
                           f'<link rel="http://opds-spec.org/image" type="image/jpeg" href="{url}"/></entry>')
        feed = ('<feed><title>Formats</title>' + ''.join(entries) + '</feed>').encode()
        routes[ROOT_URL] = (200, feed, {})
        host, _ = boot(catalog(routes))
        texts = host.texts()
        for title, _, _ in formats:
            self.assertIn(title, texts)
        self.assertEqual(kinds(host).count('image'), 5)

    def test_lazy_image_codecs_load_only_needed_modules(self):
        def gif_feed(name, cover):
            return (
                '<feed><title>Lazy</title><entry><title>' + name + '</title>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="' + cover[1] + '" href="' + cover[0] + '"/>'
                '</entry></feed>'
            ).encode()

        gif_url = 'https://covers.example.com/lazy.gif'
        host, _ = boot(catalog({ROOT_URL: (200, gif_feed('Gif Lazy', (gif_url, 'image/gif')), {}),
                                gif_url: (200, gif(), {})}))
        self.assertIn('Gif Lazy', host.texts())
        self.assertIn('lazy_img_gif', host.requires)
        self.assertIn('lazy_img_png', host.requires)
        self.assertNotIn('lazy_img_jpeg', host.requires)
        self.assertNotIn('lazy_img_webp', host.requires)
        self.assertNotIn('lazy_img_svg', host.requires)

        webp_url = 'https://covers.example.com/lazy.webp'
        host, _ = boot(catalog({ROOT_URL: (200, gif_feed('Webp Lazy', (webp_url, 'image/webp')), {}),
                                webp_url: (200, webp(), {})}), cache_requires=True)
        self.assertIn('Webp Lazy', host.texts())
        self.assertIn('lazy_img_webp', host.requires)
        self.assertIn('lazy_img_png', host.requires)
        self.assertNotIn('lazy_img_jpeg', host.requires)
        self.assertNotIn('lazy_img_gif', host.requires)
        self.assertNotIn('lazy_img_svg', host.requires)

        jpg_url = 'https://covers.example.com/lazy-native.jpg'
        host, _ = boot(catalog({ROOT_URL: (200, gif_feed('Jpeg Native', (jpg_url, 'image/jpeg')), {}),
                                jpg_url: (200, jpeg(), {})}))
        self.assertIn('Jpeg Native', host.texts())
        self.assertEqual(kinds(host).count('image'), 1)
        self.assertEqual(host.requires, [], 'native JPEG does not load any Lua image module')

        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
                                COVER_URL: (200, jpeg(), {})}),
                       fail_requires={'lazy_img_jpeg'})
        self.assertIn('Project Gutenberg', host.texts())

    def test_svg_cover_renders_and_loads_lazily(self):
        svg = (
            b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">'
            b'<rect width="20" height="20" fill="#000000"/></svg>'
        )
        url = 'https://covers.example.com/vector.svg'
        feed = (
            '<feed><title>SVG</title><entry><title>SVG Book</title>'
            '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
            'href="https://books.example.com/1.epub"/>'
            '<link rel="http://opds-spec.org/image" type="image/svg+xml" href="' + url + '"/>'
            '</entry></feed>'
        ).encode()
        host, work = boot(
            catalog({ROOT_URL: (200, feed, {}), url: (200, svg, {'content-type': 'image/svg+xml'})}),
            settings=settings_text(ROOT_URL, log='debug'),
        )
        self.assertIn('SVG Book', host.texts())
        self.assertEqual(kinds(host).count('image'), 1, 'SVG feed cover renders')
        self.assertIn('lazy_img_svg', host.requires)
        self.assertNotIn('lazy_img_jpeg', host.requires)
        self.assertNotIn('lazy_img_gif', host.requires)
        self.assertNotIn('lazy_img_webp', host.requires)
        self.assertNotIn('lazy_img_png', host.requires)
        host.tap_label('SVG Book')
        self.assertIn('Download', host.texts())
        cover = [c for c in host.calls() if c[0] in (b'image', 'image')][-1]
        host.tap(
            int(cover[2]) + int(cover[4][b'w']) // 2,
            int(cover[3]) + int(cover[4][b'h']) // 2,
        )
        for _ in range(10):
            host.advance(50)
            host.draw()
        host.leave()
        log = (work / 'app' / 'opds.log').read_text()
        self.assertIn('cover: decoded svg in lua', log)
        self.assertIn('coverfull: decoded svg', log)
        self.assertNotIn('lazy_img_jpeg', host.requires)

    def test_a_webp_cover_decodes_in_lua(self):
        feed = ('<feed><title>Mixed</title>'
                '<entry><title>Webp Book</title>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/1.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/webp" '
                'href="https://covers.example.com/1.webp"/></entry>'
                '<entry><title>Jpeg Book</title>'
                '<link rel="http://opds-spec.org/acquisition" type="application/epub+zip" '
                'href="https://books.example.com/2.epub"/>'
                '<link rel="http://opds-spec.org/image" type="image/jpeg" '
                'href="https://covers.example.com/2.jpg"/></entry>'
                '</feed>').encode()
        routes = {
            ROOT_URL: (200, feed, {}),
            'https://covers.example.com/1.webp': (200, webp(), {}),
            'https://covers.example.com/2.jpg': (200, jpeg(), {}),
        }
        host, _ = boot(catalog(routes))
        self.assertIn('Webp Book', host.texts())
        self.assertIn('Jpeg Book', host.texts())
        self.assertEqual(kinds(host).count('image'), 2)

    def test_arabic_mirrors_the_layout(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}),
                       locale='ar', enter=False)
        texts = host.texts()
        self.assertIn('متصفح OPDS', texts)
        self.assertIn('الإعدادات', texts)

        def pos(label):
            for c in host.calls():
                if c[0] == b'text' and c[3] == label.encode():
                    return int(c[1]), int(c[2])

        title_x, _ = pos('متصفح OPDS')
        settings_x, _ = pos('الإعدادات')
        self.assertLess(settings_x, 150)
        self.assertGreater(title_x, 250)
        host.tap_label('الإعدادات')
        self.assertIn('المصادر', host.texts())
        host.key('back')
        host.tap_label('www.gutenberg.org')
        self.assertIn('‹', host.texts())

    def test_switching_language_redraws_in_place(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}))
        host.tap_label('Settings')
        at = [c for c in host.calls() if c[0] == b'text' and c[3] == b'Language'][0]
        pos = (int(at[1]) + 4, int(at[2]) + 8)
        for _ in range(6):
            host.tap(*pos)
        texts = host.texts()
        self.assertIn('Ayarlar', texts)
        self.assertIn('Kaynaklar', texts)

    def test_switching_theme_redraws_in_place(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}))
        host.tap_label('Settings')
        host.tap_label('Theme')
        host.tap_label('Theme')
        fills = [c for c in host.calls() if c[0] == b'rect' and c[5] is not None and c[5][b'fill']]
        self.assertTrue(any(int(c[3]) >= host.width for c in fills), 'the frame is inverted')

    def test_a_busy_transport_retries_and_finishes_the_download(self):
        payload = b'PK\x03\x04' + b'epub data ' * 200
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, payload, {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.net_busy = 2
        host.tap_label('Download')
        host.advance(1000)
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].read_bytes(), payload)
        self.assertTrue(any('Saved' in t for t in host.texts()))

    def test_an_unknown_saved_folder_falls_back_to_downloads(self):
        payload = b'PK\x03\x04' + b'epub data ' * 200
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, payload, {}),
        }
        host, work = boot(catalog(routes), settings=settings_text(ROOT_URL, folder='Books'))
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Downloads').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))

    def test_changing_the_save_folder_applies_to_the_next_download(self):
        payload = b'PK\x03\x04' + b'epub data ' * 200
        routes = {
            ROOT_URL: (200, fixture('gutenberg_root.opds'), {}),
            SHELF_URL: (200, fixture('gutenberg_search.opds'), {}),
            BOOK_URL: (200, fixture('gutenberg_book.opds'), {}),
            COVER_URL: (200, jpeg(), {}),
            EPUB_URL: (200, payload, {}),
        }
        host, work = boot(catalog(routes))
        host.tap_label('Settings')
        host.tap_label('Save to')
        host.type_text('Documents')
        host.key('back')
        host.tap_label('Popular')
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label("Alice's Adventures in Wonderland")
        host.tap_label('Download')
        saved = list((work / 'user' / 'Documents').iterdir())
        self.assertEqual(len(saved), 1, (saved, host.texts()))
        self.assertEqual(saved[0].read_bytes(), payload)

    def test_corrupt_settings_values_boot_safely(self):
        stored = 'v=2\nactive=99\nfolder=\ntheme=zzz\nlang=zzz\ns.1.url=' + ROOT_URL + '\n'
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}),
                       settings=stored, enter=False)
        texts = host.texts()
        self.assertIn('OPDS Browser', texts)
        self.assertIn('www.gutenberg.org', texts)

    def test_repeated_navigation_does_not_break(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}))
        for _ in range(5):
            host.tap_label('Settings')
            host.key('back')
        self.assertIn('Project Gutenberg', host.texts())

    def test_turkish_interface(self):
        host, _ = boot(catalog({ROOT_URL: (200, fixture('gutenberg_root.opds'), {})}), locale='tr')
        texts = host.texts()
        self.assertIn('Ayarlar', texts)
        self.assertIn('Kitap, yazar, konu…', texts)


if __name__ == '__main__':
    unittest.main()
