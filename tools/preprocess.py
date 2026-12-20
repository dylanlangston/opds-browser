"""Expand macro tags in src/**/*.lua.in into build/gen/ before bundling.

A template line of the form `--@NAME` is replaced by the text MACROS[NAME]()
returns. The output is plain Lua source, so the device never sees the template.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def xor32_terms():
    lines = []
    for k in range(1, 4):
        place = 256**k
        lines.append(
            f'    + {place}.0 * xor8(math.floor(a / {place}.0) % 256.0, math.floor(b / {place}.0) % 256.0)'
        )
    return '\n'.join(lines)


MACROS = {'XOR32_TERMS': xor32_terms}


def expand(text):
    out = []
    for line in text.splitlines():
        tag = line.strip()
        if tag.startswith('--@'):
            name = tag[3:].strip()
            if name not in MACROS:
                raise SystemExit(f'unknown macro: {name}')
            out.append(MACROS[name]())
        else:
            out.append(line)
    return '\n'.join(out) + '\n'


def main():
    out_root = ROOT / 'build' / 'gen'
    count = 0
    for path in sorted((ROOT / 'src').rglob('*.lua.in')):
        target = out_root / path.relative_to(ROOT / 'src')
        target = target.with_suffix('')
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(expand(path.read_text()))
        count += 1
    print(f'preprocessed {count} template(s)')


if __name__ == '__main__':
    main()
