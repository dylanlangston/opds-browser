local Checksum = dofile('src/image/checksum.lua')
local PNG = dofile('src/image/png.lua')

local function hex(s)
  return (s:gsub('.', function(c)
    return string.format('%02x', c:byte())
  end))
end

local function with_ctx(fake, fn)
  local saved = ctx
  ctx = fake
  local ok, err = pcall(fn)
  ctx = saved
  if not ok then
    error(err, 0)
  end
end

local function crc_for(value)
  return function()
    return value
  end
end

eq(hex(Checksum.crc('', '')), '00000000', 'pure lua crc32 of empty input')
eq(hex(Checksum.crc('abc', '')), '352441c2', 'pure lua crc32')
eq(hex(Checksum.crc('1234', '56789')), 'cbf43926', 'pure lua crc32 with high bit')

local seen
with_ctx({
  hash = {
    crc32 = function(_, data)
      seen = data
      return 891568578
    end,
  },
}, function()
  eq(hex(Checksum.crc('abc', '')), '352441c2', 'native crc32 positive result')
end)
eq(seen, 'abc', 'native crc32 receives both chunks concatenated')

with_ctx({ hash = { crc32 = crc_for(-873187034) } }, function()
  eq(hex(Checksum.crc('1234', '56789')), 'cbf43926', 'native signed crc32 converts to bytes')
end)
local unsigned_high = 3421780262
if unsigned_high % 256 == 38 then
  with_ctx({ hash = { crc32 = crc_for(unsigned_high) } }, function()
    eq(hex(Checksum.crc('1234', '56789')), 'cbf43926', 'native unsigned crc32 converts to bytes')
  end)
end

local function fallback_cases(fake, label)
  with_ctx(fake, function()
    eq(hex(Checksum.crc('abc', '')), '352441c2', label)
  end)
end
fallback_cases({}, 'missing hash table falls back')
fallback_cases({ hash = {} }, 'missing crc32 falls back')
fallback_cases({ hash = {
  crc32 = function()
    error('boom')
  end,
} }, 'crc32 errors fall back')
fallback_cases({ hash = { crc32 = crc_for(nil) } }, 'nil crc32 falls back')
fallback_cases({ hash = { crc32 = crc_for('352441c2') } }, 'string crc32 falls back')
fallback_cases({ hash = { crc32 = crc_for(1.5) } }, 'fractional crc32 falls back')
fallback_cases({ hash = { crc32 = crc_for(4294967296) } }, 'out of range crc32 falls back')
fallback_cases({ hash = { crc32 = crc_for(math.huge - math.huge) } }, 'nan crc32 falls back')

local function u32(s, at)
  local a, b, c, d = s:byte(at, at + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end
local function signed32(s)
  local v = u32(s, 1)
  if v > 2147483647 then
    v = v - 4294967296
  end
  return v
end

local pixels = string.char(0, 1, 2, 3, 4, 5)
local expected = PNG.gray(3, 2, pixels)
local map = {}
local at = 9
while at <= #expected do
  local n = u32(expected, at)
  local kind = expected:sub(at + 4, at + 7)
  local body = expected:sub(at + 8, at + 7 + n)
  local crc = expected:sub(at + 8 + n, at + 11 + n)
  map[kind .. body] = signed32(crc)
  at = at + 12 + n
end
local native_calls = 0
with_ctx({
  hash = {
    crc32 = function(_, data)
      native_calls = native_calls + 1
      return map[data]
    end,
  },
}, function()
  eq(PNG.gray(3, 2, pixels), expected, 'png writer matches golden with native crc32')
end)
eq(native_calls, 3, 'png writer calls native crc32 for every chunk')
