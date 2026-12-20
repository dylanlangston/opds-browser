-- Marker parser for baseline JPEG.
-- Collects quant tables, Huffman tables, frame size/sampling and the scan
-- header, and rejects progressive or arithmetic-coded streams. Every segment
-- length is checked against the buffer before its bytes are read.

local Source = dofile('src/image/source.lua')

local Meta = {}

Meta.read16 = function(data, at)
  local hi, lo = data:byte(at), data:byte(at + 1)
  if not hi or not lo then
    return nil
  end
  return hi * 256 + lo
end

local huffman = function(counts, symbols)
  local first, index = {}, {}
  local code, k = 0, 1
  for len = 1, 16 do
    first[len], index[len] = code, k
    code = code + counts[len]
    k = k + counts[len]
    code = code * 2
  end
  return { counts = counts, symbols = symbols, first = first, index = index }
end

Meta.parse = function(value)
  local data = Source.of(value)
  if not Source.is(data) or data:byte(1) ~= 0xFF or data:byte(2) ~= 0xD8 then
    return nil, 'not_jpeg'
  end
  local size = data:size()
  local qt, dc, ac = {}, {}, {}
  local frame, scan, restart = nil, nil, 0
  local pos = 3
  while pos < size do
    if data:byte(pos) ~= 0xFF then
      pos = pos + 1
    else
      local m = data:byte(pos + 1) or 0
      if m == 0xFF then
        pos = pos + 1
      elseif m == 0xD8 or m == 0xD9 or (m >= 0xD0 and m <= 0xD7) then
        pos = pos + 2
      else
        local len = Meta.read16(data, pos + 2)
        if not len or len < 2 or pos + 2 + len > size + 1 then
          return nil, 'truncated'
        end
        local at, stop = pos + 4, pos + 2 + len
        if m == 0xDB then
          while at < stop do
            local pq, tq = math.floor(data:byte(at) / 16), data:byte(at) % 16
            if at + 1 + 64 * (pq + 1) > stop then
              return nil, 'bad_quant'
            end
            qt[tq] = { data:byte(at + 1) }
            at = at + 1 + 64 * (pq + 1)
          end
        elseif m == 0xC4 then
          while at < stop do
            if at + 17 > stop then
              return nil, 'bad_huffman'
            end
            local tc, th = math.floor(data:byte(at) / 16), data:byte(at) % 16
            local counts, total = {}, 0
            for i = 1, 16 do
              counts[i] = data:byte(at + i)
              total = total + counts[i]
            end
            if at + 17 + total > stop then
              return nil, 'bad_huffman'
            end
            local symbols = {}
            for i = 1, total do
              symbols[i] = data:byte(at + 16 + i)
            end
            (tc == 0 and dc or ac)[th] = huffman(counts, symbols)
            at = at + 17 + total
          end
        elseif m == 0xC0 or m == 0xC1 or m == 0xC2 then
          local nc = data:byte(at + 5)
          if not nc or nc < 1 or nc > 4 or at + 6 + 3 * nc > stop then
            return nil, 'bad_frame'
          end
          frame = {
            sof = m,
            w = Meta.read16(data, at + 3),
            h = Meta.read16(data, at + 1),
            comps = {},
          }
          if frame.w < 1 or frame.h < 1 then
            return nil, 'bad_frame'
          end
          for i = 1, nc do
            local hv = data:byte(at + 3 * i + 4)
            if math.floor(hv / 16) > 4 or hv % 16 > 4 then
              return nil, 'bad_frame'
            end
            frame.comps[i] = {
              id = data:byte(at + 3 * i + 3),
              h = math.floor(hv / 16),
              v = hv % 16,
              tq = data:byte(at + 3 * i + 5),
            }
          end
        elseif m == 0xDD then
          restart = Meta.read16(data, at)
          if not restart then
            return nil, 'truncated'
          end
        elseif m == 0xDA then
          scan = { comps = {} }
          local n = data:byte(at)
          if not n or n < 1 or at + 2 * n + 4 > stop then
            return nil, 'bad_scan'
          end
          for i = 1, n do
            scan.comps[i] = {
              id = data:byte(at + 2 * i - 1),
              td = math.floor(data:byte(at + 2 * i) / 16),
              ta = data:byte(at + 2 * i) % 16,
            }
          end
          scan.start = at + 2 * n + 4
          pos = size
        end
        if m ~= 0xDA then
          pos = pos + 2 + len
        end
      end
    end
  end
  if not frame or not scan then
    return nil, 'no_frame'
  end
  if frame.sof == 0xC2 then
    return nil, 'progressive'
  end
  return { frame = frame, scan = scan, qt = qt, dc = dc, ac = ac, restart = restart }
end

return Meta
