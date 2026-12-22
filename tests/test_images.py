import io
import math
import re
import subprocess
import tempfile
import unittest
import zlib
from pathlib import Path

TMP = '/tmp/opencode' if Path('/tmp/opencode').is_dir() else None

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
LUA = ROOT / 'tools' / 'bin' / 'lua5.5'


def run_lua(script, *args):
    out = subprocess.run(
        [str(LUA), str(ROOT / 'tests' / script), *map(str, args)],
        capture_output=True,
        text=True,
        check=True,
    )
    return out.stdout.strip()


def run_lua_clean(script, *args):
    out = subprocess.run(
        [str(LUA), str(ROOT / 'tests' / script), *map(str, args)],
        capture_output=True,
        text=True,
    )
    return out.returncode, out.stdout.strip(), out.stderr.strip()


def run_lua_inline(code):
    out = subprocess.run(
        [str(LUA), '-e', code],
        capture_output=True,
        text=True,
        cwd=ROOT,
    )
    return out.returncode, out.stdout.strip(), out.stderr.strip()


def lua_string(data):
    return "'" + ''.join('\\%03d' % b for b in data) + "'"


def pattern(size, mode):
    im = Image.new(mode, size)
    px = im.load()
    for y in range(size[1]):
        for x in range(size[0]):
            if mode == 'L':
                px[x, y] = (x * 7 + y * 13) % 256
            else:
                px[x, y] = ((x * 7 + y * 3) % 256, (x * 11 + y * 5) % 256, (x * 13 + y * 17) % 256)
    return im


