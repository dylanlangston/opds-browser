"""Time the path each image format takes: firmware decode or an app codec."""
import io
import subprocess
import sys
import tempfile
import time
from pathlib import Path

TMP = '/tmp/opencode' if Path('/tmp/opencode').is_dir() else None

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from harness import Host

RUNS = 10


def timed(fn, runs=RUNS):
    start = time.perf_counter()
    for _ in range(runs):
        fn()
    return (time.perf_counter() - start) * 1000 / runs


def main():
    source = Image.open(ROOT / 'fixtures' / 'bench_cover.jpg').convert('RGB')
    samples = {}
    for name in ('JPEG', 'PNG', 'BMP', 'GIF', 'WEBP'):
        buf = io.BytesIO()
        source.save(buf, name)
        samples[name] = buf.getvalue()

    work = Path(tempfile.mkdtemp(dir=TMP, prefix='opds-bench-'))
    (work / 'app').mkdir()
    host = Host(ROOT, work)
    image = host.g.ctx[b'image']
    decode = image[b'decode']
    print(f'{"format":<7}{"path":<10}{"ms/op":>8}  note')
    for name, data in samples.items():
        try:
            probe = decode(image, data)
        except Exception:
            probe = None
        if probe is None or isinstance(probe, tuple):
            print(f'{name:<7}{"none":<10}{"-":>8}  firmware cannot decode it')
            continue
        ms = timed(lambda: decode(image, data))
        print(f'{name:<7}{"firmware":<10}{ms:>8.2f}')

    with tempfile.NamedTemporaryFile(suffix='.gif', delete=False) as gif:
        gif.write(samples['GIF'])
        gif_path = gif.name
    out = subprocess.run(
        [str(ROOT / 'tools' / 'bin' / 'lua5.5'), str(ROOT / 'tools' / 'bench_images.lua'),
         str(ROOT / 'fixtures' / 'bench_cover.jpg'), str(RUNS), gif_path],
        capture_output=True, text=True, check=True,
    )
    print()
    print(out.stdout.strip())


if __name__ == '__main__':
    main()
