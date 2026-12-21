import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ORDER = [
    'log', 'guard', 'xml_scan', 'xml', 'html', 'async', 'stream', 'async_seq', 'image/source', 'image/chars',
    'image/checksum', 'image', 'image/dataurl', 'image/bmp', 'image/bmp_write',
    'image/jpeg/meta',
    'image/jpeg/bits', 'image/jpeg/scan', 'image/jpeg', 'image/png',
    'image/gif/lzw', 'image/gif/blocks', 'image/gif/rows', 'image/gif/walk', 'image/gif', 'image/webp',
    'image/vp8/bool', 'image/vp8/data', 'image/vp8/plane', 'image/vp8/submodes',
    'image/vp8/predict', 'image/vp8/transform', 'image/vp8/recon', 'image/vp8/header',
    'image/vp8/modes', 'image/vp8/tokens', 'image/vp8/decoder', 'image/codec',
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


def import_alias(m):
    alias, name = m.group(1), module_name(m.group(2))
    return '' if alias == name else f'local {alias} = {name}\n'


def rewrite(body):
    body = IMPORT.sub(import_alias, body)
    return IMPORT_EXPR.sub(lambda m: module_name(m.group(1)), body)


def bundle():
    vendor = (ROOT / 'src/vendor/init.lua').read_text()
    parts = [f'local VENDOR = (function()\n{vendor}\nend)()']
    for name in expand(ORDER):
        body = rewrite(read(name))
        parts.append(f'local {module_name(name)} = (function()\n{body}\nend)()')
    return '\n\n'.join(parts) + '\n'


if __name__ == '__main__':
    out = ROOT / 'build' / 'index.lua'
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(bundle())
    print('wrote', out.relative_to(ROOT))
