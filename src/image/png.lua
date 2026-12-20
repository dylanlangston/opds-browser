-- Minimal grayscale PNG writer.
-- The zlib stream uses stored (uncompressed) deflate blocks, so no compressor
-- is needed. CRC32 and Adler32 live in checksum.lua and keep exact arithmetic
-- on 32-bit and 64-bit Lua without bitwise operators.

local Chars = dofile('src/image/chars.lua')
local Checksum = dofile('src/image/checksum.lua')
local Async = dofile('src/async.lua')

local PNG = {}

local SIGNATURE = '\137PNG\r\n\26\n'
local CHAR = Chars.byte

local u32 = function(hi, lo)
  return CHAR[math.floor(hi / 256)] .. CHAR[hi % 256] .. CHAR[math.floor(lo / 256)] .. CHAR[lo % 256]
end

local function chunk(kind, data)
  return u32(0, #data) .. kind .. data .. Checksum.crc(kind, data)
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

  local function flush(final)
    ensure_started()
    local data = table.concat(encoder.raw)
    encoder.raw, encoder.raw_len = {}, 0
    local len = #data
    local head = CHAR[final and 1 or 0]
      .. CHAR[len % 256]
      .. CHAR[math.floor(len / 256) % 256]
      .. CHAR[255 - len % 256]
      .. CHAR[255 - math.floor(len / 256) % 256]
    encoder.a, encoder.b = Checksum.adler_feed(encoder.a, encoder.b, data)
    local idat = head .. data
    if encoder.first_idat then
      encoder.first_idat = false
      idat = '\120\1' .. idat
    end
    if final then
      idat = idat .. u32(encoder.b, encoder.a)
    end
    sink_write(sink, chunk('IDAT', idat))
    Async.checkpoint()
  end

  encoder.row = function(_, row)
    ensure_started()
    if #row ~= w then
      return nil, 'row_size'
    end
    local raw = encoder.raw
    raw[#raw + 1] = '\0'
    raw[#raw + 1] = row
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
