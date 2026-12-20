"""Shared fixtures and fake catalogs for the screenshot and GIF recorders."""
import io
import tempfile
import urllib.request
from pathlib import Path

TMP = '/tmp/opencode' if Path('/tmp/opencode').is_dir() else None

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ROOT_URL = 'https://www.gutenberg.org/ebooks.opds/'
SHELF_URL = 'https://www.gutenberg.org/ebooks/search.opds/?sort_order=downloads'
BOOK_URL = 'https://www.gutenberg.org/ebooks/11.opds'
WOLNE_URL = 'https://wolnelektury.pl/opds/'
OSD_URL = 'https://www.gutenberg.org/catalog/osd-books.xml'
SEARCH_URL = 'https://www.gutenberg.org/ebooks/search.opds/?query='
COVER_URL = 'https://www.gutenberg.org/cache/epub/11/pg11.cover.medium.jpg'
EPUB_URL = 'https://www.gutenberg.org/ebooks/11.epub'


def fixture(name):
    return (ROOT / 'fixtures' / name).read_bytes()


def workdir(settings=None, prefix='opds-demo-'):
    work = Path(tempfile.mkdtemp(dir=TMP, prefix=prefix))
    (work / 'app').mkdir()
    if settings:
        (work / 'app' / 'settings.txt').write_text(settings)
    return work


def seeded(name, url):
    return 'v=2\nactive=1\nfolder=Downloads\ns.1.name=' + name + '\ns.1.url=' + url + '\n'


def catalog(routes):
    def fetch(url, headers):
        for prefix, answer in routes.items():
            if url.startswith(prefix):
                return answer(url, headers) if callable(answer) else answer
        req = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read(), dict(r.headers)
    return fetch


def jpeg(w=60, h=80, value=120):
    buf = io.BytesIO()
    Image.new('L', (w, h), value).save(buf, 'JPEG')
    return buf.getvalue()
