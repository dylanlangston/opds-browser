local Source = dofile('src/image/source.lua')
local Async = dofile('src/async.lua')
local WebP = dofile('src/image/webp.lua')
local Header = dofile('src/image/vp8/header.lua')
local Modes = dofile('src/image/vp8/modes.lua')
local Tokens = dofile('src/image/vp8/tokens.lua')
local Recon = dofile('src/image/vp8/recon.lua')
local Plane = dofile('src/image/vp8/plane.lua')

local VP8 = {}

local segment_id = function(bool, tree)
  if bool:get(tree[1]) == 1 then
    return 2 + bool:get(tree[3])
  end
  return bool:get(tree[2])
end

VP8.open = function(value, opts)
  opts = opts or {}
  local src = Source.of(value)
  local webp, why = WebP.parse(src)
  if not webp then
    return nil, why
  end
  if webp.variant ~= 'vp8' then
    return nil, webp.variant
  end
  local view = Source.view(src, webp.start, webp.size)
  local h, err = Header.parse(view)
  if not h then
    return nil, err
  end
  if h.width * h.height > (opts.max_pixels or 786432) then
    return nil, 'too_large'
  end
  local job = { width = h.width, height = h.height, format = 'webp' }
  job.run = function(self, emit)
    local pw, ph = h.mb_cols * 16, h.mb_rows * 16
    -- Four extra columns hold the above-right pixels used by B_PRED.
    local P = Plane.new(pw + 4, ph)
    local modes = Modes.new(h.mb_cols)
    local left, above = {}, {}
    for c = 1, h.mb_cols do
      above[c] = {}
      for i = 1, 9 do
        above[c][i] = 0
      end
    end
    for row = 0, h.mb_rows - 1 do
      if opts.token and opts.token.cancelled then
        return nil, 'cancelled'
      end
      modes.left = { y_mode = 0, bmodes = {} }
      for i = 1, 9 do
        left[i] = 0
      end
      local token_bool = h.tokens[row % #h.tokens + 1]
      for col = 0, h.mb_cols - 1 do
        if col % 4 == 0 then
          Async.checkpoint()
          if opts.token and opts.token.cancelled then
            return nil, 'cancelled'
          end
        end
        local seg = 0
        if h.segments.enabled and h.segments.update_map then
          seg = segment_id(h.bool, h.segments.tree)
        end
        local skip = h.skip.enabled and h.bool:get(h.skip.prob) or 0
        local m = Modes.decode(modes, h.bool, col + 1)
        local coeffs
        if skip == 1 then
          Tokens.reset(left, above[col + 1], m.y_mode)
        else
          coeffs = Tokens.mb(token_bool, m.y_mode, h.coeff, left, above[col + 1])
        end
        Recon.mb(P, col * 16, row * 16, m.y_mode, m.bmodes, coeffs, h.factors[seg + 1])
      end
      -- Right border for the next row's above-right pixels.
      local v = Plane.get(P, pw - 1, row * 16 + 15)
      for i = 0, 3 do
        Plane.put(P, pw + i, row * 16 + 15, v)
      end
      Async.checkpoint()
      if opts.on_progress then
        pcall(opts.on_progress, (row + 1) / h.mb_rows)
      end
    end
    for y = 0, h.height - 1 do
      if opts.token and opts.token.cancelled then
        return nil, 'cancelled'
      end
      local chars = {}
      for x = 0, h.width - 1 do
        chars[x + 1] = string.char(Plane.get(P, x, y))
      end
      local ok, emit_err = emit(table.concat(chars), y)
      if ok == false then
        return nil, emit_err
      end
      if y % 16 == 15 then
        Async.checkpoint()
      end
    end
    return true
  end
  return job
end

VP8.decode = function(value, opts)
  opts = opts or {}
  local job, err = VP8.open(value, opts)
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

return VP8
