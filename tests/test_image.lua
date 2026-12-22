local Image = dofile('src/image.lua')

eq(
  Image.ACCEPT,
  'image/png, image/jpeg, image/bmp, image/gif, image/svg+xml, */*;q=0.1',
  'shared image accept header'
)
check(not Image.ACCEPT:find('image/webp', 1, true), 'webp is not preferred explicitly')
eq(Image.format('\255\216\255\224'), 'jpeg', 'jpeg magic')
eq(Image.format('\137PNG\r\n\26\n' .. 'rest'), 'png', 'png magic')
eq(Image.format('BM' .. 'rest'), 'bmp', 'bmp magic')
eq(Image.format('RIFF\0\0\0\0WEBPVP8 '), 'webp', 'webp magic')
eq(Image.format('GIF89a'), 'gif', 'gif magic')
eq(Image.format('  <svg xmlns="http://www.w3.org/2000/svg">'), 'svg', 'svg with leading space')
eq(Image.format('<?xml version="1.0"?><svg>'), 'svg', 'xml wrapped svg')
eq(Image.format('<!DOCTYPE html><html>'), 'html', 'html')
eq(Image.format('not an image'), nil, 'unknown')
eq(Image.format(''), nil, 'empty')
local svg_prolog = '\239\187\191<?xml version="1.0"?><!-- note -->'
  .. '<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">'
  .. '<svg:svg xmlns:svg="http://www.w3.org/2000/svg"><svg:rect width="1" height="1"/></svg:svg>'
eq(Image.format(svg_prolog), 'svg', 'bom comment doctype namespaced svg')
local root, gt = Image.svg_root(svg_prolog)
eq(svg_prolog:sub(root, root + 7), '<svg:svg', 'svg root location')
eq(svg_prolog:byte(gt), 62, 'svg root end')
local long_svg = '<?xml version="1.0"?><!--' .. string.rep('x', 4096) .. '--><svg viewBox="0 0 1 1"/>'
eq(Image.format(long_svg), 'svg', 'svg after long prolog')
local too_long_svg = '<!--' .. string.rep('x', Image.SNIFF_BYTES) .. '--><svg/>'
eq(Image.format(too_long_svg), nil, 'svg prolog beyond sniff limit')
eq(Image.svg_root('<html><body/></html>'), nil, 'non-svg root rejected')
eq(Image.svg_root('<!-- unterminated <svg/>'), nil, 'unterminated svg prolog rejected')

local DataURL = dofile('src/image/dataurl.lua')
eq(DataURL.mime('data:image/png;base64,abc'), 'image/png', 'data url mime')
eq(DataURL.is('data:image/jpeg;base64,abc'), true, 'data url recognized')
eq(DataURL.is('https://x.org/c.jpg'), false, 'http url is not data')
local native_called
local fake_ctx = {
  base64 = {
    decode = function(self, data)
      native_called = { self, data }
      return 'bytes'
    end,
  },
}
local data_bytes, data_mime = DataURL.decode(fake_ctx, 'data:image/png;base64,aGVsbG8=')
eq(data_bytes, 'bytes', 'native base64 decode used')
eq(data_mime, 'image/png', 'decoded mime returned')
check(native_called[1] == fake_ctx.base64, 'decode called on the base64 object')
eq(native_called[2], 'aGVsbG8=', 'decode receives the base64 payload')
eq(DataURL.decode({}, 'data:image/png;base64,aGVsbG8='), nil, 'missing native decode degrades')
eq(DataURL.decode(fake_ctx, 'data:text/html;base64,abc'), nil, 'non-image data url refused')
eq(DataURL.decode(fake_ctx, 'data:image/svg+xml,%3Csvg%2F%3E'), '<svg/>', 'percent data url decoded')
eq(DataURL.decode(fake_ctx, 'not-a-data-url'), nil, 'malformed data url refused')