class JPEGDecode(unittest.TestCase):
    def check(self, size, mode, tolerance, **save):
        with tempfile.TemporaryDirectory(dir=TMP) as tmp:
            src = Path(tmp) / 'in.jpg'
            out = Path(tmp) / 'out.raw'
            pattern(size, mode).save(src, 'JPEG', **save)
            line = run_lua('decode_jpeg.lua', src, out)
            if save.get('progressive'):
                self.assertEqual(line, 'ERROR progressive')
                return
            w, h = map(int, line.split())
            ours = Image.frombytes('L', (w, h), out.read_bytes())
            full = Image.open(src).convert('L')
            cw, ch = (full.width // 8) * 8, (full.height // 8) * 8
            ref = full.crop((0, 0, cw, ch)).resize((cw // 8, ch // 8), Image.BOX)
            diffs = []
            for y in range(ref.height):
                for x in range(ref.width):
                    diffs.append(abs(ours.getpixel((x, y)) - ref.getpixel((x, y))))
            mean = sum(diffs) / len(diffs)
            self.assertLess(mean, 1.0, (size, mode, save, mean))
            self.assertLessEqual(max(diffs), tolerance, (size, mode, save, max(diffs)))

    def test_grayscale_variants(self):
        for size in ((8, 8), (16, 16), (17, 13), (33, 17), (64, 48), (100, 75)):
            for quality in (50, 90):
                self.check(size, 'L', 2, quality=quality)

    def test_color_subsampling(self):
        for size in ((16, 16), (17, 13), (64, 48), (100, 75)):
            for subsampling in (0, 1, 2):
                self.check(size, 'RGB', 8, quality=85, subsampling=subsampling)

    def test_restart_markers(self):
        self.check((64, 48), 'RGB', 8, quality=85, restart_marker_blocks=1)

    def test_progressive_is_rejected(self):
        self.check((32, 32), 'RGB', 8, quality=85, progressive=True)


class GIFDecode(unittest.TestCase):
    def check(self, frames, **save):
        with tempfile.TemporaryDirectory(dir=TMP) as tmp:
            src = Path(tmp) / 'in.gif'
            frames[0].save(src, 'GIF', save_all=True, append_images=frames[1:], **save)
            line = run_lua('decode_gif.lua', src, Path(tmp) / 'frame', 16)
            self.assertFalse(line.startswith('ERROR'), line)
            w, h, count = map(int, line.split())
            im = Image.open(src)
            self.assertEqual(count, getattr(im, 'n_frames', 1))
            for i in range(count):
                im.seek(i)
                ref = im.convert('L').tobytes()
                ours = (Path(tmp) / f'frame{i + 1}.raw').read_bytes()
                diffs = [abs(a - b) for a, b in zip(ours, ref)]
                self.assertLessEqual(max(diffs), 2, (i, max(diffs)))
                self.assertEqual(len(ours), len(ref))

    def test_static(self):
        im = Image.new('P', (37, 23))
        im.putpalette([i for n in range(256) for i in (n, (n * 3) % 256, (n * 7) % 256)])
        for y in range(23):
            for x in range(37):
                im.putpixel((x, y), (x * 11 + y * 5) % 256)
        self.check([im])

    def test_animated_with_disposal(self):
        frames = []
        for i in range(3):
            im = Image.new('P', (32, 24), 0)
            im.putpalette([0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255] + [0] * (256 * 3 - 12))
            for y in range(6):
                for x in range(6):
                    im.putpixel((x + 4 * i, y + 3 * i), 1 + i)
            frames.append(im)
        self.check(frames, duration=120, loop=0, disposal=2)


class MalformedGIF(unittest.TestCase):
    def gif(self):
        return (b'GIF89a' + b'\x01\x00\x01\x00' + b'\x80\x00\x00'
                + b'\x00\x00\x00\xff\xff\xff'
                + b'\x2c' + b'\x00\x00\x00\x00\x01\x00\x01\x00\x00'
                + b'\x02\x44\x0a\x00;')

    def test_lzw_bad_code_sizes(self):
        code = '''
local LZW = dofile('src/image/gif/lzw.lua')
local bad = {
  { nil, 2 }, { '', nil }, { '', 0 }, { '', 1 }, { '', 9 }, { '', 12 },
  { '', 255 }, { '', 2.5 }, { '', -8 }, { 5, 2 },
}
for i, c in ipairs(bad) do
  local ok, out = pcall(LZW.decode, c[1], c[2])
  assert(ok, 'lzw raised on case ' .. i .. ': ' .. tostring(out))
  assert(out == '', 'lzw fallback on case ' .. i .. ': ' .. tostring(out))
end
local ok, out = pcall(LZW.decode, string.rep('\\255', 4096), 8)
assert(ok and type(out) == 'string', 'lzw table growth raised: ' .. tostring(out))
assert(LZW.decode('\\068\\010', 2) == '\\000\\001', 'lzw valid stream')
'''
        status, out, err = run_lua_inline(code)
        self.assertEqual(status, 0, err or out)

    def test_blocks_truncated(self):
        code = '''
local B = dofile('src/image/gif/blocks.lua')
assert(B.u16('', 1) == 0, 'u16 empty')
assert(B.u16(nil, nil) == 0, 'u16 nil')
assert(B.u16('G', 1) == 71, 'u16 short')
assert(B.u16('\\001\\002', 1) == 513, 'u16 little endian')
local p = B.palette('', 1, 256)
assert(p[0] == 0 and p[255] == 0, 'palette truncated')
local p2 = B.palette('\\255\\255\\255', 1, 2)
assert(p2[0] == 255 and p2[1] == 0, 'palette short')
local s, at = B.sub_blocks('', 1)
assert(s == '' and at == 1, 'sub blocks empty')
s, at = B.sub_blocks('\\003abc\\000tail', 1)
assert(s == 'abc' and at == 6, 'sub blocks joined')
s, at = B.sub_blocks('\\005ab', 1)
assert(s == 'ab' and at == 4, 'sub blocks truncated')
s, at = B.sub_blocks(nil, nil)
assert(s == '', 'sub blocks nil')
assert(#B.row_order(nil, false) == 0, 'row order nil')
assert(#B.row_order(5, false) == 5, 'row order plain')
assert(#B.row_order(5, true) == 5, 'row order interlaced')
'''
        status, out, err = run_lua_inline(code)
        self.assertEqual(status, 0, err or out)

    def test_truncated_and_hostile(self):
        gif = self.gif()
        samples = [
            b'GIF89a',
            gif[:13],
            b'GIF89a\x01\x00\x01\x00\xff\x00\x00',
            gif[:29],
            gif[:29] + b'\x09' + gif[30:],
            gif[:29] + b'\xff' + gif[30:],
            gif,
        ]
        table = ', '.join(lua_string(s) for s in samples)
        code = '''
local GIF = dofile('src/image/gif.lua')
for i, data in ipairs({ %s }) do
  for n = 0, #data do
    local ok, out = pcall(GIF.decode, data:sub(1, n), { max_frames = 4 })
    assert(ok, 'gif raised for sample ' .. i .. ' at ' .. n .. ': ' .. tostring(out))
  end
end
''' % table
        status, out, err = run_lua_inline(code)
        self.assertEqual(status, 0, err or out)


class MalformedJPEG(unittest.TestCase):
    def test_truncated_and_malformed(self):
        code = '''
local Meta = dofile('src/image/jpeg/meta.lua')
local JPEG = dofile('src/image/jpeg.lua')
local f = assert(io.open('fixtures/bench_cover.jpg', 'rb'))
local data = f:read('a')
f:close()
assert(data and #data > 100, 'fixture')
local function probe(s)
  local ok, out = pcall(Meta.parse, s)
  assert(ok, 'meta raised on ' .. #s .. ' bytes: ' .. tostring(out))
  local ok2, img = pcall(JPEG.decode, s)
  assert(ok2, 'jpeg raised on ' .. #s .. ' bytes: ' .. tostring(img))
end
local function meta_probe(s)
  local ok, out = pcall(Meta.parse, s)
  assert(ok, 'meta raised on ' .. #s .. ' bytes: ' .. tostring(out))
end
local hostile = {
  '', 'nope', '\\255\\216', '\\255\\216\\255', '\\255\\216\\255\\224',
  '\\255\\216\\255\\224\\255\\255', '\\255\\216\\255\\219\\000\\002',
  '\\255\\216\\255\\192\\000\\002', '\\255\\216\\255\\196\\000\\002',
  '\\255\\216\\255\\218\\000\\002', '\\255\\216\\255\\221\\000\\002',
  '\\255\\216\\255\\192\\000\\011\\008\\000\\001\\000\\001\\000\\000',
}
for _, s in ipairs(hostile) do
  probe(s)
end
assert(Meta.parse('') == nil, 'empty rejected')
assert(Meta.parse('\\255\\216') == nil, 'bare soi rejected')
assert(Meta.parse('\\255\\216\\255\\224\\255\\255') == nil, 'oversized segment rejected')
for n = 0, math.min(#data, 1024) do
  meta_probe(data:sub(1, n))
end
for n = 1025, #data, 4093 do
  meta_probe(data:sub(1, n))
end
for _, n in ipairs({ #data // 4, #data // 2, 3 * #data // 4, #data - 1, #data }) do
  probe(data:sub(1, n))
end
probe(data)
'''
        status, out, err = run_lua_inline(code)
        self.assertEqual(status, 0, err or out)


class MalformedWebP(unittest.TestCase):
    def test_bad_chunks(self):
        code = '''
local W = dofile('src/image/webp.lua')
local function u32(n)
  return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
end
local function chunk(kind, body)
  return kind .. u32(#body) .. body .. (#body % 2 == 1 and '\\000' or '')
end
local function riff(body)
  return 'RIFF' .. u32(4 + #body) .. 'WEBP' .. body
end
local function clean(s)
  local ok, out = pcall(W.parse, s)
  assert(ok, 'webp raised: ' .. tostring(out))
  return out
end
assert(clean(nil) == nil, 'nil')
assert(clean('') == nil, 'empty')
assert(clean('RIFF') == nil, 'riff only')
assert(clean('RIFF\\000\\000\\000\\000WEBP') == nil, 'no chunks')
assert(clean(riff(chunk('VP8X', '\\000\\000\\000\\000'))) == nil, 'short vp8x')
assert(clean(riff(chunk('VP8 ', ''))) == nil, 'empty vp8')
assert(clean(riff('VP8 ' .. u32(100) .. 'abc')) == nil, 'oversized chunk')
assert(clean(riff(chunk('JUNK', 'abc'))) == nil, 'unknown chunk only')
local v = clean(riff(chunk('JUNK', 'abc') .. chunk('VP8 ', 'frame')))
assert(v and v.variant == 'vp8' and v.size == 5, 'vp8 after junk')
local x = clean(riff(chunk('VP8X', '\\000\\000\\000\\000\\009\\000\\000\\009\\000\\000')))
assert(x and x.variant == 'vp8x' and x.width == 10 and x.height == 10, 'vp8x size')
local w = clean(riff(chunk('VP8X', '\\002\\000\\000\\000\\009\\000\\000\\009\\000\\000') .. chunk('VP8 ', 'frame')))
assert(w and w.variant == 'vp8' and w.width == 10 and w.height == 10, 'vp8 after vp8x')
assert(w.animated == true, 'vp8x animation flag carried to vp8')
local wl = clean(riff(chunk('VP8X', '\\000\\000\\000\\000\\009\\000\\000\\009\\000\\000') .. chunk('VP8L', 'data')))
assert(wl and wl.variant == 'vp8l' and wl.width == 10 and wl.height == 10, 'vp8l after vp8x')
assert(wl.animated == false, 'vp8x still flag carried to vp8l')
local f = assert(io.open('fixtures/vp8_64.webp', 'rb'))
local real = f:read('a')
f:close()
for n = 0, #real do
  clean(real:sub(1, n))
end
local payload_at = assert(real:find('VP8 ', 1, true)) + 8
local wrapped_real = riff(chunk('VP8X', '\\000\\000\\000\\000\\063\\000\\000\\063\\000\\000') .. chunk('VP8 ', real:sub(payload_at)))
for n = 0, #wrapped_real do
  clean(wrapped_real:sub(1, n))
end
local wr = clean(wrapped_real)
assert(wr and wr.variant == 'vp8' and wr.width == 64 and wr.height == 64, 'wrapped fixture parses')
'''
        status, out, err = run_lua_inline(code)
        self.assertEqual(status, 0, err or out)


class PNGEncode(unittest.TestCase):
    def test_round_trip(self):
        for w, h in ((1, 1), (7, 3), (100, 1), (300, 200)):
            pixels = bytes((x * 17 + y * 31) % 256 for y in range(h) for x in range(w))
            with tempfile.TemporaryDirectory(dir=TMP) as tmp:
                raw = Path(tmp) / 'in.raw'
                png = Path(tmp) / 'out.png'
                raw.write_bytes(pixels)
                run_lua('encode_png.lua', w, h, raw, png)
                im = Image.open(png)
                self.assertEqual(im.size, (w, h))
                self.assertEqual(im.tobytes(), pixels)


class BookFrame(unittest.TestCase):
    def frames(self):
        src = (ROOT / 'src' / 'views' / 'bookframe.lua').read_text()
        w = int(re.search(r'Frame\.W = (\d+)', src).group(1))
        h = int(re.search(r'Frame\.H = (\d+)', src).group(1))
        window = [float(v) for v in re.search(r'Frame\.WINDOW = \{ ([^}]*) \}', src).group(1).split(',')]
        spine = float(re.search(r'Frame\.SPINE = ([\d.]+)', src).group(1))
        for name in ('LTR', 'RTL', 'DARK_LTR', 'DARK_RTL'):
            hexs = re.sub(r'\s+', '', re.search(rf'Frame\.{name} = \[\[(.*?)\]\]', src, re.S).group(1))
            yield name, w, h, window, spine, bytes.fromhex(hexs)

    def test_every_chunk_crc_and_the_full_decode(self):
        for name, w, h, _, _, data in self.frames():
            self.assertEqual(data[:8], b'\x89PNG\r\n\x1a\n', name)
            at = 8
            while at < len(data):
                n = int.from_bytes(data[at:at + 4], 'big')
                kind = data[at + 4:at + 8]
                body = data[at + 8:at + 8 + n]
                crc = int.from_bytes(data[at + 8 + n:at + 12 + n], 'big')
                self.assertEqual(crc, zlib.crc32(kind + body) & 0xFFFFFFFF, f'{name} {kind} crc')
                if kind == b'IDAT':
                    zlib.decompress(body)
                at += 12 + n
            self.assertEqual(at, len(data), f'{name} trailing bytes')
            im = Image.open(io.BytesIO(data))
            im.load()
            self.assertEqual((im.size, im.mode), ((w, h), 'L'), name)

    def test_window_is_flattened_paper(self):
        for name, w, h, window, spine, data in self.frames():
            if name.startswith('DARK'):
                continue
            im = Image.open(io.BytesIO(data)).convert('L')
            px = im.load()
            left, right = (window[0], window[2]) if name == 'LTR' else (1 - window[2], 1 - window[0])
            x0, y0 = int(left * w) + 2, int(window[1] * h) + 2
            x1, y1 = int(right * w) - 2, int(window[3] * h) - 2
            off = [(x, y) for y in range(y0, y1) for x in range(x0, x1) if px[x, y] != 255]
            self.assertEqual(off[:5], [], f'{name} window is paper white')
            at = spine if name == 'LTR' else 1 - spine
            self.assertTrue(at < left or at > right, f'{name} spine is outside the window')

    def test_dark_frame_inverts_background_and_shadow_only(self):
        light = {name: Image.open(io.BytesIO(data)).convert('L')
                 for name, _, _, _, _, data in self.frames() if not name.startswith('DARK')}
        dark = {name.replace('DARK_', ''): Image.open(io.BytesIO(data)).convert('L')
                for name, _, _, _, _, data in self.frames() if name.startswith('DARK')}
        self.assertEqual(set(light), {'LTR', 'RTL'})
        self.assertEqual(set(dark), {'LTR', 'RTL'})
        for name, im in dark.items():
            lm = light[name]
            lpx, dpx = lm.load(), im.load()
            w, h = im.size
            self.assertEqual(dpx[0, 0], 0, f'{name} dark background is black')
            self.assertEqual(lpx[0, 0], 255, f'{name} light background is white')
            sx = 280 if name == 'LTR' else 19
            self.assertGreater(dpx[sx, 360], 0, f'{name} dark shadow is visible')
            self.assertLess(lpx[sx, 360], 255, f'{name} light shadow is visible')
            x0, y0 = int(0.227 * w) + 2, int(0.116 * h) + 2
            x1, y1 = int(0.9 * w) - 2, int(0.892 * h) - 2
            self.assertEqual(dpx[(x0 + x1) // 2, (y0 + y1) // 2], 0, f'{name} dark window is black')
            xs = range(40, 65, 5) if name == 'LTR' else range(w - 65, w - 40, 5)
            same = [(x, y) for y in range(60, 150, 10) for x in xs if dpx[x, y] == lpx[x, y]]
            self.assertEqual(len(same), 9 * 5, f'{name} book spine colors are unchanged')


if __name__ == '__main__':
    unittest.main()
