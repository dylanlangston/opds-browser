local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local OPDS = dofile('src/opds.lua')
local PAGES = dofile('src/opds/pages.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local COVERS = dofile('src/viewmodels/covers.lua')
local LOG = dofile('src/log.lua')
local NAV = dofile('src/viewmodels/nav.lua')

local Search = {}

local guess_template = function()
  local candidates = {}
  for _, l in ipairs(S.feed and S.feed.links or {}) do
    candidates[#candidates + 1] = l.href
  end
  for _, e in ipairs(S.feed and S.feed.entries or {}) do
    for _, l in ipairs(e.links or {}) do
      candidates[#candidates + 1] = l.href
    end
  end
  for _, href in ipairs(candidates) do
    local base = tostring(href):match('^(.-search[^?]*)[?]')
    if base then
      return base .. '?query={searchTerms}'
    end
  end
end

local template_ready = function(next_fn)
  local link = S.feed and S.feed.search
  if link and (S.feed.search_type or ''):lower():find('opensearchdescription', 1, true) then
    S.search_template = nil
    H.request(link, function(body, err, _, _, _, final)
      if body and not err then
        local base = final or (S.feed and S.feed.base) or link
        S.search_template = OPDS.parse_search_description(body, base)
      end
      if not S.search_template then
        S.search_template = guess_template()
      end
      next_fn()
    end, { ['Accept'] = 'application/opensearchdescription+xml' })
  else
    S.search_template = link or guess_template()
    next_fn()
  end
end

Search.url = function(query)
  if S.search_template then
    return OPDS.search_url({ search = S.search_template }, query)
  end
  return (H.source().url or ''):gsub('/+$', '') .. '/search?query=' .. OPDS.urlencode(query)
end

Search.open_results = function(url)
  S.results = nil
  CATALOG.fetch(url, function(feed)
    S.results = feed
  end, 'search.tmp')
end

Search.page = function(delta)
  local feed = S.results
  if not feed or not feed.pages then
    return
  end
  local page = (feed.page or 1) + delta
  local entries
  if feed.json_pages then
    entries = feed.json_pages[page]
  else
    entries = PAGES.page(S.ctx.files, feed, page, CATALOG.PER_PAGE)
  end
  if not entries then
    return
  end
  feed.page = page
  feed.entries = entries
  feed.page_next = feed.pages[page + 1] and page + 1 or nil
  feed.page_prev = page > 1 and page - 1 or nil
  H.collect()
  COVERS.queue(entries)
  H.invalidate()
end

Search.turn = function(delta)
  if delta == 0 then
    return false
  end
  delta = delta > 0 and 1 or -1
  local feed = S.results
  if not feed then
    return false
  end
  if delta > 0 then
    if feed.page_next then
      Search.page(1)
      return true
    end
    if feed.next then
      Search.open_results(feed.next)
      return true
    end
  else
    if feed.page_prev then
      Search.page(-1)
      return true
    end
    if feed.prev then
      Search.open_results(feed.prev)
      return true
    end
  end
  return false
end

Search.run = function()
  LOG.debug('search', 'query ' .. tostring(S.query))
  template_ready(function()
    LOG.debug('search', 'template ' .. tostring(S.search_template))
    Search.open_results(Search.url(S.query))
  end)
end

Search.edit = function()
  S.ctx.input:text({ title = H.T('search.title'), text = S.query }, function(_, value)
    if value == nil or value == false then
      return
    end
    S.query = tostring(value)
    if S.query ~= '' then
      Search.run()
    end
    H.invalidate()
  end)
end

Search.open = function()
  S.toast = nil
  NAV.go('search')
  Search.edit()
end

return Search
