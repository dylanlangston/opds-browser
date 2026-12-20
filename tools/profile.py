import subprocess
import sys
import tempfile
import time
from pathlib import Path

TMP = '/tmp/opencode' if Path('/tmp/opencode').is_dir() else None

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from harness import Host

N = 200
FIX = (ROOT / 'fixtures' / 'gutenberg_root.opds').read_bytes()


def net(url, headers):
    return 200, FIX, {}


def main():
    subprocess.run([sys.executable, str(ROOT / 'bundle.py')], check=True, capture_output=True)
    work = Path(tempfile.mkdtemp(dir=TMP, prefix='opds-prof-'))
    (work / 'app').mkdir()
    h = Host(ROOT, work, net=net)
    for _ in range(5):
        h.draw()
    t0 = time.perf_counter()
    for _ in range(N):
        h.draw()
    ms = (time.perf_counter() - t0) / N * 1000
    mem = h.L.eval("""(function()
      collectgarbage('collect')
      local a = collectgarbage('count')
      calls = {}
      on_draw(ctx, g)
      local b = collectgarbage('count')
      return string.format('%.1f', b - a)
    end)()""")
    print(f'{N:4d} draws   {ms:6.2f} ms/draw   {float(mem):6.1f} KB allocated/draw   {len(h.calls())} commands')


if __name__ == '__main__':
    main()
