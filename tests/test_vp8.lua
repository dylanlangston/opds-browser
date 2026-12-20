local VP8 = dofile('src/image/vp8/decoder.lua')
local Header = dofile('src/image/vp8/header.lua')

local read = function(name)
  local f = assert(io.open('fixtures/' .. name, 'rb'))
  local s = f:read('a')
  f:close()
  return s
end

local keyframe = function(bool_bytes)
  local raw = #bool_bytes * 32
  local tag = string.char(raw % 256, math.floor(raw / 256) % 256, math.floor(raw / 65536) % 256)
  return tag .. string.char(0x9D, 0x01, 0x2A, 16, 0, 16, 0) .. bool_bytes .. '\0'
end

for _, case in ipairs({
  { string.char(0x00, 0x00), 0, 0 },
  { string.char(0x40, 0x00), 0, 1 },
  { string.char(0x80, 0x00), 1, 0 },
  { string.char(0xBF, 0x80), 1, 1 },
}) do
  local h = assert(Header.parse(keyframe(case[1])))
  eq(h.color_space, case[2], 'color_space consumed')
  eq(h.clamping_type, case[3], 'clamping_type consumed')
end

local img = assert(VP8.decode(read('vp8_64.webp')))
eq(img.width, 64, 'vp8 width')
eq(img.height, 64, 'vp8 height')
eq(img.pixels, read('vp8_64.raw'), 'vp8 luma matches the recorded reference')

local bad, why = VP8.decode('not a webp')
eq(bad, nil, 'non-webp rejected')
eq(why, 'not_webp', 'reason kept')

local riff = 'RIFF' .. string.char(12, 0, 0, 0) .. 'WEBP' .. 'VP8L' .. string.char(4, 0, 0, 0) .. 'data'
local lossless, kind = VP8.decode(riff)
eq(lossless, nil, 'vp8l is not decoded')
eq(kind, 'vp8l', 'vp8l reported')

local Padded = dofile('src/image/vp8/decoder.lua')
eq(Padded.MAX_PIXELS, 262144, 'VP8 default pixel cap matches the docs')
local webp_raw = read('vp8_64.webp')
local at = assert(webp_raw:find('VP8 ', 1, true))
local tall = webp_raw:sub(1, at + 13) .. string.char(1, 0, 255, 63) .. webp_raw:sub(at + 18)
local tall_job, tall_err = Padded.open(tall, { max_pixels = 20000 })
eq(tall_job, nil, 'extreme aspect ratio is rejected on padded macroblock pixels')
eq(tall_err, 'too_large', 'padded cap reports too_large')
local WebP = dofile('src/image/webp.lua')
local vp8x = 'RIFF'
  .. string.char(22, 0, 0, 0)
  .. 'WEBP'
  .. 'VP8X'
  .. string.char(10, 0, 0, 0)
  .. string.char(2, 0, 0, 0, 0, 0, 0, 0, 0, 0)
local parsed, perr2 = WebP.parse(vp8x)
check(parsed and parsed.variant == 'vp8x', 'VP8X container parses')
eq(parsed.animated, true, 'VP8X animation flag is bit 1')
