#!/usr/bin/env python3
"""Build an emulator-only .xtapp with tools/emufeed.lua appended.

The production package (make package) never includes the hook: it lets the
emulated firmware serve file:// feeds from the app sandbox, so the real feed
flows run without an emulated Wi-Fi radio.
"""
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import bundle


def main():
    hook = bundle.rewrite((ROOT / 'tools/emufeed.lua').read_text())
    text = bundle.bundle() + f'\nlocal EMUFEED = (function()\n{hook}\nend)()\n'
    out = ROOT / 'build/emu'
    shutil.rmtree(out, ignore_errors=True)
    (out / 'app').mkdir(parents=True)
    (out / 'index.lua').write_text(text)
    with open(out / 'index.min.lua', 'w') as minified:
        subprocess.run(['node', str(ROOT / 'tools/minify.js'), str(out / 'index.lua')],
                       check=True, stdout=minified)
    bundle.write_lazy(out)
    for src in sorted(out.glob('lazy_*.lua')):
        base = src.stem
        if base in ('lazy_img_svg', 'lazy_img_webp'):
            shutil.copy(src, out / 'app' / f'{base}.lua')
            continue
        mini = out / f'{base}.min.lua'
        with open(mini, 'w') as minified:
            subprocess.run(['node', str(ROOT / 'tools/minify.js'), str(src)],
                           check=True, stdout=minified)
        shutil.copy(mini, out / 'app' / f'{base}.lua')
    shutil.copy(ROOT / 'icon.png', out / 'app/icon.png')
    subprocess.run([sys.executable, str(ROOT / 'tools/version.py'), '--stamp',
                    str(ROOT / 'manifest.json'), str(out / 'app/manifest.json')], check=True)
    shutil.copy(out / 'index.min.lua', out / 'app/index.lua')
    subprocess.run([sys.executable, str(ROOT / 'tools/xtpack.py'), str(out / 'app'),
                    '-o', str(ROOT / 'dist/opdsbrowser-emu.xtapp')], check=True)
    print('wrote dist/opdsbrowser-emu.xtapp')


if __name__ == '__main__':
    main()
