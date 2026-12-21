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

    def test_seeds_open_library_source(self):
        fs = (SITE / 'src' / 'emulator' / 'fs.ts').read_text()
        self.assertIn("'s.2.name=Open Library'", fs)
        self.assertIn("'s.2.url=https://openlibrary.org/opds/'", fs)
        self.assertIn('ctx.json', (SITE / 'src' / 'emulator' / 'host-stubs.lua').read_text())
        self.assertIn('py_json_decode', (SITE / 'src' / 'emulator' / 'emulator.ts').read_text())
        network = (SITE / 'src' / 'emulator' / 'network.ts').read_text()
        self.assertIn("key.toLowerCase() !== 'accept'", network)

    def test_demo_mentions_open_library(self):
        html = (SITE / 'index.html').read_text()
        self.assertIn('Open Library', html)
        self.assertIn('OPDS 2.0', html)

    def test_color_scheme_and_emulator_dark_mode(self):
        css = (SITE / 'src' / 'styles.css').read_text()
        self.assertIn('@media (prefers-color-scheme: dark)', css)
        self.assertIn(":root:not([data-theme='light'])", css)
        self.assertIn(":root[data-theme='dark']", css)
        self.assertIn('--ink-fg: #fff;', css)
        self.assertIn('--ink-bg: #000;', css)
        self.assertIn('--site-dialog-bg', css)
        html = (SITE / 'index.html').read_text()
        self.assertIn('name="color-scheme"', html)
        self.assertIn('media="(prefers-color-scheme: dark)"', html)
        self.assertIn('data-theme="auto"', html)
        self.assertIn('data-role="theme-toggle"', html)
        self.assertIn('e-float-button', html)
        component = (SITE / 'src' / 'components' / 'opds-emulator.ts').read_text()
        self.assertIn('e-dropdown', component)
        self.assertIn('emu-options', component)
        self.assertIn('emu-home', component)
        self.assertIn('data-role="side-up"', component)
        self.assertIn('data-role="side-down"', component)
        self.assertIn('pressKey', component)
        stubs = (SITE / 'src' / 'emulator' / 'host-stubs.lua').read_text()
        self.assertIn('py_system_dark()', stubs)
        theme = (SITE / 'src' / 'theme.ts').read_text()
        self.assertIn("matchMedia('(prefers-color-scheme: dark)')", theme)
        self.assertIn("'auto'", theme)
        self.assertIn("'light'", theme)
        self.assertIn("'dark'", theme)
        self.assertIn('localStorage', theme)
        self.assertIn('cycleTheme', theme)
        self.assertIn('subscribeTheme', theme)
        emulator = (SITE / 'src' / 'emulator' / 'emulator.ts').read_text()
        self.assertIn('setSystemDark', emulator)
        self.assertIn('py_system_dark', emulator)
        self.assertIn('onDirectDownload', emulator)
        self.assertIn('canReachWithoutCors', emulator)
        self.assertIn('content-range', emulator)
        self.assertIn('subscribeTheme', component)
        self.assertIn('isDarkTheme()', component)
        self.assertIn('offerDirectDownload', component)
        self.assertNotIn('Direct download (browser)', component)
        renderer = (SITE / 'src' / 'emulator' / 'renderer.ts').read_text()
        self.assertIn('setSystemDark', renderer)
        self.assertIn('invert !== this.dark', renderer)
        self.assertIn('this.color(color)', renderer)
        main = (SITE / 'src' / 'main.ts').read_text()
        self.assertIn('initTheme()', main)
        self.assertIn('cycleTheme()', main)
        self.assertIn('@marcomattes/epaper-components/float-button', main)
        self.assertIn('@marcomattes/epaper-components/dropdown', main)


if __name__ == '__main__':
    unittest.main()
