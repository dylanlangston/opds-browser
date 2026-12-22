import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ORDER = [
    'log', 'guard', 'xml_scan', 'xml', 'html', 'async', 'stream', 'async_seq', 'image/source', 'image/chars',
    'image', 'image/dataurl', 'image/bmp_write', 'image/lazy', 'image/codec',
    'opds/url', 'opds/acquisition', 'opds/links', 'opds/images', 'opds/entry', 'opds/stream', 'opds/reader',
    'opds/pages', 'opds/json_token', 'opds/json_decode', 'opds/json', 'opds/template',
    'opds2/util', 'opds2/links', 'opds2/images', 'opds2/acquisition', 'opds2/publication',
    'opds2/collections', 'opds2/feed', 'opds2', 'opds/dispatch', 'opds',
    'i18n_data/*', 'i18n',
    'theme',
    'models/mime', 'models/settings', 'models/source', 'models/book', 'models/download', 'models',
    'store',
    'viewmodels/state', 'viewmodels/anim', 'net', 'viewmodels/host', 'packstore',
    'ui/text', 'ui/placeholder', 'ui/widgets', 'ui/header', 'ui/feedback', 'ui/canvas', 'ui', 'ui/alert',
    'viewmodels/nav', 'viewmodels/pulse', 'viewmodels/session',
    'viewmodels/covercache', 'viewmodels/webcover', 'viewmodels/coverfull', 'viewmodels/covers', 'viewmodels/download',
    'viewmodels/booksummary', 'viewmodels/booklinks', 'viewmodels/catalog', 'viewmodels/search',
    'viewmodels/preferences', 'viewmodels/marquee',
    'views/row', 'views/bookframe', 'views/bookcover', 'views/home', 'views/feed', 'views/book', 'views/search', 'views/settings',
    'views/source', 'views/diag', 'views/status',
    'main',
]
LAZY_SPECS = {
    'lazy_img_jpeg': {
        'modules': ['image/jpeg/meta', 'image/jpeg/bits', 'image/jpeg/scan', 'image/jpeg'],
        'external': [
            ('image/source', 'Source', 'IMAGE_SOURCE'),
            ('async', 'Async', 'ASYNC'),
        ],
        'return': 'return IMAGE_JPEG',
    },
    'lazy_img_gif': {
        'modules': [
            'image/gif/lzw',
            'image/gif/blocks',
            'image/gif/rows',
            'image/gif/walk',
            'image/gif',
        ],
        'external': [
            ('image/source', 'Source', 'IMAGE_SOURCE'),
            ('image/chars', 'Chars', 'IMAGE_CHARS'),
            ('async', 'Async', 'ASYNC'),
        ],
        'return': 'return IMAGE_GIF',
    },
    'lazy_img_bmp': {
        'modules': ['image/bmp'],
        'external': [
            ('image/source', 'Source', 'IMAGE_SOURCE'),
            ('image/chars', 'Chars', 'IMAGE_CHARS'),
            ('async', 'Async', 'ASYNC'),
        ],
        'return': 'return IMAGE_BMP',
    },
    'lazy_img_webp': {
        'modules': [
            'image/webp',
            'image/vp8/bool',
            'image/vp8/data',
            'image/vp8/plane',
            'image/vp8/submodes',
            'image/vp8/predict',
            'image/vp8/transform',
            'image/vp8/recon',
            'image/vp8/header',
            'image/vp8/modes',
            'image/vp8/tokens',
            'image/vp8/decoder',
        ],
        'external': [
            ('image/source', 'Source', 'IMAGE_SOURCE'),
            ('image/chars', 'Chars', 'IMAGE_CHARS'),
            ('async', 'Async', 'ASYNC'),
        ],
        'return': 'return IMAGE_VP8_DECODER',
    },
    'lazy_img_png': {
        'modules': ['image/checksum', 'image/png'],
        'external': [
            ('image/chars', 'Chars', 'IMAGE_CHARS'),
            ('async', 'Async', 'ASYNC'),
        ],
        'return': 'return IMAGE_PNG',
    },
    'lazy_img_svg': {
        'modules': [
            'css_values',
            'image/svg/font',
            'image/svg/gradient',
            'image/svg/style',
            'image/svg/path',
            'image/svg/parse',
            'image/svg/raster',
            'image/svg',
        ],
        'external': [
            ('image', 'Image', 'IMAGE'),
            ('image/chars', 'Chars', 'IMAGE_CHARS'),
            ('image/bmp_write', 'BMPWrite', 'IMAGE_BMP_WRITE'),
            ('async', 'Async', 'ASYNC'),
        ],
        'return': 'return IMAGE_SVG',
    },
}
RAW_LAZY = {'lazy_img_svg', 'lazy_img_webp'}
IMPORT = re.compile(r"^local (\w+) = dofile\('src/([\w/]+)\.lua'\)\n?", re.M)
IMPORT_EXPR = re.compile(r"dofile\('src/([\w/]+)\.lua'\)")


def read(name):
    return (ROOT / 'src' / f'{name}.lua').read_text()


def expand(order):
    out = []
    for name in order:
        if name.endswith('/*'):
            base = name[:-2]
            out.extend(f'{base}/{f.stem}' for f in sorted((ROOT / 'src' / base).glob('*.lua')))
        else:
            out.append(name)
    return out


def module_name(name):
    return name.upper().replace('/', '_')


def rewrite(body, external=None):
    external = external or {}

    def target(name):
        if name in external:
            return external[name]
        return module_name(name)

    def import_alias(m):
        alias, name = m.group(1), m.group(2)
        return '' if alias == target(name) else f'local {alias} = {target(name)}\n'

    body = IMPORT.sub(import_alias, body)
    return IMPORT_EXPR.sub(lambda m: target(m.group(1)), body)


def bundle():
    vendor = (ROOT / 'src/vendor/init.lua').read_text()
    parts = [f'local VENDOR = (function()\n{vendor}\nend)()']
    for name in expand(ORDER):
        body = rewrite(read(name))
        parts.append(f'local {module_name(name)} = (function()\n{body}\nend)()')
    parts.append(
        "rawset(_G, '_OPDS_SHARED', { ASYNC = ASYNC, IMAGE = IMAGE, IMAGE_SOURCE = IMAGE_SOURCE,"
        ' IMAGE_CHARS = IMAGE_CHARS, IMAGE_BMP_WRITE = IMAGE_BMP_WRITE, IMAGE_LAZY = IMAGE_LAZY })'
    )
    return '\n\n'.join(parts) + '\n'


def bundle_lazy(name, spec):
    external = [(mod, alias) for mod, alias, _ in spec['external']]
    shared = {mod: alias for mod, alias in external}
    parts = []
    if spec['external']:
        parts.append('local DEPS = _G._OPDS_SHARED')
        for _, alias, key in spec['external']:
            parts.append(f'local {alias} = DEPS.{key}')
    for mod in spec['modules']:
        body = rewrite(read(mod), shared)
        parts.append(f'local {module_name(mod)} = (function()\n{body}\nend)()')
    parts.append(spec['return'])
    return '\n\n'.join(parts) + '\n'


def write_lazy(outdir):
    outdir.mkdir(parents=True, exist_ok=True)
    for name, spec in LAZY_SPECS.items():
        (outdir / f'{name}.lua').write_text(bundle_lazy(name, spec))


def main():
    out = ROOT / 'build' / 'index.lua'
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(bundle())
    print('wrote', out.relative_to(ROOT))
    write_lazy(ROOT / 'build')
    for name in LAZY_SPECS:
        print('wrote', (Path('build') / f'{name}.lua'))


if __name__ == '__main__':
    main()
