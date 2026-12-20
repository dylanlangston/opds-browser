local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local NAV = dofile('src/viewmodels/nav.lua')

local T = H.T
local View = {}

local open_settings = function()
  NAV.go('settings')
end

local header_opts, header_label
local function actions_opts()
  local label = T('home.settings')
  if not header_opts or header_label ~= label then
    header_label = label
    header_opts = { actions = { { label = label, action = open_settings } } }
  end
  return header_opts
end

local source_actions = {}
local function source_action(i)
  local fn = source_actions[i]
  if not fn then
    fn = function()
      CATALOG.open_source(i)
    end
    source_actions[i] = fn
  end
  return fn
end

local next_page = function()
  local pages = math.max(1, math.ceil(#S.sources / 8))
  S.home_page = S.home_page % pages + 1
  H.invalidate()
end

View.draw = function(g)
  local f = S.fonts
  for _, hit in ipairs(UI.header(g, f, T('app.title'), actions_opts())) do
    S.hits[#S.hits + 1] = hit
  end
  local y = UI.HEAD + 8
  local per = 8
  local total = #S.sources
  local pages = math.max(1, math.ceil(total / per))
  S.home_page = math.min(math.max(S.home_page or 1, 1), pages)
  local first = (S.home_page - 1) * per + 1
  for i = first, math.min(first + per - 1, total) do
    local src = S.sources[i]
    local edge = S.rtl and (S.w - UI.M) or UI.M
    local band = (i - first) % 2 == 1
    if band then
      UI.shade(g, 0, y, S.w, 64, 4)
    end
    UI.text(g, f.medium, edge, y + 6, UI.short(f.medium, src.name, S.w - 2 * UI.M), S.rtl, band)
    UI.text(g, f.small, edge, y + 34, UI.short(f.small, src.url, S.w - 2 * UI.M), S.rtl, band)
    g:line(UI.M, y + 64, S.w - UI.M, y + 64)
    S.hits[#S.hits + 1] = {
      x = 0,
      y = y,
      w = S.w,
      h = 64,
      action = source_action(i),
    }
    y = y + 66
  end
  local pager = UI.pager(g, f, y + 4, S.home_page, pages)
  if pager then
    pager.action = next_page
    S.hits[#S.hits + 1] = pager
  end
end

return View
