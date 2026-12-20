local S = dofile('src/viewmodels/state.lua')
local Text = dofile('src/ui/text.lua')
local Widgets = dofile('src/ui/widgets.lua')

local Header = {}

local FILL = { radius = 20, fill = true, color = 0 }
local LINE = { radius = 20, line_width = Widgets.LINE }
local CHEVRON = { line_width = 3 }

Header.icon = function(g, x, y, rtl)
  if rtl then
    g:line(x + 15, y + 10, x + 26, y + 20, CHEVRON)
    g:line(x + 26, y + 20, x + 15, y + 30, CHEVRON)
  else
    g:line(x + 25, y + 10, x + 14, y + 20, CHEVRON)
    g:line(x + 14, y + 20, x + 25, y + 30, CHEVRON)
  end
end

Header.button = function(g, x, y, rtl)
  g:rect(x, y, 40, 40, FILL)
  Header.icon(g, x, y, rtl)
end

Header.draw = function(g, fonts, title, opts)
  local w = g:size()
  local hits = {}
  local rtl = S.rtl == true
  local top = Widgets.TOP
  Widgets.shade(g, 0, 0, w, Widgets.HEAD - 2, 8)
  local from_left, from_right = Widgets.M, w - Widgets.M
  local back = opts and opts.back
  if back then
    local x = rtl and (from_right - 40) or from_left
    Header.icon(g, x, top, rtl)
    hits[#hits + 1] = { x = x, y = top, w = 40, h = 40, action = back }
    if rtl then
      from_right = x - 10
    else
      from_left = x + 50
    end
  end
  local actions = opts and opts.actions
  if actions then
    for i = #actions, 1, -1 do
      local b = actions[i]
      local bw = Text.width(fonts.small, b.label) + 24
      local x = rtl and from_left or (from_right - bw)
      g:rect(x, top, bw, 40, FILL)
      g:rect(x, top, bw, 40, LINE)
      g:text(
        x + 12,
        top + math.floor((40 - fonts.small.line_height) / 2) + 1,
        b.label,
        Widgets.opt(fonts.small)
      )
      hits[#hits + 1] = { x = x, y = top, w = bw, h = 40, action = b.action }
      if rtl then
        from_left = x + bw + 8
      else
        from_right = x - 8
      end
    end
  end
  local label = Text.short(fonts.medium, title, from_right - from_left - 6)
  local tx = rtl and (from_right - Text.width(fonts.medium, label)) or from_left
  Widgets.text(
    g,
    fonts.medium,
    tx,
    top + math.floor((40 - fonts.medium.line_height) / 2) + 1,
    label,
    false,
    true
  )
  g:line(0, Widgets.HEAD - 1, w, Widgets.HEAD - 1)
  g:line(0, Widgets.HEAD - 2, w, Widgets.HEAD - 2)
  return hits
end

return Header
