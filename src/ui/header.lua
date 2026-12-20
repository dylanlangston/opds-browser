local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local Text = dofile('src/ui/text.lua')
local Widgets = dofile('src/ui/widgets.lua')

local Header = {}

local FILL = { radius = 20, fill = true, color = 0 }
local LINE = { radius = 20, line_width = Widgets.LINE }

Header.draw = function(g, fonts, title, opts)
  local w = g:size()
  local hits = {}
  local rtl = S.rtl == true
  local top = Widgets.TOP
  Widgets.shade(g, 0, 0, w, Widgets.HEAD - 2, 8)
  local from_left, from_right = Widgets.M, w - Widgets.M
  local back = opts and opts.back
  if back then
    local label = opts.back_label or H.T('nav.back')
    local bw = Text.width(fonts.small, label) + 24
    local x = rtl and (from_right - bw) or from_left
    g:rect(x, top, bw, 40, FILL)
    g:rect(x, top, bw, 40, LINE)
    g:text(x + 12, top + math.floor((40 - fonts.small.line_height) / 2) + 1, label, Widgets.opt(fonts.small))
    hits[#hits + 1] = { x = x, y = top, w = bw, h = 40, action = back }
    if rtl then
      from_right = x - 10
    else
      from_left = x + bw + 10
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
