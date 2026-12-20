"""End-to-end walk of a live OPDS server through the app's own UI.

Skipped unless OPDS_LIVE_URL, OPDS_LIVE_USER and OPDS_LIVE_PASS are set, so the
normal gate stays offline:

    OPDS_LIVE_URL=https://books.langstonhome.us/opds \
    OPDS_LIVE_USER=... OPDS_LIVE_PASS=... .venv/bin/python tests/test_live.py
"""
import base64
import os
import sys
import tempfile
import unittest
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TMP = '/tmp/opencode' if Path('/tmp/opencode').is_dir() else None
sys.path.insert(0, str(ROOT / 'tools'))
from harness import Host

URL = os.environ.get('OPDS_LIVE_URL')
USER = os.environ.get('OPDS_LIVE_USER')
PASS = os.environ.get('OPDS_LIVE_PASS')


def fetch(url, headers, method='GET', payload=None):
    req = urllib.request.Request(url, method=method, data=payload)
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    if not any(k.lower() == 'authorization' for k in (headers or {})):
        token = base64.b64encode(f'{USER}:{PASS}'.encode()).decode()
        req.add_header('Authorization', 'Basic ' + token)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, r.read(), dict(r.headers)
    except urllib.error.HTTPError as e:
        return e.code, e.read(), dict(e.headers)


def boot():
    work = Path(tempfile.mkdtemp(dir=TMP, prefix='opds-live-'))
    (work / 'app').mkdir()
    (work / 'app' / 'settings.txt').write_text(
        f'url={URL}\nuser={USER}\npass={PASS}\n')
    host = Host(ROOT, work, net=fetch, locale='en')
    for c in host.calls():
        if c[0] == b'text' and int(c[2]) >= 52:
            host.tap(int(c[1]) + 4, int(c[2]) + 8)
            break
    return host


def row(host, floor=100, ceiling=700):
    for c in host.calls():
        if c[0] in (b'text', 'text') and floor < int(c[2]) < ceiling:
            label = c[3].decode() if isinstance(c[3], bytes) else c[3]
            if label not in ('Previous', 'Next'):
                return int(c[1]), int(c[2])
    return None


@unittest.skipUnless(URL and USER and PASS, 'set OPDS_LIVE_URL, OPDS_LIVE_USER and OPDS_LIVE_PASS')
class Live(unittest.TestCase):
    def test_the_catalog_opens(self):
        host = boot()
        self.assertIn('Books', host.texts())
        self.assertFalse([t for t in host.texts() if t.startswith('Error')])

    def test_the_new_books_page_and_its_pages_open(self):
        host = boot()
        host.tap_label('Recently added Books')
        self.assertIn('Next', host.texts())
        first = [t for t in host.texts() if '/' in t and t[0].isdigit()][0]
        for _ in range(3):
            host.tap_label('Next')
            self.assertFalse([t for t in host.texts() if t.startswith('Error')],
                             host.texts())
        self.assertNotEqual(first, [t for t in host.texts() if '/' in t and t[0].isdigit()][0])

    def test_a_book_opens_and_comes_back(self):
        host = boot()
        host.tap_label('Recently added Books')
        x, y = row(host)
        host.tap(x + 4, y + 8)
        self.assertIn('Download', host.texts())
        sizes = [(int(c[4][b'w']), int(c[4][b'h'])) for c in host.calls()
                 if c[0] in (b'image', 'image') and c[4] is not None]
        self.assertTrue(sizes, 'the cover arrives (JPEG, through the login cookie) and decodes')
        host.key('back')
        self.assertIn('Next', host.texts())

    def test_an_author_list_pages(self):
        host = boot()
        host.tap_label('Alphabetical Books')
        self.assertTrue('Next' in host.texts() or '1/1' in ' '.join(host.texts()))
        for _ in range(2):
            if 'Next' not in host.texts():
                break
            host.tap_label('Next')
            self.assertFalse([t for t in host.texts() if t.startswith('Error')])


if __name__ == '__main__':
    unittest.main()
