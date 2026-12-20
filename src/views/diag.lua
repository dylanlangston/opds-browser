local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local PREFS = dofile('src/viewmodels/preferences.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local LOG = dofile('src/log.lua')

local T = H.T
local View = {}
local header_opts = { back = CATALOG.back }

local row = function(g, f, y, label, value, action)
  local edge = S.rtl and (S.w - UI.M) or UI.M
  UI.text(g, f.small, edge, y + 8, label, S.rtl)
  UI.text(g, f.medium, edge, y + 30, value, S.rtl)
  g:line(UI.M, y + 64, S.w - UI.M, y + 64)
  S.hits[#S.hits + 1] = { x = 0, y = y, w = S.w, h = 64, action = action }
end

View.draw = function(g)
  local f = S.fonts
  for _, hit in ipairs(UI.header(g, f, T('diag.title'), header_opts)) do
    S.hits[#S.hits + 1] = hit
  end
  local y = UI.HEAD + 8
  row(g, f, y, T('diag.level'), LOG.level():upper(), PREFS.cycle_log)
  y = y + 66
  row(g, f, y, T('diag.export'), tostring(#LOG.lines()), PREFS.export_logs)
  y = y + 66
  row(g, f, y, T('diag.clear'), '', PREFS.clear_logs)
  y = y + 66
  row(g, f, y, T('settings.cache'), tostring(S.cache_count or 0), PREFS.clear_cache)
end

return View
