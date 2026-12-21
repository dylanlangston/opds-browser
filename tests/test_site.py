import json
import subprocess
import sys
import tempfile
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


class Accessibility(unittest.TestCase):
    def setUp(self):
        self.html = (SITE / 'index.html').read_text()
        self.component = (SITE / 'src' / 'components' / 'opds-emulator.ts').read_text()
        self.css = (SITE / 'src' / 'styles.css').read_text()

    def test_skip_link_targets_focusable_demo(self):
        self.assertIn('class="skip-link" href="#demo"', self.html)
        self.assertIn(
            'class="hero-demo" id="demo" aria-labelledby="demo-title" tabindex="-1"', self.html
        )
        self.assertIn('<h2 class="sr-only" id="demo-title">Live demo</h2>', self.html)

    def test_emulator_canvas_has_interactive_semantics(self):
        self.assertIn('tabindex="0"', self.component)
        self.assertIn('role="application"', self.component)
        self.assertIn('aria-label="OPDS Browser interactive emulator"', self.component)
        self.assertIn("help.id = `emu-help-${uid}`", self.component)
        self.assertIn("this.canvas.setAttribute('aria-describedby', help.id)", self.component)
        self.assertIn('Interactive OPDS Browser emulator.', self.component)

    def test_emulator_focus_and_dialog_keyboard_behavior(self):
        self.assertIn('.sr-only {', self.css)
        self.assertIn('.emu-canvas:focus,\n.emu-canvas:focus-visible {\n  outline: none;', self.css)
        self.assertIn('width: 24px;\n  height: 70px;', self.css)
        self.assertIn('aria-modal="true"', self.component)
        self.assertIn('this.trapDialogFocus(event)', self.component)
        self.assertIn("this.focusControl('dialog-ok')", self.component)
        self.assertIn('event.target instanceof HTMLInputElement', self.component)
        self.assertIn('this.dialogReturnFocus', self.component)

    def test_external_links_announce_new_tab(self):
        self.assertGreater(self.html.count('target="_blank"'), 0)
        self.assertEqual(self.html.count('target="_blank"'), self.html.count('(opens in a new tab)'))


class AppListing(unittest.TestCase):
    def test_inkapp_metadata(self):
        data = json.loads((ROOT / 'inkapp.json').read_text())
        manifest = json.loads((ROOT / 'manifest.json').read_text())
        self.assertEqual(data['format'], 1)
        self.assertTrue(1 <= len(data['apps']) <= 20)
        app = data['apps'][0]
        self.assertEqual(app['app_id'], manifest['app_id'])
        self.assertEqual(app['name'], manifest['display_name'])
        self.assertIn('X4 Pro', app['devices'])
        self.assertEqual(app['category'], 'read')
        self.assertEqual(app['license'], 'MIT')
        self.assertTrue(app['package'].endswith('/opdsbrowser.xtapp'))
        for path in [app['icon'], *app['screenshots']]:
            self.assertTrue((ROOT / path).is_file(), path)

    def test_version_script_updates_inkapp_listing(self):
        with tempfile.TemporaryDirectory() as tmp:
            listing = Path(tmp) / 'inkapp.json'
            listing.write_text((ROOT / 'inkapp.json').read_text())
            result = subprocess.run(
                [sys.executable, str(ROOT / 'tools' / 'version.py'),
                 '--version', '2026.12.310000', '--inkapp', str(listing)],
                capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            data = json.loads(listing.read_text())
            self.assertEqual(data['apps'][0]['version'], '2026.12.310000')


if __name__ == '__main__':
    unittest.main()
