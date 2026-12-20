-- GIF87a/89a decoder.
-- Walks the block stream, composites frames with their disposal rules and
-- returns 8-bit grayscale frames. Covers only ever use the first frame.

local Source = dofile('src/image/source.lua')
local Async = dofile('src/async.lua')
local LZW = dofile('src/image/gif/lzw.lua')
local Blocks = dofile('src/image/gif/blocks.lua')

local GIF = {}

GIF.MAX_PIXELS = 262144
GIF.MAX_FRAMES = 16

local u16, palette, sub_blocks, row_order = Blocks.u16, Blocks.palette, Blocks.sub_blocks, Blocks.row_order

GIF.decode = function(value, opts)
  opts = opts or {}
  local data = Source.of(value)
  if not Source.is(data) or data:sub(1, 3) ~= 'GIF' then
    return nil, 'not_gif'
  end
  local total = data:size()
  local w, h = u16(data, 7), u16(data, 9)
  if w * h > (opts.max_pixels or GIF.MAX_PIXELS) then
    return nil, 'too_large'
  end
  local packed = data:byte(11) or 0
  local at = 14
  local global
  if packed >= 128 then
    local n = 2 ^ (packed % 8 + 1)
    global = palette(data, at, n)
    at = at + 3 * n
  end
  local background = global and global[data:byte(12)] or 0
  local canvas = {}
  for i = 1, w * h do
    canvas[i] = background
  end
  local frames = {}
  local max_frames = opts.max_frames or GIF.MAX_FRAMES
  local delay, transparent, disposal = 0, nil, 0
  while at <= total and #frames < max_frames do
    local block = data:byte(at)
    at = at + 1
    if block == 0x3B then
      break
    elseif block == 0x21 then
      local label = data:byte(at)
      at = at + 1
      if label == 0xF9 then
        local n = data:byte(at)
        if not n or at + n > total then
          break
        end
        local flags = data:byte(at + 1) or 0
        delay = u16(data, at + 2) * 10
        transparent = data:byte(at + 4)
        disposal = math.floor(flags / 4) % 8
        if flags % 2 == 0 then
          transparent = nil
        end
        at = at + n + 2
      else
        _, at = sub_blocks(data, at)
      end
    elseif block == 0x2C then
      local left, top = u16(data, at), u16(data, at + 2)
      local fw, fh = u16(data, at + 4), u16(data, at + 6)
      local fpacked = data:byte(at + 8) or 0
      at = at + 9
      local colors = global
      if fpacked >= 128 then
        local n = 2 ^ (fpacked % 8 + 1)
        colors = palette(data, at, n)
        at = at + 3 * n
      end
      local min_size = data:byte(at)
      local blob, next_at = sub_blocks(data, at + 1)
      at = next_at
      local indices = LZW.decode(blob, min_size)
      local saved
      if disposal == 3 then
        saved = {}
        for i = 1, #canvas do
          saved[i] = canvas[i]
        end
      end
      local order = row_order(fh, math.floor(fpacked / 64) % 2 == 1)
      local vis_w = math.max(0, math.min(fw, w - left))
      local vis_h = math.max(0, math.min(fh, h - top))
      for n, y in ipairs(order) do
        if n % 16 == 0 then
          Async.checkpoint()
        end
        if y < vis_h then
          local base = (n - 1) * fw
          for x = 0, vis_w - 1 do
            local idx = indices:byte(base + x + 1)
            if idx and idx ~= transparent then
              canvas[(top + y) * w + (left + x) + 1] = colors and colors[idx] or 0
            end
          end
        end
      end
      local pixels = {}
      for i = 1, w * h do
        if i % 4096 == 0 then
          Async.checkpoint()
        end
        pixels[i] = string.char(canvas[i] or 0)
      end
      frames[#frames + 1] = { pixels = table.concat(pixels), delay = delay }
      if disposal == 2 then
        for y = top, math.min(top + fh - 1, h - 1) do
          for x = left, math.min(left + fw - 1, w - 1) do
            canvas[y * w + x + 1] = background
          end
        end
      elseif disposal == 3 and saved then
        canvas = saved
      end
      delay, transparent, disposal = 0, nil, 0
    else
      break
    end
  end
  return { width = w, height = h, frames = frames }
end

GIF.open = function(value, opts)
  opts = opts or {}
  local src = Source.of(value)
  if not Source.is(src) or src:sub(1, 3) ~= 'GIF' then
    return nil, 'not_gif'
  end
  local w, h = u16(src, 7), u16(src, 9)
  if w < 1 or h < 1 then
    return nil, 'bad_size'
  end
  if w * h > (opts.max_pixels or GIF.MAX_PIXELS) then
    return nil, 'too_large'
  end
  local job = { width = w, height = h, format = 'gif' }
  job.run = function(self, emit)
    local img, err = GIF.decode(src, {
      max_pixels = opts.max_pixels,
      max_frames = opts.max_frames or 1,
      token = opts.token,
    })
    if not img then
      return nil, err or 'bad_gif'
    end
    local frames = img.frames or {}
    for f, frame in ipairs(frames) do
      if opts.on_frame then
        opts.on_frame(f, frame.delay)
      end
      for y = 0, img.height - 1 do
        if opts.token and opts.token.cancelled then
          return nil, 'cancelled'
        end
        local row = frame.pixels:sub(y * img.width + 1, (y + 1) * img.width)
        local ok, e = emit(row, y, f)
        if ok == false then
          return nil, e
        end
        if y % 16 == 0 then
          Async.checkpoint()
        end
      end
      Async.checkpoint()
      if opts.on_progress then
        pcall(opts.on_progress, f / #frames)
      end
    end
    return true
  end
  return job
end

GIF.first = function(data, opts)
  opts = opts or {}
  opts.max_frames = 1
  local gif = GIF.decode(data, opts)
  if not gif or not gif.frames[1] then
    return nil, 'no_frame'
  end
  return { width = gif.width, height = gif.height, pixels = gif.frames[1].pixels }
end

return GIF
