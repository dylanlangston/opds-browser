-- Uncompressed BMP (BI_RGB, 8/24/32 bpp) streaming to grayscale rows.
local Source = dofile('src/image/source.lua')
local Async = dofile('src/async.lua')

local BMP = {}

BMP.MAX_PIXELS = 1048576

local u16 = function(s, at)
  local a, b = s:byte(at), s:byte(at + 1)
  if not a or not b then
    return nil
  end
  return a + b * 256
end

local u32 = function(s, at)
  local a, b, c, d = s:byte(at), s:byte(at + 1), s:byte(at + 2), s:byte(at + 3)
  if not a or not b or not c or not d then
    return nil
  end
  return a + b * 256 + c * 65536 + d * 16777216
end

local i32 = function(s, at)
  local v = u32(s, at)
  if not v then
    return nil
  end
  if v >= 2147483648 then
    return v - 4294967296
  end
  return v
end

local luma = function(r, g, b)
  return math.floor(0.299 * r + 0.587 * g + 0.114 * b + 0.5)
end

BMP.open = function(value, opts)
  opts = opts or {}
  local src = Source.of(value)
  if not Source.is(src) or src:sub(1, 2) ~= 'BM' or src:size() < 54 then
    return nil, 'not_bmp'
  end
  local offset = u32(src, 11)
  local dib = u32(src, 15)
  local width = i32(src, 19)
  local height = i32(src, 23)
  local bpp = u16(src, 29)
  local compression = u32(src, 31)
  if not offset or not dib or not width or not height or not bpp or not compression then
    return nil, 'truncated'
  end
  if compression ~= 0 or width < 1 or height == 0 then
    return nil, 'unsupported'
  end
  if bpp ~= 8 and bpp ~= 24 and bpp ~= 32 then
    return nil, 'unsupported'
  end
  local topdown = height < 0
  local h = topdown and -height or height
  local w = width
  if w * h > (opts.max_pixels or BMP.MAX_PIXELS) then
    return nil, 'too_large'
  end
  local stride = math.floor((bpp * w + 31) / 32) * 4
  if offset + stride * h > src:size() then
    return nil, 'truncated'
  end
  local palette
  if bpp == 8 then
    local count = math.min(256, math.floor((offset - 14 - dib) / 4))
    palette = {}
    for i = 0, count - 1 do
      local at = 15 + dib + i * 4
      palette[i] = string.char(luma(src:byte(at + 2), src:byte(at + 1), src:byte(at)))
    end
  end

  local job = { width = w, height = h, format = 'bmp' }
  job.run = function(self, emit)
    for y = 0, h - 1 do
      if opts.token and opts.token.cancelled then
        return nil, 'cancelled'
      end
      local fy = topdown and y or (h - 1 - y)
      local row = src:sub(offset + fy * stride + 1, offset + fy * stride + stride)
      local chars = {}
      if bpp == 8 then
        for x = 0, w - 1 do
          local idx = row:byte(x + 1) or 0
          chars[x + 1] = palette[idx] or '\0'
        end
      elseif bpp == 24 then
        for x = 0, w - 1 do
          local b, g, r = row:byte(x * 3 + 1), row:byte(x * 3 + 2), row:byte(x * 3 + 3)
          chars[x + 1] = string.char(luma(r or 0, g or 0, b or 0))
        end
      else
        for x = 0, w - 1 do
          local b, g, r = row:byte(x * 4 + 1), row:byte(x * 4 + 2), row:byte(x * 4 + 3)
          chars[x + 1] = string.char(luma(r or 0, g or 0, b or 0))
        end
      end
      local ok, err = emit(table.concat(chars), y)
      if ok == false then
        return nil, err
      end
      if y % 8 == 0 then
        Async.checkpoint()
      end
      if opts.on_progress and (y % 16 == 0 or y == h - 1) then
        pcall(opts.on_progress, (y + 1) / h)
      end
    end
    return true
  end
  return job
end

BMP.decode = function(value, opts)
  opts = opts or {}
  local job, err = BMP.open(value, opts)
  if not job then
    return nil, err
  end
  local rows = {}
  local ok, run_err = job:run(function(row, y)
    rows[y + 1] = row
  end)
  if not ok then
    return nil, run_err
  end
  return { width = job.width, height = job.height, pixels = table.concat(rows) }
end

return BMP
