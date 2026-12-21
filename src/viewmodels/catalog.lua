-- Feed navigation: fetch to a file, page through it, keep the back stack.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local OPDS = dofile('src/opds.lua')
local PAGES = dofile('src/opds/pages.lua')
local GUARD = dofile('src/guard.lua')
local DOWNLOAD = dofile('src/viewmodels/download.lua')
local ANIM = dofile('src/viewmodels/anim.lua')
local MODELS = dofile('src/models.lua')
local STORE = dofile('src/store.lua')
local COVERS = dofile('src/viewmodels/covers.lua')
local COVERFULL = dofile('src/viewmodels/coverfull.lua')
local BOOKSUMMARY = dofile('src/viewmodels/booksummary.lua')
local BOOKLINKS = dofile('src/viewmodels/booklinks.lua')
local PULSE = dofile('src/viewmodels/pulse.lua')

local Catalog = {}

local PER_PAGE = 7
Catalog.PER_PAGE = PER_PAGE
local feed_name = function(slot)
  return 'feed' .. tostring(slot or (#S.stack + 1)) .. '.tmp'
end

local drop_feed = function(slot)
  if not S.ctx then
    return
  end
  local name = type(slot) == 'string' and slot or feed_name(slot)
  pcall(S.ctx.files.remove, S.ctx.files, name)
end
local watching = false
local watch = function(method)
  if not S.ctx then
    return
  end
  if method == 'start' then
    watching = true
  elseif not watching then
    return
  elseif method == 'stop' then
    watching = false
  end
  pcall(function()
    local task = S.ctx.longtask or S.ctx.watchdog
    if task and type(task[method]) == 'function' then
      task[method](task)
    end
    if method == 'feed' and S.ctx.budget and type(S.ctx.budget.extend) == 'function' then
      S.ctx.budget:extend()
    end
  end)
end
local cancel = function()
  S.feed_gen = (S.feed_gen or 0) + 1
  if S.feed_job then
    pcall(S.feed_job)
    S.feed_job = nil
  end
  watch('stop')
  S.busy = false
end
Catalog.cancel = cancel
local requeue = function()
  if S.screen == 'feed' and S.feed and S.feed.entries then
    COVERS.queue(S.feed.entries)
  elseif S.screen == 'search' and S.results and S.results.entries then
    COVERS.queue(S.results.entries)
  end
end
Catalog.fetch = function(url, on_done, slot_name)
  cancel()
  local gen = S.feed_gen
  S.busy, S.err = true, nil
  PULSE.start()
  H.invalidate()
  local name = slot_name or feed_name(#S.stack + 1)
  S.feed_job = H.request(url, function(_, err, headers, _, _, final_url)
    if gen ~= S.feed_gen then
      return
    end
    S.feed_job = nil
    S.busy = false
    if err then
      S.err = err
      H.invalidate()
      return
    end
    local base = final_url or url
    if OPDS.kind(headers, S.ctx.files, name) == 'json' then
      local feed, why = OPDS.parse_json_file(S.ctx.files, name, base, S.ctx, headers)
      drop_feed(name)
      if not feed then
        S.err = why or 'bad_feed'
        H.invalidate()
        return
      end
      OPDS.paginate(feed, PER_PAGE)
      if on_done then
        on_done(feed, base)
      end
      H.collect()
      COVERS.queue(feed.entries)
      H.invalidate()
      return
    end
    local job, why = PAGES.start(S.ctx.files, name, base, PER_PAGE)
    if not job then
      drop_feed(name)
      S.err = why or 'bad_feed'
      H.invalidate()
      return
    end
    local now = function()
      local ok, ms = pcall(function()
        return S.ctx.clock:millis()
      end)
      return ok and tonumber(ms) or nil
    end
    local step
    local scans = 0
    step = function()
      if gen ~= S.feed_gen then
        return
      end
      local deadline = now() and now() + 500 or nil
      while true do
        local ok, state = pcall(PAGES.step, job)
        if not ok then
          watch('stop')
          S.busy = false
          drop_feed(name)
          S.err = 'bad_feed'
          H.invalidate()
          return
        end
        scans = scans + 1
        if scans >= 8 then
          scans = 0
          H.collect()
        end
        watch('feed')
        if state ~= 'more' then
          break
        end
        if not (deadline and now() and now() < deadline) then
          S.ctx:after(1, function()
            GUARD.safe(step)
          end)
          return
        end
      end
      watch('stop')
      local feed, reason = PAGES.finish(job)
      S.busy = false
      if not feed then
        drop_feed(name)
        S.err = reason or 'bad_feed'
        H.invalidate()
        return
      end
      if on_done then
        on_done(feed, base)
      end
      H.collect()
      COVERS.queue(feed.entries)
      H.invalidate()
    end
    watch('start')
    step()
  end, nil, { to = 'files', name = name, max_bytes = OPDS.MAX_FEED_BYTES, keep = true })
end
Catalog.open_source = function(i)
  local src = S.sources[i]
  if not src or src.url == '' then
    S.err = 'no_url'
    S.screen = 'feed'
    H.invalidate()
    return
  end
  S.settings.active = i
  STORE.save(S.ctx, S.settings, S.sources)
  S.stack = {}
  S.screen = 'feed'
  Catalog.open(src.url)
end

Catalog.open = function(url, title)
  S.toast = nil
  S.feed_try = url
  local previous = S.feed_title
  Catalog.fetch(url, function(feed, base)
    local name = feed.title or ''
    if title and title ~= '' and title ~= url and (name == '' or name == previous) then
      name = title
    end
    S.feed, S.feed_url, S.feed_title = feed, base or url, name
    S.query = ''
  end)
end
Catalog.page = function(delta)
  local feed = S.feed
  if not feed or not feed.pages then
    return
  end
  local page = (feed.page or 1) + delta
  local entries
  if feed.json_pages then
    entries = feed.json_pages[page]
  else
    entries = PAGES.page(S.ctx.files, feed, page, PER_PAGE)
  end
  if not entries then
    return
  end
  S.page_from = feed.page or 1
  feed.page = page
  feed.entries = entries
  feed.page_next = feed.pages[page + 1] and page + 1 or nil
  feed.page_prev = page > 1 and page - 1 or nil
  H.collect()
  COVERS.queue(entries)
  ANIM.begin('page')
  H.invalidate()
end

Catalog.turn = function(delta)
  if delta == 0 then
    return false
  end
  delta = delta > 0 and 1 or -1
  local feed = S.feed
  if not feed then
    return false
  end
  if delta > 0 then
    if feed.page_next then
      Catalog.page(1)
      return true
    end
    if feed.next then
      Catalog.open(feed.next)
      return true
    end
  else
    if feed.page_prev then
      Catalog.page(-1)
      return true
    end
    if feed.prev then
      Catalog.open(feed.prev)
      return true
    end
  end
  return false
end

Catalog.can_back = function()
  return S.cover_full == true or S.screen ~= 'home'
end

Catalog.back = function()
  if not Catalog.can_back() then
    return false
  end
  if S.cover_full then
    S.cover_full = nil
    S.cover_zoom, S.cover_cx, S.cover_cy = 1, 0.5, 0.5
    H.invalidate()
    return true
  end
  if S.download and S.download.status == 'running' then
    DOWNLOAD.cancel()
  end
  S.ticker = nil
  S.toast = nil
  cancel()
  local from = S.screen
  if from == 'source' or from == 'diag' then
    S.screen = 'settings'
    COVERS.clear()
    if from == 'source' and S.reload then
      S.reload = false
      local url = H.source().url
      if S.feed and url ~= '' then
        Catalog.open(url)
      end
    end
    H.invalidate()
    return true
  end
  if S.screen == 'settings' then
    S.screen = S.feed and 'feed' or 'home'
    local src = H.source()
    if S.feed and src.url ~= '' and (S.reload or src.url ~= S.feed_url) then
      S.reload = false
      Catalog.open(src.url)
    end
    H.invalidate()
    return true
  end
  if from == 'book' then
    BOOKSUMMARY.cancel()
    BOOKLINKS.cancel()
    COVERFULL.release()
    S.cover_zoom, S.cover_cx, S.cover_cy = 1, nil, nil
    S.screen = S.book_from or 'feed'
    S.book_from = nil
    requeue()
    H.invalidate()
    return true
  end
  if from == 'search' then
    S.screen = 'feed'
    S.results = nil
    S.query = ''
    requeue()
    H.invalidate()
    return true
  end
  local prev = table.remove(S.stack)
  if prev then
    drop_feed(#S.stack + 2)
    S.feed, S.feed_url, S.feed_title = prev.feed, prev.url, prev.title
    S.results, S.query = prev.results, prev.query
    S.screen = prev.screen or 'feed'
    S.err = nil
    requeue()
  else
    drop_feed(1)
    S.feed, S.feed_url, S.feed_title = nil, nil, nil
    S.screen = 'home'
    COVERS.clear()
  end
  H.invalidate()
  return true
end

Catalog.entry = function(e)
  if not e then
    return
  end
  S.toast = nil
  if #(e.acquisitions or {}) == 0 and e.navigation then
    S.stack[#S.stack + 1] = {
      screen = S.screen,
      feed = S.feed,
      url = S.feed_url,
      title = S.feed_title,
      results = S.results,
      query = S.query,
    }
    if S.screen == 'search' then
      S.screen = 'feed'
    end
    Catalog.open(e.navigation, e.title)
    H.invalidate()
    return
  end
  BOOKSUMMARY.cancel()
  BOOKLINKS.cancel()
  S.book_from = S.screen
  S.book = MODELS.book(e)
  S.book_scroll = 0
  S.book_max_scroll = 0
  S.book_viewport = 0
  S.cover_full = nil
  S.cover_zoom, S.cover_cx, S.cover_cy = 1, nil, nil
  S.download = nil
  S.screen = 'book'
  COVERFULL.release()
  COVERS.cancel()
  COVERS.retain(S.book.cover, 5)
  if S.book.cover ~= '' then
    COVERS.queue({ { cover = S.book.cover } })
  end
  if S.book.summary == '' and S.book.summary_url ~= '' then
    BOOKSUMMARY.load(S.book.summary_url)
  end
  if S.book.href == '' and type(e.open_access) == 'table' and #e.open_access > 0 then
    BOOKLINKS.load(e.open_access)
  end
  H.invalidate()
end

return Catalog
