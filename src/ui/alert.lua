local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')

local Alert = {}

local labels = function()
  local T = H.T
  return { ok = T('alert.ok'), cancel = T('alert.cancel'), yes = T('alert.yes'), no = T('alert.no') }
end

Alert.show = function(opts)
  S.alert = {
    title = opts.title or '',
    message = opts.message or '',
    buttons = opts.buttons or {},
    hits = {},
  }
  H.invalidate()
end

Alert.notice = function(opts)
  local l = labels()
  Alert.show({
    title = opts.title,
    message = opts.message,
    buttons = { { label = opts.ok or l.ok, action = opts.on_ok } },
  })
end

Alert.confirm = function(opts)
  local l = labels()
  Alert.show({
    title = opts.title,
    message = opts.message,
    buttons = {
      { label = opts.cancel or l.cancel, action = opts.on_cancel, cancel = true },
      { label = opts.ok or l.ok, action = opts.on_ok, primary = true },
    },
  })
end

Alert.yesno = function(opts)
  local l = labels()
  Alert.show({
    title = opts.title,
    message = opts.message,
    buttons = {
      { label = opts.no or l.no, action = opts.on_no, cancel = true },
      { label = opts.yes or l.yes, action = opts.on_yes, primary = true },
    },
  })
end

Alert.prompt = function(opts)
  if not S.ctx or not S.ctx.input then
    return
  end
  S.ctx.input:text({ title = opts.title or '', text = opts.value or '' }, function(_, value)
    if value and opts.on_accept then
      opts.on_accept(value)
    elseif opts.on_cancel then
      opts.on_cancel()
    end
  end)
end

Alert.close = function(button)
  local alert = S.alert
  S.alert = nil
  H.invalidate()
  if alert and button and button.action then
    button.action()
  end
end

Alert.cancel = function()
  local alert = S.alert
  if not alert then
    return
  end
  for _, b in ipairs(alert.buttons) do
    if b.cancel then
      return Alert.close(b)
    end
  end
  Alert.close(nil)
end

Alert.tap = function(x, y)
  local alert = S.alert
  if not alert then
    return
  end
  for _, hit in ipairs(alert.hits) do
    if x >= hit.x and x < hit.x + hit.w and y >= hit.y and y < hit.y + hit.h then
      return Alert.close(hit.button)
    end
  end
end

Alert.draw = function(g)
  local alert = S.alert
  if not alert then
    return
  end
  local f = S.fonts
  UI.shade(g, 0, 0, S.w, S.h, 6)
  local w = S.w - 2 * UI.M
  local lines = UI.wrap(f.small, alert.message, w - 28)
  local h = 96 + #lines * f.small.line_height
  local x = UI.M
  local y = math.floor((S.h - h) / 2)
  g:rect(x, y, w, h, { radius = 10, fill = true, color = 0 })
  g:rect(x, y, w, h, { radius = 10, line_width = 3 })
  local edge = S.rtl and (x + w - 14) or (x + 14)
  UI.text(g, f.medium, edge, y + 14, UI.short(f.medium, alert.title, w - 28), S.rtl)
  local ty = y + 16 + f.medium.line_height
  for _, line in ipairs(lines) do
    UI.text(g, f.small, edge, ty, line, S.rtl)
    ty = ty + f.small.line_height
  end
  local n = math.max(#alert.buttons, 1)
  local gap = 12
  local bw = math.floor((w - 28 - gap * (n - 1)) / n)
  local by = y + h - 54
  alert.hits = {}
  for i, b in ipairs(alert.buttons) do
    local bx = S.rtl and (x + w - 14 - (i - 1) * (bw + gap) - bw) or (x + 14 + (i - 1) * (bw + gap))
    UI.button(g, f, bx, by, bw, 40, b.label, {
      radius = 20,
      font = f.small,
      line_width = b.primary and 3 or 2,
    })
    alert.hits[#alert.hits + 1] = { x = bx, y = by, w = bw, h = 40, button = b }
  end
end

return Alert
