-- Baseline JPEG to 1/8-scale grayscale.
-- Only DC coefficients become pixels: one per 8x8 block. AC and chroma tokens
-- are still parsed, but only to keep the entropy stream in sync. No IDCT.
-- Rows stream out of JPEG.open(...):run(emit) with checkpoints for async tasks.

local Source = dofile('src/image/source.lua')
local Meta = dofile('src/image/jpeg/meta.lua')
local Bits = dofile('src/image/jpeg/bits.lua')
local Async = dofile('src/async.lua')

local JPEG = {}

JPEG.MAX_PIXELS = 1048576
JPEG.MAX_BLOCKS = 4 * JPEG.MAX_PIXELS

local POW = Bits.POW

local clamp = function(v)
  v = math.floor(v + 0.5)
  if v < 0 then
    return 0
  end
  return v > 255 and 255 or v
end

JPEG.open = function(value, opts)
  opts = opts or {}
  local src = Source.of(value)
  local meta, err = Meta.parse(src)
  if not meta then
    return nil, err or 'bad_jpeg'
  end
  local frame, scan = meta.frame, meta.scan
  local y_id, max_h, max_v, y_v = frame.comps[1].id, 1, 1, 1
  local best = 0
  for _, c in ipairs(frame.comps) do
    max_h, max_v = math.max(max_h, c.h), math.max(max_v, c.v)
    if c.h * c.v > best then
      best, y_id, y_v = c.h * c.v, c.id, c.v
    end
  end
  local tables = {}
  for i, sc in ipairs(scan.comps) do
    for _, c in ipairs(frame.comps) do
      if c.id == sc.id then
        tables[i] = { comp = c, dc = meta.dc[sc.td], ac = meta.ac[sc.ta] }
      end
    end
  end
  for _, t in ipairs(tables) do
    if not t.dc or not t.ac or not meta.qt[t.comp.tq] then
      return nil, 'bad_tables'
    end
    t.dc_sym, t.dc_len = Bits.fast_table(t.dc)
    t.ac_sym, t.ac_len = Bits.fast_table(t.ac)
  end
  local out_w, out_h = math.ceil(frame.w / 8), math.ceil(frame.h / 8)
  if out_w * out_h > (opts.max_pixels or JPEG.MAX_PIXELS) then
    return nil, 'too_large'
  end
  local single = #tables == 1
  local mcu_w = single and math.ceil(frame.w * tables[1].comp.h / (8 * max_h))
    or math.ceil(frame.w / (8 * max_h))
  local mcu_h = single and math.ceil(frame.h * tables[1].comp.v / (8 * max_v))
    or math.ceil(frame.h / (8 * max_v))
  local rows_per_mcu = single and 1 or y_v

  local job = { width = out_w, height = out_h, format = 'jpeg' }

  job.run = function(self, emit)
    local bits = Bits.new(src, scan.start)
    local extend = function(v, n)
      local half = POW[n - 1]
      return v < half and v - 2 * half + 1 or v
    end
    local preds, count, blocks = {}, 0, 0
    for my = 0, mcu_h - 1 do
      if opts.token and opts.token.cancelled then
        return nil, 'cancelled'
      end
      local rows = {}
      for mx = 0, mcu_w - 1 do
        if meta.restart > 0 and count > 0 and count % meta.restart == 0 then
          bits:restart()
          for i = 1, #preds do
            preds[i] = 0
          end
        end
        count = count + 1
        for i, t in ipairs(tables) do
          local comp = t.comp
          local bh = single and 1 or comp.h
          local bv = single and 1 or comp.v
          for by = 0, bv - 1 do
            for bx = 0, bh - 1 do
              blocks = blocks + 1
              if blocks > (opts.max_blocks or JPEG.MAX_BLOCKS) then
                return nil, 'too_large'
              end
              if blocks % 32 == 0 then
                Async.checkpoint()
                if opts.token and opts.token.cancelled then
                  return nil, 'cancelled'
                end
              end
              local s = bits:symbol(t.dc_sym, t.dc_len, t.dc)
              local diff = s > 0 and extend(bits:receive(s), s) or 0
              preds[i] = (preds[i] or 0) + diff
              if comp.id == y_id then
                local px = single and mx or mx * comp.h + bx
                local py = single and my or my * comp.v + by
                if px < out_w and py < out_h then
                  local row = rows[py]
                  if not row then
                    row = {}
                    rows[py] = row
                  end
                  row[px + 1] = clamp(preds[i] * meta.qt[comp.tq][1] / 8 + 128)
                end
              end
              local k = 1
              while k < 64 do
                local rs = bits:symbol(t.ac_sym, t.ac_len, t.ac)
                local r, size = math.floor(rs / 16), rs % 16
                if size == 0 then
                  if r == 15 then
                    k = k + 16
                  else
                    break
                  end
                else
                  k = k + r
                  bits:drop(size)
                  k = k + 1
                end
              end
            end
          end
        end
      end
      for r = 0, rows_per_mcu - 1 do
        local py = my * rows_per_mcu + r
        if py < out_h then
          local row = rows[py]
          local parts = {}
          for px = 1, out_w do
            parts[px] = string.char(row and row[px] or 128)
          end
          local ok, emit_err = emit(table.concat(parts), py)
          if ok == false then
            return nil, emit_err
          end
        end
      end
      Async.checkpoint()
      if opts.on_progress then
        pcall(opts.on_progress, (my + 1) / mcu_h)
      end
    end
    return true
  end

  return job
end

JPEG.decode = function(value, opts)
  opts = opts or {}
  local job, err = JPEG.open(value, opts)
  if not job then
    return nil, err
  end
  local rows = {}
  local ok, run_err = job:run(function(row, y)
    rows[y] = row
  end)
  if not ok then
    return nil, run_err
  end
  local pixels = {}
  for y = 0, job.height - 1 do
    pixels[#pixels + 1] = rows[y] or string.rep('\128', job.width)
  end
  return { width = job.width, height = job.height, pixels = table.concat(pixels) }
end

return JPEG
