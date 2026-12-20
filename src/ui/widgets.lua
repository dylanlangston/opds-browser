local S = dofile('src/viewmodels/state.lua')
local Text = dofile('src/ui/text.lua')
local Placeholder = dofile('src/ui/placeholder.lua')

local Widgets = {}

Widgets.M = 14
Widgets.HEAD = 58
Widgets.TOP = 10
Widgets.LINE = 2

local OPTS = setmetatable({}, { __mode = 'k' })
local BG = { radius = 3, fill = true, color = 0 }
local SHADES = {}
local FILLS, LINES = {}, {}
local IMAGE_BG = { fill = true, color = 0 }
local IMAGE_OPTS = { w = 38, h = 52 }
local SEARCH_LINE = { radius = 22, line_width = Widgets.LINE }

Widgets.opt = function(font)
  local o = OPTS[font]
  if not o then
    o = { font = font }
    OPTS[font] = o
  end
  return o
end

Widgets.hit = function(hits, x, y, field)
  for _, r in ipairs(hits) do
    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h and (not field or r[field]) then
      return r
    end
  end
end

Widgets.shade = function(g, x, y, w, h, density)
  if S.ctx and S.ctx.capabilities and S.ctx.capabilities.pattern and g.pattern then
    local opts = SHADES[density]
    if not opts then
      opts = { density = density }
      SHADES[density] = opts
    end
    g:pattern(x, y, w, h, opts)
    return true
  end
  return false
end

Widgets.text = function(g, font, x, y, s, right, background)
  local width = Text.width(font, s)
  if right then
    x = x - width
  end
  if background then
    g:rect(x - 3, y - 2, width + 6, font.line_height + 4, BG)
  end
  g:text(x, y, s, Widgets.opt(font))
end

local function fill_opts(radius)
  local o = FILLS[radius]
  if not o then
    o = { radius = radius, fill = true, color = 0 }
    FILLS[radius] = o
  end
  return o
end

local function line_opts(radius, width)
  local by_radius = LINES[radius]
  if not by_radius then
    by_radius = {}
    LINES[radius] = by_radius
  end
  local o = by_radius[width]
  if not o then
    o = { radius = radius, line_width = width }
    by_radius[width] = o
  end
  return o
end

Widgets.button = function(g, fonts, x, y, w, h, label, opts)
  opts = opts or {}
  local radius = opts.radius or 8
  g:rect(x, y, w, h, fill_opts(radius))
  g:rect(x, y, w, h, line_opts(radius, opts.line_width or Widgets.LINE))
  local f = opts.font or fonts.medium
  local tw = Text.width(f, label)
  g:text(x + math.floor((w - tw) / 2), y + math.floor((h - f.line_height) / 2) + 1, label, Widgets.opt(f))
end

Widgets.searchbar = function(g, fonts, y, query, placeholder)
  local w = g:size()
  g:rect(Widgets.M, y, w - 2 * Widgets.M, 44, SEARCH_LINE)
  local rtl = S.rtl == true
  local label = query ~= '' and query or placeholder
  Widgets.text(
    g,
    fonts.small,
    rtl and (w - Widgets.M - 16) or (Widgets.M + 16),
    y + math.floor((44 - fonts.small.line_height) / 2) + 1,
    Text.short(fonts.small, label, w - 2 * Widgets.M - 32),
    rtl
  )
  return { x = Widgets.M, y = y, w = w - 2 * Widgets.M, h = 44 }
end

Widgets.pager = function(g, fonts, y, page, pages)
  if pages <= 1 then
    return nil
  end
  local w = g:size()
  local bw = 96
  local x = math.floor((w - bw) / 2)
  Widgets.button(g, fonts, x, y, bw, 34, page .. '/' .. pages, { font = fonts.small, radius = 17 })
  return { x = x, y = y, w = bw, h = 34 }
end

Widgets.row = function(g, fonts, y, h, item)
  local w = g:size()
  if item.band then
    Widgets.shade(g, 0, y, w, h - 1, 4)
  end
  local rtl = S.rtl == true
  local slot = item.image or item.cover_slot
  if slot then
    local ix = rtl and (w - Widgets.M - 38) or Widgets.M
    local iy = y + math.floor((h - 52) / 2)
    if item.image then
      g:rect(ix, iy, 38, 52, IMAGE_BG)
      g:image(item.image, ix, iy, IMAGE_OPTS)
    else
      local seed = item.seed or ((item.title or '') .. ' ' .. (item.author or ''))
      if S.anim and S.anim.kind == 'cover' and S.anim.frame % 2 == 1 then
        seed = seed .. '~'
      end
      Placeholder.draw(g, fonts, ix, iy, 38, 52, item.title, seed)
    end
  end
  local left, right = Widgets.M, w - Widgets.M
  if slot then
    if rtl then
      right = right - 50
    else
      left = left + 50
    end
  end
  local tag_w = item.tag and Text.width(fonts.small, item.tag) + 10 or 0
  local chevron = item.chevron and 14 or 0
  if rtl then
    left = left + tag_w + chevron
  else
    right = right - tag_w - chevron
  end
  local title = item.scroll and Text.scrolled(fonts.medium, item.title or '', right - left, item.scroll)
    or Text.short(fonts.medium, item.title or '', right - left)
  Widgets.text(g, fonts.medium, rtl and right or left, y + 10, title, rtl, item.band)
  if item.subtitle and item.subtitle ~= '' then
    local sub = Text.short(fonts.small, item.subtitle, right - left)
    Widgets.text(g, fonts.small, rtl and right or left, y + 38, sub, rtl, item.band)
  end
  if item.tag then
    local tx = rtl and Widgets.M or (w - Widgets.M - Text.width(fonts.small, item.tag))
    Widgets.text(g, fonts.small, tx, y + 12, item.tag, false, item.band)
  elseif item.chevron then
    local cx = rtl and Widgets.M or (w - Widgets.M - 8)
    g:text(
      cx,
      y + math.floor((h - fonts.large.line_height) / 2),
      rtl and '‹' or '›',
      Widgets.opt(fonts.large)
    )
  end
  g:line(Widgets.M, y + h - 1, w - Widgets.M, y + h - 1)
end

return Widgets
