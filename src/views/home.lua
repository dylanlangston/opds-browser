local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local NAV = dofile('src/viewmodels/nav.lua')

local T = H.T
local View = {}

View.draw = function(g)
  local f = S.fonts
  for _, hit in
    ipairs(UI.header(g, f, T('app.title'), {
      actions = {
        {
          label = T('home.settings'),
          action = function()
            NAV.go('settings')
          end,
        },
      },
    }))
  do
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
      action = function()
        CATALOG.open_source(i)
      end,
    }
    y = y + 66
  end
  local pager = UI.pager(g, f, y + 4, S.home_page, pages)
  if pager then
    pager.action = function()
      S.home_page = S.home_page % pages + 1
      H.invalidate()
    end
    S.hits[#S.hits + 1] = pager
  end
end

return View
