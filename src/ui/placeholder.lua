local Placeholder = {}

Placeholder.hash = function(text)
  local h = 7
  for i = 1, #text do
    h = (h * 31 + text:byte(i)) % 1000003
  end
  return h
end

Placeholder.initials = function(title)
  local out = ''
  for word in tostring(title or ''):gmatch('%S+') do
    if out == '' or #out < 2 then
      out = out .. (word:match(utf8.charpattern) or '?'):upper()
    end
    if #out == 2 then
      break
    end
  end
  return out ~= '' and out or '?'
end

local random = function(key)
  local state = key
  return function(n)
    state = (state * 1103515245 + 12345) % 2147483648
    return math.floor(state / 65536) % n
  end
end

local tiles = function(g, rnd, x, y, w, h)
  local n = w > 80 and 7 or (w > 60 and 5 or 4)
  local cell = math.min(math.floor(w / n), math.floor(h / n))
  if cell < 3 then
    return
  end
  local ox = x + math.floor((w - cell * n) / 2)
  local oy = y + math.floor((h - cell * n) / 2)
  local half = math.ceil(n / 2)
  local shaded = 0
  for col = 1, half do
    for row = 1, n do
      local state = rnd(3)
      if state > 0 then
        shaded = shaded + (state == 1 and 1 or 0)
        for _, c in ipairs({ col, n - col + 1 }) do
          local px, py = ox + (c - 1) * cell, oy + (row - 1) * cell
          if state == 2 then
            g:rect(px, py, cell - 1, cell - 1, { fill = true, color = 15 })
          else
            g:pattern(px, py, cell - 1, cell - 1, { density = 6 + rnd(12) })
          end
        end
      end
    end
  end
  if shaded == 0 and g.pattern then
    g:pattern(ox, oy, cell - 1, cell - 1, { density = 16 })
  end
end

Placeholder.draw = function(g, fonts, x, y, w, h, title, seed)
  local key = Placeholder.hash(seed or title or '')
  local rnd = random(key)
  local art = math.floor(h * 0.72)
  g:rect(x, y, w, h, { radius = 3, fill = true, color = 0 })
  g:rect(x, y, w, h, { radius = 3 })
  tiles(g, rnd, x + 2, y + 2, w - 4, art - 3)
  g:line(x, y + art, x + w, y + art)
  local label = Placeholder.initials(title)
  local f = #label > 1 and fonts.small or fonts.medium
  g:text(
    x + math.floor((w - (f:measure(label) or 0)) / 2),
    y + art + math.floor((h - art - f.line_height) / 2),
    label,
    { font = f }
  )
end

return Placeholder
