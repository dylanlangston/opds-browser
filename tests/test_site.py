import unittest
from html.parser import HTMLParser
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / 'site'
BASE_URL = 'https://dylanlangston.github.io/opds-browser/'
BANNER_URL = BASE_URL + 'og-banner.png'


class Head(HTMLParser):
    def __init__(self):
        super().__init__()
        self.meta = {}
        self.links = {}

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'meta':
            key = attrs.get('property') or attrs.get('name')
            if key:
                self.meta[key] = attrs.get('content')
        elif tag == 'link':
            rel = attrs.get('rel')
            if rel:
                self.links[rel] = attrs.get('href')


class OpenGraph(unittest.TestCase):
    def setUp(self):
        self.head = Head()
        self.head.feed((SITE / 'index.html').read_text())

    def test_banner_image(self):
        with Image.open(SITE / 'og-banner.png') as im:
            self.assertEqual(im.format, 'PNG')
            self.assertEqual(im.size, (1200, 630))

    def test_open_graph_metadata(self):
        meta = self.head.meta
        self.assertEqual(meta.get('og:type'), 'website')
        self.assertEqual(meta.get('og:url'), BASE_URL)
        self.assertEqual(meta.get('og:site_name'), 'OPDS Browser')
        self.assertTrue(meta.get('og:title'))
        self.assertTrue(meta.get('og:description'))
        self.assertEqual(meta.get('og:image'), BANNER_URL)
        self.assertEqual(meta.get('og:image:type'), 'image/png')
        self.assertEqual(meta.get('og:image:width'), '1200')
        self.assertEqual(meta.get('og:image:height'), '630')
        self.assertTrue(meta.get('og:image:alt'))
        self.assertEqual(self.head.links.get('canonical'), BASE_URL)

    def test_twitter_card(self):
        meta = self.head.meta
        self.assertEqual(meta.get('twitter:card'), 'summary_large_image')
        self.assertTrue(meta.get('twitter:title'))
        self.assertTrue(meta.get('twitter:description'))
        self.assertEqual(meta.get('twitter:image'), BANNER_URL)
        self.assertTrue(meta.get('twitter:image:alt'))

    def test_build_prepares_banner(self):
        prepare = (SITE / 'scripts' / 'prepare-app.mjs').read_text()
        self.assertIn("copyAsset(join(siteRoot, 'og-banner.png'), join(publicRoot, 'og-banner.png'))", prepare)


if __name__ == '__main__':
    unittest.main()
