-- Entry point: loads settings, owns the screen state, dispatches draw and input.
local S = dofile('src/viewmodels/state.lua')
local Async = dofile('src/async.lua')
local H = dofile('src/viewmodels/host.lua')
local STORE = dofile('src/store.lua')
local I18N = dofile('src/i18n.lua')
local THEME = dofile('src/theme.lua')
local MODELS = dofile('src/models.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local SEARCH = dofile('src/viewmodels/search.lua')
local UI = dofile('src/ui.lua')
local HOME = dofile('src/views/home.lua')
local FEED = dofile('src/views/feed.lua')
local BOOK = dofile('src/views/book.lua')
local SEARCH_VIEW = dofile('src/views/search.lua')
local SETTINGS = dofile('src/views/settings.lua')
local SOURCE = dofile('src/views/source.lua')
local DIAG = dofile('src/views/diag.lua')
local LOG = dofile('src/log.lua')
local GUARD = dofile('src/guard.lua')
local ALERT = dofile('src/ui/alert.lua')
local STATUS = dofile('src/views/status.lua')
local COVERCACHE = dofile('src/viewmodels/covercache.lua')
local COVERS = dofile('src/viewmodels/covers.lua')
local COVERFULL = dofile('src/viewmodels/coverfull.lua')
local BOOKSUMMARY = dofile('src/viewmodels/booksummary.lua')
local BOOKLINKS = dofile('src/viewmodels/booklinks.lua')
local BOOKCOVER = dofile('src/views/bookcover.lua')
local DOWNLOAD = dofile('src/viewmodels/download.lua')
local MARQUEE = dofile('src/viewmodels/marquee.lua')

local VIEWS = {
  home = HOME,
  book = BOOK,
  settings = SETTINGS,
  source = SOURCE,
  search = SEARCH_VIEW,
  feed = FEED,
  diag = DIAG,
}

function on_load(ctx)
  S.ctx = ctx
  Async.bind(ctx)
  LOG.init(ctx)
  COVERCACHE.sweep()
  local data = STORE.load(ctx)
  S.settings = MODELS.settings(data)
  S.sources = {}
  for _, item in ipairs(data.sources) do
    S.sources[#S.sources + 1] = MODELS.source(item)
  end
  S.t = I18N.new({ setting = S.settings.lang, locale = I18N.locale_of(ctx) })
  local locale = S.settings.lang ~= 'auto' and S.settings.lang or I18N.locale_of(ctx)
  S.rtl = I18N.rtl_of(locale)
  LOG.set_level(S.settings.log)
  if LOG.enabled('verbose') then
    local keys = {}
    pcall(function()
      for k in pairs(ctx.state or {}) do
        keys[#keys + 1] = tostring(k)
      end
    end)
    table.sort(keys)
    LOG.verbose(
      'state',
      'ctx.state='
        .. type(ctx.state)
        .. ' keys='
        .. table.concat(keys, ',')
        .. ' save_state='
        .. type(ctx.save_state)
    )
  end
  S.stack = {}
  S.screen = 'home'
  LOG.info('app', 'started with ' .. #S.sources .. ' source(s)')
  H.collect()
end

local draw = function(ctx, g)
  S.ctx, S.g, S.fonts = ctx, g, ctx.fonts
  for i = #S.hits, 1, -1 do
    S.hits[i] = nil
  end
  local w, h = g:size()
  local occ = (ctx.screen and ctx.screen.occlusion) or {}
  local inset = {
    left = occ.left or 0,
    top = occ.top or 0,
    right = occ.right or 0,
    bottom = occ.bottom or 0,
  }
  S.inset = inset
  S.w = w - inset.left - inset.right
  S.h = h - inset.top - inset.bottom
  local system_dark = THEME.detect(ctx) == 'dark'
  local want_dark = THEME.resolve(ctx, S.settings.theme) == 'dark'
  local invert = want_dark ~= system_dark
  S.dark = want_dark
  if invert then
    g:rect(0, 0, w, h, { fill = true, color = 15 })
  else
    g:clear(0)
  end
  local canvas = UI.canvas(g, invert, inset, system_dark)
  local view = VIEWS[S.screen] or FEED
  view.draw(canvas)
  ALERT.draw(canvas)
  STATUS.draw(canvas)
end

local step = function(delta)
  if S.screen == 'book' then
    if S.cover_full then
      return true
    end
    local before = S.book_scroll or 0
    local max = S.book_max_scroll or 0
    local viewport = S.book_viewport or 400
    local amount = math.max(80, math.floor(viewport * 0.8))
    local target = math.max(0, math.min(max, before + delta * amount))
    if target ~= before then
      S.book_scroll = target
      H.invalidate()
    end
    return true
  elseif S.screen == 'feed' then
    CATALOG.turn(delta)
    return true
  elseif S.screen == 'search' then
    SEARCH.turn(delta)
    return true
  elseif S.screen == 'home' then
    local pages = math.max(1, math.ceil(#S.sources / 8))
    local current = math.max(1, math.min(pages, S.home_page or 1))
    local target = current + delta
    if pages > 1 and target >= 1 and target <= pages then
      S.home_page = target
      H.invalidate()
    end
    return true
  elseif S.screen == 'settings' then
    local pages = math.max(1, math.ceil(#S.sources / 4))
    local current = math.max(1, math.min(pages, S.src_page or 1))
    local target = current + delta
    if pages > 1 and target >= 1 and target <= pages then
      S.src_page = target
      H.invalidate()
    end
    return true
  end
  return true
end

local input = function(ctx, ev)
  if not ev then
    return
  end
  if ev.type == 'key' then
    if ev.key == 'back' then
      if ev.phase == 'up' then
        if S.alert then
          ALERT.cancel()
          return true
        end
        return CATALOG.back()
      end
      return true
    end
    local delta = nil
    if ev.key == 'up' or ev.key == 'left' then
      delta = -1
    elseif ev.key == 'down' or ev.key == 'right' then
      delta = 1
    else
      return
    end
    local pressed = ev.phase == 'up' or (ev.phase == nil and (ev.state == nil or ev.state == 'down'))
    if not pressed then
      return true
    end
    if S.alert then
      return true
    end
    return step(delta)
  end
  if ev.type ~= 'pointer' then
    return
  end
  local x = (ev.x or 0) - (S.inset and S.inset.left or 0)
  local y = (ev.y or 0) - (S.inset and S.inset.top or 0)
  if S.alert then
    if ev.phase == 'up' then
      ALERT.tap(x, y)
    end
    return
  end
  if ev.phase == 'down' then
    S.press = { x = x, y = y, last_x = x, last_y = y }
    return
  end
  if ev.phase == 'cancel' then
    S.press = nil
    return
  end
  if ev.phase == 'move' then
    local press = S.press
    if press and S.cover_full and (S.cover_zoom or 1) > 1 then
      local region = UI.hit(S.hits, press.x, press.y, 'pan')
      if region and region.pan then
        local dx, dy = x - (press.last_x or press.x), y - (press.last_y or press.y)
        if dx ~= 0 or dy ~= 0 then
          press.panned = true
          press.last_x, press.last_y = x, y
          region.pan(dx, dy)
        end
      end
    end
    return
  end
  if ev.phase ~= 'up' then
    return
  end
  local press = S.press
  S.press = nil
  local dy = press and (y - press.y) or 0
  local dx = press and (x - press.x) or 0
  if press and press.panned then
    return
  end
  if press and math.abs(dy) >= 36 and math.abs(dy) > math.abs(dx) then
    local dragged = UI.hit(S.hits, press.x, press.y, 'scroll')
    if dragged and dragged.scroll then
      dragged.scroll(-dy)
      return
    end
  end
  if press and S.cover_full and (S.cover_zoom or 1) > 1 and (math.abs(dx) >= 36 or math.abs(dy) >= 36) then
    local panned = UI.hit(S.hits, press.x, press.y, 'pan')
    if panned and panned.pan then
      panned.pan(dx, dy)
      return
    end
  end
  if S.ticker then
    S.ticker = nil
    H.invalidate()
    return
  end
  local region = UI.hit(S.hits, x, y)
  if not region then
    return
  end
  if ev.gesture == 'long' and region.long then
    region.long()
  elseif region.action then
    region.action(x, y)
  end
end

function on_draw(ctx, g)
  GUARD.run(draw, ctx, g)
end

function on_input(ctx, ev)
  return GUARD.run(input, ctx, ev)
end

function on_leave()
  LOG.info('app', 'leaving')
  CATALOG.cancel()
  BOOKSUMMARY.cancel()
  BOOKLINKS.cancel()
  DOWNLOAD.cancel()
  COVERFULL.release()
  COVERS.clear()
  BOOKCOVER.release()
  MARQUEE.stop()
  S.anim = nil
  S.busy = false
  S.pulse_on = false
  S.cover_full = nil
  S.cover_zoom, S.cover_cx, S.cover_cy = 1, nil, nil
  Async.cancel_all()
  COVERCACHE.flush()
  LOG.flush()
end
