local S = dofile('src/viewmodels/state.lua')
local Widgets = dofile('src/ui/widgets.lua')
local Text = dofile('src/ui/text.lua')

local Feedback = {}

Feedback.progress = function(g, x, y, w, ratio)
  g:rect(x, y, w, 6, { radius = 3, fill = true, color = 0 })
  g:rect(x, y, w, 6, { radius = 3 })
  local filled = math.floor(math.max(0, math.min(1, ratio or 0)) * w)
  if filled > 6 then
    if S.rtl then
      x = x + w - filled
    end
    g:rect(x, y, filled, 6, { radius = 3, fill = true })
  end
end

Feedback.dots = function(g, x, y, active, count)
  for i = 0, (count or 3) - 1 do
    g:circle(x + i * 14, y, 3, i == active and { fill = true } or {})
  end
end

Feedback.empty = function(g, fonts, msg)
  local w, h = g:size()
  for i, line in ipairs(Text.wrap(fonts.medium, msg, w - 2 * Widgets.M)) do
    g:text(
      math.floor((w - Text.width(fonts.medium, line)) / 2),
      math.floor(h / 2) - 20 + (i - 1) * fonts.medium.line_height,
      line,
      Widgets.opt(fonts.medium)
    )
  end
end

return Feedback
