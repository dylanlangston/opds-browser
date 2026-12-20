local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local SEARCH = dofile('src/viewmodels/search.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local ROW = dofile('src/views/row.lua')

local T = H.T
local View = {}
local header_opts = { back = CATALOG.back }

local prev_page = function()
  if S.results.page_prev then
    SEARCH.page(-1)
  else
    SEARCH.open_results(S.results.prev)
  end
end

local next_page = function()
  if S.results.page_next then
    SEARCH.page(1)
  else
    SEARCH.open_results(S.results.next)
  end
end

local scroll_list = function(delta)
  if delta > 0 and (S.results.page_next or S.results.next) then
    next_page()
  elseif delta < 0 and (S.results.page_prev or S.results.prev) then
    prev_page()
  end
end

View.draw = function(g)
  local f = S.fonts
  for _, hit in ipairs(UI.header(g, f, T('search.title'), header_opts)) do
    S.hits[#S.hits + 1] = hit
  end
  local top = UI.HEAD + 8
  local bar = UI.searchbar(g, f, top, S.query, T('search.placeholder'))
  bar.action = SEARCH.edit
  S.hits[#S.hits + 1] = bar
  g:line(UI.M, bar.y + bar.h + 4, S.w - UI.M, bar.y + bar.h + 4)
  top = top + bar.h + 8

  if S.err then
    UI.empty(g, f, H.error_text(S.err))
    return
  end
  if S.busy and not S.results then
    UI.empty(g, f, T('nav.loading'))
    return
  end
  if not S.results then
    UI.empty(g, f, T('search.title'))
    return
  end

  local band = 60
  local foot = S.h - band
  local button = foot + 8
  local prev = S.results.page_prev or S.results.prev
  local forward = S.results.page_next or S.results.next
  if prev or forward then
    UI.shade(g, 0, foot + 1, S.w, band - 1, 5)
    g:line(0, foot, S.w, foot)
  end
  if prev then
    UI.button(g, f, UI.M, button, 96, 44, T('nav.prev'), { font = f.small, radius = 22 })
    S.hits[#S.hits + 1] = {
      x = UI.M,
      y = button,
      w = 96,
      h = 44,
      action = prev_page,
    }
  end
  if forward then
    local bx = S.w - UI.M - 96
    UI.button(g, f, bx, button, 96, 44, T('nav.next'), { font = f.small, radius = 22 })
    S.hits[#S.hits + 1] = {
      x = bx,
      y = button,
      w = 96,
      h = 44,
      action = next_page,
    }
  end
  if S.busy then
    local label = T('nav.loading')
    UI.text(g, f.small, math.floor((S.w - UI.width(f.small, label)) / 2), foot + 10, label, false, true)
  end

  local shown = 0
  local list_top = top
  local details = ROW.details(S.results.entries)
  for i, e in ipairs(S.results.entries) do
    if top + 76 > foot - 4 then
      break
    end
    local scroll = S.ticker and S.ticker.key == (e.id or e.title) and S.ticker.offset or nil
    S.hits[#S.hits + 1] = ROW.draw(g, f, top, e, scroll, details[e], i % 2 == 0)
    top = top + 76
    shown = shown + 1
  end
  if shown == 0 then
    UI.empty(g, f, T('search.empty'))
  end
  if prev or forward then
    S.hits[#S.hits + 1] = {
      x = 0,
      y = list_top,
      w = S.w,
      h = foot - list_top,
      scroll = scroll_list,
    }
  end
end

return View
