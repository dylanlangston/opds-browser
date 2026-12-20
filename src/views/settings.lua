local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local PREFS = dofile('src/viewmodels/preferences.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local NAV = dofile('src/viewmodels/nav.lua')
local THEME = dofile('src/theme.lua')
local I18N = dofile('src/i18n.lua')

local T = H.T
local View = {}
local header_opts = { back = CATALOG.back }

local source_actions = {}
local function source_action(i)
  local fn = source_actions[i]
  if not fn then
    fn = function()
      PREFS.open_source(i)
    end
    source_actions[i] = fn
  end
  return fn
end

local edit_folder = function()
  PREFS.edit('folder', T('settings.folder'))
end

local open_diag = function()
  S.cache_count = PREFS.cache_count()
  NAV.go('diag')
end

local next_page = function()
  local pages = math.max(1, math.ceil(#S.sources / 4))
  S.src_page = S.src_page % pages + 1
  H.invalidate()
end

local language_label = function()
  for _, entry in ipairs(I18N.languages) do
    if entry[1] == S.settings.lang then
      return entry[2]
    end
  end
  return S.settings.lang
end

local field = function(g, f, y, label, value, action)
  local edge = S.rtl and (S.w - UI.M) or UI.M
  UI.text(g, f.small, edge, y + 8, label, S.rtl)
  UI.text(g, f.medium, edge, y + 30, UI.short(f.medium, value, S.w - 2 * UI.M), S.rtl)
  g:line(UI.M, y + 64, S.w - UI.M, y + 64)
  S.hits[#S.hits + 1] = { x = 0, y = y, w = S.w, h = 64, action = action }
end

local source_row = function(g, f, y, i, src)
  local right = S.w - UI.M - 70
  local edge = S.rtl and (S.w - UI.M) or UI.M
  UI.text(g, f.medium, edge, y + 6, UI.short(f.medium, src.name, right - UI.M), S.rtl)
  UI.text(g, f.small, edge, y + 34, UI.short(f.small, src.url, right - UI.M), S.rtl)
  local bw = UI.width(f.small, T('settings.edit')) + 20
  local bx = S.rtl and UI.M or (S.w - UI.M - bw)
  UI.button(g, f, bx, y + 12, bw, 34, T('settings.edit'), { font = f.small, radius = 17 })
  S.hits[#S.hits + 1] = {
    x = 0,
    y = y,
    w = S.w,
    h = 64,
    action = source_action(i),
  }
  g:line(UI.M, y + 64, S.w - UI.M, y + 64)
end

View.draw = function(g)
  local f = S.fonts
  for _, hit in ipairs(UI.header(g, f, T('settings.title'), header_opts)) do
    S.hits[#S.hits + 1] = hit
  end
  local y = UI.HEAD + 8
  UI.text(g, f.small, S.rtl and (S.w - UI.M) or UI.M, y, T('settings.sources'), S.rtl)
  y = y + 22
  local per = 4
  local total = #S.sources
  local pages = math.max(1, math.ceil(total / per))
  S.src_page = math.min(math.max(S.src_page or 1, 1), pages)
  local first = (S.src_page - 1) * per + 1
  for i = first, math.min(first + per - 1, total) do
    source_row(g, f, y, i, S.sources[i])
    y = y + 66
  end
  local pager = UI.pager(g, f, y, S.src_page, pages)
  if pager then
    pager.action = next_page
    S.hits[#S.hits + 1] = pager
    y = y + 42
  end
  y = y + 10
  if #S.sources < PREFS.MAX_SOURCES then
    UI.button(g, f, UI.M, y, S.w - 2 * UI.M, 40, T('settings.add_source'), { font = f.small, radius = 20 })
    S.hits[#S.hits + 1] = { x = UI.M, y = y, w = S.w - 2 * UI.M, h = 40, action = PREFS.add_source }
  end
  y = y + 54
  field(g, f, y, T('settings.folder'), S.settings.folder, edit_folder)
  y = y + 66
  field(g, f, y, T('settings.theme'), THEME.label(S.settings.theme), PREFS.cycle_theme)
  y = y + 66
  field(g, f, y, T('settings.language'), language_label(), PREFS.cycle_language)
  y = y + 66
  field(g, f, y, T('settings.diagnostics'), S.rtl and '‹' or '›', open_diag)
end

return View
