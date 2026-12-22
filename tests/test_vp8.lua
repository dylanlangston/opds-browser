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

local le32 = function(n)
  return string.char(
    n % 256,
    math.floor(n / 256) % 256,
    math.floor(n / 65536) % 256,
    math.floor(n / 16777216) % 256
  )
end
local chunk = function(tag, body)
  return tag .. le32(#body) .. body .. (#body % 2 == 1 and '\0' or '')
end
local wrap_riff = function(body)
  return 'RIFF' .. le32(4 + #body) .. 'WEBP' .. body
end
local base = assert(WebP.parse(webp_raw))
local vp8_payload = webp_raw:sub(base.start, base.start + base.size - 1)
local vp8x_body = string.char(2, 0, 0, 0, 63, 0, 0, 63, 0, 0)
local wrapped = wrap_riff(chunk('VP8X', vp8x_body) .. chunk('VP8 ', vp8_payload))
local inner = assert(WebP.parse(wrapped))
eq(inner.variant, 'vp8', 'VP8X unwraps to VP8')
eq(inner.width, 64, 'VP8X canvas width kept')
eq(inner.height, 64, 'VP8X canvas height kept')
eq(inner.animated, true, 'VP8X animation flag kept on inner VP8')
local vjob = assert(VP8.open(wrapped))
eq(vjob.width, 64, 'VP8X wrapped VP8 opens')
local wrapped_img = assert(VP8.decode(wrapped))
eq(wrapped_img.width, 64, 'VP8X wrapped VP8 width')
eq(wrapped_img.height, 64, 'VP8X wrapped VP8 height')
eq(wrapped_img.pixels, read('vp8_64.raw'), 'VP8X wrapped VP8 matches the reference')
local Codec = dofile('src/image/codec.lua')
local cjob = assert(Codec.open(wrapped))
eq(cjob.format, 'webp', 'VP8X wrapped VP8 opens through Codec')
local rows = {}
local ok, run_err = cjob:run(function(row, y)
  rows[y + 1] = row
end)
check(ok, 'VP8X wrapped VP8 runs through Codec: ' .. tostring(run_err))
eq(table.concat(rows), wrapped_img.pixels, 'VP8X wrapped VP8 Codec rows match')
local inner_l = assert(WebP.parse(wrap_riff(chunk('VP8X', vp8x_body) .. chunk('VP8L', 'data'))))
eq(inner_l.variant, 'vp8l', 'VP8X unwraps to VP8L')
eq(inner_l.width, 64, 'VP8X canvas width kept for VP8L')
eq(inner_l.height, 64, 'VP8X canvas height kept for VP8L')
eq(inner_l.animated, true, 'VP8X animation flag kept on inner VP8L')
