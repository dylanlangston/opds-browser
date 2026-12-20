-- Minimal grayscale PNG writer.
-- The zlib stream uses stored (uncompressed) deflate blocks, so no compressor
-- is needed. CRC32 and Adler32 are split into two 16-bit halves so all
-- arithmetic stays exact on 32-bit and 64-bit Lua (no bitwise operators).

local PNG = {}

local SIGNATURE = '\137PNG\r\n\26\n'

local XOR4 = {}
for a = 0, 15 do
  XOR4[a] = {}
  for b = 0, 15 do
    local x, y, r, place = a, b, 0, 1
    for _ = 1, 4 do
      if x % 2 ~= y % 2 then
        r = r + place
      end
      x, y, place = math.floor(x / 2), math.floor(y / 2), place * 2
    end
    XOR4[a][b] = r
  end
end

local xor8 = function(a, b)
  return XOR4[a % 16][b % 16] + 16 * XOR4[math.floor(a / 16)][math.floor(b / 16)]
end

local xor16 = function(a, b)
  return xor8(a % 256, b % 256) + 256 * xor8(math.floor(a / 256), math.floor(b / 256))
end

local CRC_HI, CRC_LO = {}, {}
for n = 0, 255 do
  local hi, lo = 0, n
  for _ = 1, 8 do
    local low = lo % 2
    hi, lo = math.floor(hi / 2), math.floor(lo / 2) + (hi % 2) * 32768
    if low == 1 then
      hi, lo = xor16(hi, 60856), xor16(lo, 33568)
    end
  end
  CRC_HI[n], CRC_LO[n] = hi, lo
end

local crc_hi, crc_lo = 65535, 65535

local crc_reset = function()
  crc_hi, crc_lo = 65535, 65535
end

local crc_feed = function(s)
  for i = 1, #s do
    local idx = xor8(crc_lo % 256, s:byte(i))
    local nhi = math.floor(crc_hi / 256)
    local nlo = (crc_hi % 256) * 256 + math.floor(crc_lo / 256)
    crc_hi, crc_lo = xor16(nhi, CRC_HI[idx]), xor16(nlo, CRC_LO[idx])
  end
end

local crc_end = function()
  return xor16(crc_hi, 65535), xor16(crc_lo, 65535)
end

local u32 = function(hi, lo)
  return string.char(math.floor(hi / 256), hi % 256, math.floor(lo / 256), lo % 256)
end

local chunk = function(kind, data)
  crc_reset()
  crc_feed(kind)
  crc_feed(data)
  local hi, lo = crc_end()
  return u32(0, #data) .. kind .. data .. u32(hi, lo)
end

local sink_write = function(sink, data)
  if sink.write then
    return sink:write(data)
  end
  return sink(data)
end

local string_sink = function()
  local parts = {}
  return {
    write = function(_, data)
      parts[#parts + 1] = data
      return true
    end,
    result = function()
      return table.concat(parts)
    end,
  }
end

local FLUSH_BYTES = 16384

PNG.encoder = function(sink, w, h, opts)
  opts = opts or {}
  local encoder = {
    w = w,
    h = h,
    rows = 0,
    raw = {},
    raw_len = 0,
    a = 1,
    b = 0,
    partial = '',
    sink = sink,
    first_idat = true,
    started = false,
  }

  local function ensure_started()
    if not encoder.started then
      encoder.started = true
      sink_write(sink, SIGNATURE .. chunk('IHDR', u32(0, w) .. u32(0, h) .. '\8\0\0\0\0'))
    end
  end

  local function block(data, final)
    local len = #data
    local head = string.char(
      final and 1 or 0,
      len % 256,
      math.floor(len / 256) % 256,
      255 - len % 256,
      255 - math.floor(len / 256) % 256
    )
    local a, b = encoder.a, encoder.b
    for i = 1, len do
      a = (a + data:byte(i)) % 65521
      b = (b + a) % 65521
    end
    encoder.a, encoder.b = a, b
    return head .. data
  end

  local function flush(final)
    ensure_started()
    local data = table.concat(encoder.raw)
    encoder.raw, encoder.raw_len = {}, 0
    local idat = block(data, final)
    if encoder.first_idat then
      encoder.first_idat = false
      idat = '\120\1' .. idat
    end
    if final then
      idat = idat .. u32(encoder.b, encoder.a)
    end
    sink_write(sink, chunk('IDAT', idat))
  end

  encoder.row = function(_, row)
    ensure_started()
    if #row ~= w then
      return nil, 'row_size'
    end
    encoder.raw[#encoder.raw + 1] = '\0' .. row
    encoder.raw_len = encoder.raw_len + w + 1
    encoder.rows = encoder.rows + 1
    if encoder.raw_len >= FLUSH_BYTES then
      flush(false)
    end
    return true
  end

  encoder.pixels = function(_, data, len)
    ensure_started()
    len = len or #data
    if encoder.rows >= h then
      return nil, 'too_many_rows'
    end
    local parts = {}
    local at = 1
    if #encoder.partial > 0 then
      local need = w - #encoder.partial
      local take = data:sub(1, math.min(need, len))
      local merged = encoder.partial .. take
      at = #take + 1
      if #merged == w then
        parts[#parts + 1] = merged
        encoder.partial = ''
      else
        encoder.partial = merged
      end
    end
    while at + w - 1 <= len do
      parts[#parts + 1] = data:sub(at, at + w - 1)
      at = at + w
    end
    if at <= len then
      encoder.partial = data:sub(at, len)
    end
    for _, row in ipairs(parts) do
      local ok, err = encoder:row(row)
      if not ok then
        return nil, err
      end
    end
    return true
  end

  encoder.finish = function()
    ensure_started()
    if encoder.rows ~= h then
      return nil, 'row_count'
    end
    if #encoder.partial > 0 then
      return nil, 'partial_row'
    end
    flush(true)
    sink_write(sink, chunk('IEND', ''))
    return true
  end

  return encoder
end

PNG.gray = function(w, h, pixels)
  local sink = string_sink()
  local enc = PNG.encoder(sink, w, h)
  enc:pixels(pixels, w * h)
  enc:finish()
  return sink.result()
end

return PNG
