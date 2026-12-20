local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local PREFS = dofile('src/viewmodels/preferences.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local ALERT = dofile('src/ui/alert.lua')

local T = H.T
local View = {}
local header_opts = { back = CATALOG.back }

View.draw = function(g)
  local f = S.fonts
  local src = S.sources[S.editing]
  local title = src and src.name ~= '' and src.name or T('settings.sources')
  for _, hit in ipairs(UI.header(g, f, title, header_opts)) do
    S.hits[#S.hits + 1] = hit
  end
  if not src then
    return
  end
  local y = UI.HEAD + 8
  for _, row in ipairs({
    { T('settings.name'), 'name' },
    { T('settings.url'), 'url' },
    { T('settings.user'), 'user' },
    { T('settings.pass'), 'pass' },
  }) do
    local value = tostring(src[row[2]] or '')
    if row[2] == 'pass' and value ~= '' then
      value = string.rep('•', math.min(#value, 12))
    end
    local edge = S.rtl and (S.w - UI.M) or UI.M
    UI.text(g, f.small, edge, y + 8, row[1], S.rtl)
    UI.text(g, f.medium, edge, y + 30, UI.short(f.medium, value, S.w - 2 * UI.M), S.rtl)
    g:line(UI.M, y + 64, S.w - UI.M, y + 64)
    S.hits[#S.hits + 1] = {
      x = 0,
      y = y,
      w = S.w,
      h = 64,
      action = function()
        PREFS.edit_source(S.editing, row[2], row[1])
      end,
    }
    y = y + 66
  end
  if #S.sources > 1 then
    UI.button(g, f, UI.M, S.h - 64, S.w - 2 * UI.M, 48, T('settings.delete'))
    S.hits[#S.hits + 1] = {
      x = UI.M,
      y = S.h - 64,
      w = S.w - 2 * UI.M,
      h = 48,
      action = function()
        local label = src.name ~= '' and src.name or src.url
        ALERT.yesno({
          title = T('settings.delete'),
          message = T('settings.delete_confirm', { name = label }),
          on_yes = function()
            PREFS.delete_source(S.editing)
          end,
        })
      end,
    }
  end
end

return View