local WebP = dofile('src/image/webp.lua')
local riff = function(kind, body)
  local n = 4 + 8 + #body
  local size = string.char(n % 256, math.floor(n / 256) % 256, 0, 0)
  local len = string.char(#body % 256, math.floor(#body / 256) % 256, 0, 0)
  return 'RIFF' .. size .. 'WEBP' .. kind .. len .. body
end
local webp = assert(WebP.parse(riff('VP8 ', 'frame')))
eq(webp.variant, 'vp8', 'vp8 payload found')
eq(webp.size, 5, 'vp8 payload size')
eq(WebP.parse('not a webp'), nil, 'non-webp rejected')

local JPEG = dofile('src/image/jpeg.lua')
local be16 = function(n)
  return string.char(math.floor(n / 256) % 256, n % 256)
end
local seg = function(marker, body)
  return string.char(255, marker) .. be16(#body + 2) .. body
end
local dqt = seg(0xDB, '\0' .. string.rep('\1', 64))
local sof = seg(0xC0, '\8' .. be16(65535) .. be16(65535) .. '\1' .. '\1' .. '\17' .. '\0')
local dht = function(tc)
  return seg(0xC4, string.char(tc) .. '\1' .. string.rep('\0', 15) .. '\0')
end
local sos = seg(0xDA, '\1' .. '\1' .. '\0' .. '\0' .. '\63' .. '\0')
local huge_jpeg = '\255\216' .. dqt .. sof .. dht(0) .. dht(16) .. sos .. '\0\255\217'
local jimg, jerr = JPEG.decode(huge_jpeg)
eq(jimg, nil, 'a jpeg with huge dimensions is refused')
eq(jerr, 'too_large', 'huge jpeg error')

local sof_sampling = seg(0xC0, '\8' .. be16(64) .. be16(64) .. '\1' .. '\1' .. '\85' .. '\0')
local bad_sampling = '\255\216' .. dqt .. sof_sampling .. dht(0) .. dht(16) .. sos .. '\0\255\217'
local bimg, berr = JPEG.decode(bad_sampling)
eq(bimg, nil, 'a jpeg with huge sampling factors is refused')
eq(berr, 'bad_frame', 'bad sampling error')

local f = assert(io.open('fixtures/bench_cover.jpg', 'rb'))
local cover = f:read('a')
f:close()
local saved = JPEG.MAX_BLOCKS
JPEG.MAX_BLOCKS = 0
local limited, lerr = JPEG.decode(cover)
JPEG.MAX_BLOCKS = saved
eq(limited, nil, 'the block budget stops work')
eq(lerr, 'too_large', 'block budget error')
local decoded = assert(JPEG.decode(cover))
check(decoded.width > 0 and decoded.height > 0, 'the same cover decodes under the real budget')

local GIF = dofile('src/image/gif.lua')
local le16 = function(n)
  return string.char(n % 256, math.floor(n / 256) % 256)
end
local huge_gif = 'GIF89a'
  .. le16(1)
  .. le16(1)
  .. '\0\0\0'
  .. '\44'
  .. le16(0)
  .. le16(0)
  .. le16(65535)
  .. le16(65535)
  .. '\0'
  .. '\2'
  .. '\2'
  .. '\44'
  .. '\0'
  .. '\59'
local hg, hgerr = GIF.decode(huge_gif)
eq(hg, nil, 'a huge frame descriptor is rejected')
eq(hgerr, 'too_large', 'huge frame reports too_large')

local big_canvas_gif = 'GIF89a'
  .. le16(4096)
  .. le16(4096)
  .. '\0\0\0'
  .. '\44'
  .. le16(0)
  .. le16(0)
  .. le16(4096)
  .. le16(4096)
  .. '\0'
  .. '\2'
  .. '\2'
  .. '\44'
  .. '\0'
  .. '\59'
local bg, bgerr = GIF.decode(big_canvas_gif)
eq(bg, nil, 'an oversized logical canvas is rejected')
eq(bgerr, 'too_large', 'oversized canvas reports too_large')

local token = { cancelled = true }
local cg, cerr = GIF.decode(
  'GIF89a'
    .. le16(1)
    .. le16(1)
    .. '\0\0\0'
    .. '\44'
    .. le16(0)
    .. le16(0)
    .. le16(1)
    .. le16(1)
    .. '\0'
    .. '\2\2\44\0\59',
  { token = token }
)
eq(cg, nil, 'a cancelled token stops GIF decode')
eq(cerr, 'cancelled', 'cancelled GIF reports cancelled')

local LZW = dofile('src/image/gif/lzw.lua')
local exp = string.rep('\4', 4)
local eout, eerr = LZW.decode(string.rep('\255', 4096), 2, { max_out = 8 })
check(eout == nil or #eout <= 8, 'lzw output is bounded by max_out')

local truncated = GIF.decode('GIF89a' .. le16(1) .. le16(1) .. '\0\0\0' .. '\33\249')
check(truncated ~= nil, 'a truncated graphic-control extension is survived')
eq(#truncated.frames, 0, 'and yields no frame')

local Meta = dofile('src/image/jpeg/meta.lua')
local bad_dqt = '\255\216' .. seg(0xDB, '\16' .. string.rep('\1', 64)) .. '\255\217'
local dq_meta, dq_err = Meta.parse(bad_dqt)
eq(dq_meta, nil, '16-bit quant tables are rejected')
eq(dq_err, 'bad_quant', 'bad_quant reported')
local bad_kraft = '\255\216'
  .. seg(0xC4, '\0' .. string.char(3) .. string.rep('\0', 15) .. '\0\0\0')
  .. '\255\217'
local k_meta, k_err = Meta.parse(bad_kraft)
eq(k_meta, nil, 'oversubscribed Huffman table is rejected')
eq(k_err, 'bad_huffman', 'bad_huffman reported')
local bad_prec = '\255\216' .. seg(0xC0, '\12\0\1\0\1\1\1\17\0') .. '\255\217'
local p_meta, p_err = Meta.parse(bad_prec)
eq(p_meta, nil, 'non-8-bit precision is rejected')
eq(p_err, 'bad_frame', 'bad_frame reported for precision')
local bad_samp = '\255\216' .. seg(0xC0, '\8\0\1\0\1\1\1\0\0') .. '\255\217'
local s_meta, s_err = Meta.parse(bad_samp)
eq(s_meta, nil, 'zero sampling factors are rejected')
eq(s_err, 'bad_frame', 'bad_frame reported for sampling')
local bad_dc = '\255\216'
  .. seg(0xDB, '\0' .. string.rep('\1', 64))
  .. seg(0xC0, '\8\0\8\0\8\1\1\17\0')
  .. seg(0xC4, '\0' .. string.char(1) .. string.rep('\0', 15) .. string.char(12))
  .. seg(0xC4, '\16' .. string.char(1) .. string.rep('\0', 15) .. '\0')
  .. seg(0xDA, '\1\1\0\0\63\0')
  .. '\0\255\217'
local dc_img, dc_err = JPEG.decode(bad_dc)
eq(dc_img, nil, 'invalid DC category is rejected')
eq(dc_err, 'bad_huffman', 'bad DC category reports bad_huffman')
