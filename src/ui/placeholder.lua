local S = dofile('src/viewmodels/state.lua')
local Text = dofile('src/ui/text.lua')

local Placeholder = {}

local OPTS = setmetatable({}, { __mode = 'k' })
local HASHD, HASH_COUNT = {}, 0
local INITD, INIT_COUNT = {}, 0
local LIMIT = 128

local function opt(font)
  local o = OPTS[font]
  if not o then
    o = { font = font }
    OPTS[font] = o
  end
  return o
end

local RECT_BG = { radius = 3, fill = true, color = 0 }
local RECT_OUT = { radius = 3 }
local RECT_INK = { fill = true, color = 15 }

Placeholder.hash = function(text)
  local hit = HASHD[text]
  if hit then
    return hit
  end
  local h = 7
  for i = 1, #text do
    h = (h * 31 + text:byte(i)) % 1000003
  end
  if HASH_COUNT >= LIMIT then
    HASHD, HASH_COUNT = {}, 0
  end
  HASHD[text] = h
  HASH_COUNT = HASH_COUNT + 1
  return h
end

Placeholder.initials = function(title)
  local key = tostring(title or '')
  local hit = INITD[key]
  if hit then
    return hit
  end
  local out = ''
  for word in key:gmatch('%S+') do
    if out == '' or #out < 2 then
      out = out .. (word:match(utf8.charpattern) or '?'):upper()
    end
    if #out == 2 then
      break
    end
  end
  out = out ~= '' and out or '?'
  if INIT_COUNT >= LIMIT then
    INITD, INIT_COUNT = {}, 0
  end
  INITD[key] = out
  INIT_COUNT = INIT_COUNT + 1
  return out
end

local advance = function(state)
  state = (state * 1103515245 + 12345) % 2147483648
  return state, math.floor(state / 65536)
end

local can_pattern = function(g)
  if not (g and g.pattern) then
    return false
  end
  local caps = S.ctx and S.ctx.capabilities
  return not (caps and caps.pattern == false)
end

local tiles = function(g, state, x, y, w, h)
  local n = w > 80 and 7 or (w > 60 and 5 or 4)
  local cell = math.min(math.floor(w / n), math.floor(h / n))
  if cell < 3 then
    return state
  end
  local ox = x + math.floor((w - cell * n) / 2)
  local oy = y + math.floor((h - cell * n) / 2)
  local half = math.ceil(n / 2)
  local shaded = 0
  local r
  for col = 1, half do
    for row = 1, n do
      state, r = advance(state)
      local pick = r % 3
      if pick > 0 then
        shaded = shaded + (pick == 1 and 1 or 0)
        for pass = 1, 2 do
          local c = pass == 1 and col or (n - col + 1)
          local px, py = ox + (c - 1) * cell, oy + (row - 1) * cell
          if pick == 2 or not can_pattern(g) then
            g:rect(px, py, cell - 1, cell - 1, RECT_INK)
          else
            state, r = advance(state)
            g:pattern(px, py, cell - 1, cell - 1, { density = 6 + r % 12 })
          end
        end
      end
    end
  end
  if shaded == 0 then
    if can_pattern(g) then
      g:pattern(ox, oy, cell - 1, cell - 1, { density = 16 })
    else
      g:rect(ox, oy, cell - 1, cell - 1, RECT_INK)
    end
  end
  return state
end

Placeholder.draw = function(g, fonts, x, y, w, h, title, seed)
  local key = Placeholder.hash(seed or title or '')
  local art = math.floor(h * 0.72)
  g:rect(x, y, w, h, RECT_BG)
  g:rect(x, y, w, h, RECT_OUT)
  tiles(g, key, x + 2, y + 2, w - 4, art - 3)
  g:line(x, y + art, x + w, y + art)
  local label = Placeholder.initials(title)
  local f = #label > 1 and fonts.small or fonts.medium
  g:text(
    x + math.floor((w - Text.width(f, label)) / 2),
    y + art + math.floor((h - art - f.line_height) / 2),
    label,
    opt(f)
  )
end

return Placeholder
