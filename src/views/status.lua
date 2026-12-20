local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')

local View = {}

View.draw = function(g)
  if not S.toast or S.toast == '' then
    return
  end
  local f = S.fonts
  local pad = 12
  local lines = UI.wrap(f.small, S.toast, S.w - 4 * UI.M)
  local line_h = f.small.line_height
  local text_w = 0
  for _, line in ipairs(lines) do
    text_w = math.max(text_w, UI.width(f.small, line))
  end
  local pw, ph = text_w + 2 * pad, #lines * line_h + 2 * pad
  local x = math.floor((S.w - pw) / 2)
  local y = UI.HEAD + 10
  if S.anim and S.anim.kind == 'note' then
    y = y - math.floor((ph + UI.HEAD + 10) * (1 - S.anim.frame / S.anim.steps))
  end
  g:rect(x, y, pw, ph, { radius = 8, fill = true, color = 0 })
  g:rect(x, y, pw, ph, { radius = 8, line_width = 3 })
  for i, line in ipairs(lines) do
    local tx = S.rtl and (x + pw - pad - UI.width(f.small, line)) or (x + pad)
    g:text(tx, y + pad + (i - 1) * line_h, line, { font = f.small })
  end
  table.insert(S.hits, 1, { x = x, y = y, w = pw, h = ph, action = H.dismiss })
end

return View
