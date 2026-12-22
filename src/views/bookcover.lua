local S = dofile('src/viewmodels/state.lua')
local FRAME = dofile('src/views/bookframe.lua')
local Placeholder = dofile('src/ui/placeholder.lua')
local LOG = dofile('src/log.lua')
local Text = dofile('src/ui/text.lua')

local Bookcover = {}

local pack = function(hex, host)
  hex = hex:gsub('%s+', '')
  local api = type(host) == 'table' and host.hex
  if type(api) == 'table' and type(api.decode) == 'function' then
    local ok, decoded = pcall(api.decode, api, hex)
    if ok and type(decoded) == 'string' and #decoded * 2 == #hex then
      return decoded
    end
  end
  local out = hex:gsub('%x%x', function(pair)
    return string.char(tonumber(pair, 16))
  end)
  return out
end
Bookcover.pack = pack

local image, image_key
local failed = {}
local fonts

Bookcover.release = function()
  if image and image.release then
    pcall(function()
      image:release()
    end)
  end
  image = nil
  image_key = nil
  failed = {}
  fonts = nil
end

local frame = function(rtl, dark)
  local key = (rtl and 'r' or 'l') .. (dark and 'd' or 'l')
  if image and image_key == key then
    return image
  end
  if failed[key] then
    return nil
  end
  if image then
    pcall(function()
      image:release()
    end)
    image = nil
  end
  if not (S.ctx and S.ctx.image) then
    return nil
  end
  local hex
  if dark then
    hex = rtl and FRAME.DARK_RTL or FRAME.DARK_LTR
  else
    hex = rtl and FRAME.RTL or FRAME.LTR
  end
  local ok, decoded = pcall(function()
    return S.ctx.image:decode(pack(hex, S.ctx))
  end)
  image, image_key = ok and decoded or nil, key
  if not image then
    failed[key] = true
    LOG.warn('bookcover', 'frame image unavailable: ' .. tostring(ok and 'nil' or decoded))
  end
  return image
end

Bookcover.measure = function(max_w, max_h)
  local scale = math.min(max_w / FRAME.W, max_h / FRAME.H, 1)
  return {
    width = math.max(1, math.floor(FRAME.W * scale)),
    height = math.max(1, math.floor(FRAME.H * scale)),
  }
end

local function window_at(bx, by, width, height, rtl)
  local l, t, r, b = FRAME.WINDOW[1], FRAME.WINDOW[2], FRAME.WINDOW[3], FRAME.WINDOW[4]
  local x0, x1 = math.floor(l * width), math.ceil(r * width)
  if rtl then
    x0, x1 = width - x1, width - x0
  end
  local y0, y1 = math.floor(t * height), math.ceil(b * height)
  return bx + x0, by + y0, x1 - x0, y1 - y0
end

Bookcover.window = function(size, rtl)
  local x, y, w, h = window_at(size.x, size.y, size.width, size.height, rtl)
  return { x = x, y = y, w = w, h = h }
end

local size_font = function(n, fallback)
  local ok, font = pcall(function()
    return S.ctx.fonts:size(n)
  end)
  return ok and font or fallback
end

local SKIP = {
  ['the'] = true,
  ['a'] = true,
  ['an'] = true,
  ['of'] = true,
  ['and'] = true,
  ['in'] = true,
  ['to'] = true,
  ['on'] = true,
  ['for'] = true,
  ['or'] = true,
  ['de'] = true,
  ['la'] = true,
  ['le'] = true,
  ['el'] = true,
  ['los'] = true,
  ['las'] = true,
  ['der'] = true,
  ['die'] = true,
  ['das'] = true,
}

local MAX_INITIALS = 4

local initials = function(title)
  local kept, all = '', ''
  for token in tostring(title or ''):gmatch('%S+') do
    local word = token:gsub("'s$", '')
    local first = (word:match(utf8.charpattern) or '?'):upper()
    if #all < MAX_INITIALS then
      all = all .. first
    end
    if not SKIP[word:lower()] and #kept < MAX_INITIALS then
      kept = kept .. first
    end
  end
  return kept ~= '' and kept or (all ~= '' and all or '?')
end

local vertical = function(g, cx, top, bottom, text, font)
  font = font or fonts.small
  local y = top
  local opts = { font = font, color = 15 }
  local dyn = type(cx) == 'function'
  for ch in text:gmatch(utf8.charpattern) do
    if y + font.line_height > bottom then
      return y
    end
    local w = Text.width(font, ch)
    local x = dyn and cx(y) or cx
    g:text(math.floor(x - w / 2), y, ch, opts)
    y = y + font.line_height - 1
  end
  return y
end

Bookcover.draw = function(g, cover, bx, by, size, title, author, rtl)
  if not fonts then
    local big = size_font(14, S.fonts and S.fonts.medium)
    fonts = {
      big = big,
      medium = big,
      small = size_font(10, S.fonts and S.fonts.small),
    }
  end
  local img = frame(rtl, S.dark)
  local wx, wy, ww, wh = window_at(bx, by, size.width, size.height, rtl)
  g:rect(bx, by, size.width, size.height, { fill = true, color = 0 })
  if img then
    g:image(img, bx, by, { w = size.width, h = size.height })
  end
  if cover then
    g:image(cover, wx, wy, { w = ww, h = wh })
  elseif img then
    Placeholder.draw(g, fonts, wx, wy, ww, wh, title, title)
  else
    g:rect(wx - 2, wy - 2, ww + 4, wh + 4, { radius = 2 })
  end
  local slope = FRAME.SPINE_SLOPE or 0
  local cx = function(y)
    local fy = (y - by) / size.height - 0.5
    local fx = FRAME.SPINE + slope * fy
    if rtl then
      fx = 1 - fx
    end
    return bx + fx * size.width
  end
  local at = vertical(
    g,
    cx,
    by + math.floor(size.height * 0.18),
    by + math.floor(size.height * 0.58),
    initials(title),
    fonts.big
  )
  vertical(
    g,
    cx,
    math.max(at + 8, by + math.floor(size.height * 0.52)),
    by + math.floor(size.height * 0.92),
    author or '',
    fonts.small
  )
  return size.height, { x = wx, y = wy, w = ww, h = wh }
end

return Bookcover
