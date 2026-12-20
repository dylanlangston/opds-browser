local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local SEARCH = dofile('src/viewmodels/search.lua')
local PULSE = dofile('src/viewmodels/pulse.lua')
local NAV = dofile('src/viewmodels/nav.lua')
local ROW = dofile('src/views/row.lua')

local T = H.T
local View = {}

local add_hits = function(hits)
  for _, h in ipairs(hits or {}) do
    S.hits[#S.hits + 1] = h
  end
end

View.draw = function(g)
  local f = S.fonts
  add_hits(UI.header(g, f, S.feed_title or T('app.title'), {
    actions = {
      {
        label = T('home.settings'),
        action = function()
          NAV.go('settings')
        end,
      },
    },
  }))
  local top = UI.HEAD + 8
  local bar = UI.searchbar(g, f, top, S.query, T('search.placeholder'))
  S.hits[#S.hits + 1] = { x = bar.x, y = bar.y, w = bar.w, h = bar.h, action = SEARCH.open }
  g:line(UI.M, bar.y + bar.h + 4, S.w - UI.M, bar.y + bar.h + 4)
  top = top + bar.h + 8

  if S.err then
    UI.empty(g, f, H.error_text(S.err))
    local bw = 160
    local bx, by = math.floor((S.w - bw) / 2), math.floor(S.h / 2) + 24
    UI.button(g, f, bx, by, bw, 44, T('nav.retry'))
    S.hits[#S.hits + 1] = {
      x = bx,
      y = by,
      w = bw,
      h = 44,
      action = function()
        CATALOG.open(S.feed_try or S.feed_url or H.source().url)
      end,
    }
    return
  end
  if S.busy then
    UI.empty(g, f, T('nav.loading'))
    UI.dots(g, math.floor(S.w / 2) - 14, math.floor(S.h / 2) + 30, S.pulse or 0)
    PULSE.start()
    return
  end

  local band = 60
  local foot = S.h - band
  local button = foot + 8
  local prev = S.feed and (S.feed.page_prev or S.feed.prev)
  local forward = S.feed and (S.feed.page_next or S.feed.next)
  if prev or forward or (S.feed and S.feed.pages and #S.feed.pages > 1) then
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
      action = function()
        if S.feed.page_prev then
          CATALOG.page(-1)
        else
          CATALOG.open(S.feed.prev)
        end
      end,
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
      action = function()
        if S.feed.page_next then
          CATALOG.page(1)
        else
          CATALOG.open(S.feed.next)
        end
      end,
    }
  end
  if S.feed and S.feed.pages and #S.feed.pages > 1 then
    local page = S.feed.page or 1
    local shown = page
    if S.anim and S.anim.kind == 'page' and S.page_from then
      shown = S.page_from + (page - S.page_from) * math.min((S.anim.frame + 1) / S.anim.steps, 1)
    end
    local label = tostring(page) .. '/' .. tostring(#S.feed.pages)
    UI.text(g, f.small, math.floor((S.w - UI.width(f.small, label)) / 2), button + 2, label, false, true)
    UI.progress(g, math.floor((S.w - 140) / 2), button + 30, 140, shown / #S.feed.pages)
  end

  local list_top = top
  local entries = S.feed and S.feed.entries or {}
  local details = ROW.details(entries)
  for i, e in ipairs(entries) do
    if top + 76 > foot - 4 then
      break
    end
    local scroll = S.ticker and S.ticker.key == (e.id or e.title) and S.ticker.offset or nil
    S.hits[#S.hits + 1] = ROW.draw(g, f, top, e, scroll, details[e], i % 2 == 0)
    top = top + 76
  end
  if prev or forward or (S.feed and S.feed.pages and #S.feed.pages > 1) then
    S.hits[#S.hits + 1] = {
      x = 0,
      y = list_top,
      w = S.w,
      h = foot - list_top,
      scroll = function(delta)
        if delta > 0 then
          if S.feed.page_next then
            CATALOG.page(1)
          elseif S.feed.next then
            CATALOG.open(S.feed.next)
          end
        elseif delta < 0 then
          if S.feed.page_prev then
            CATALOG.page(-1)
          elseif S.feed.prev then
            CATALOG.open(S.feed.prev)
          end
        end
      end,
    }
  end
end

return View
