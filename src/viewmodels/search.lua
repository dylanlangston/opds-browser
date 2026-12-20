local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local OPDS = dofile('src/opds.lua')
local PAGES = dofile('src/opds/pages.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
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
  local fallback = function()
    S.search_template = S.search_template or guess_template()
    next_fn()
  end
  if link and (S.feed.search_type or ''):find('opensearchdescription', 1, true) then
    H.request(link, function(body, err)
      if body and not err then
        S.search_template = OPDS.parse_search_description(body)
      end
      fallback()
    end)
  else
    S.search_template = link
    fallback()
  end
end

Search.url = function(query)
  if S.search_template then
    return OPDS.search_url({ search = S.search_template }, query)
  end
  return (H.source().url or ''):gsub('/+$', '') .. '/search?query=' .. OPDS.urlencode(query)
end

Search.open_results = function(url)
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
  local entries = PAGES.page(S.ctx.files, feed, page, CATALOG.PER_PAGE)
  if not entries then
    return
  end
  feed.page = page
  feed.entries = entries
  feed.page_next = feed.pages[page + 1] and page + 1 or nil
  feed.page_prev = page > 1 and page - 1 or nil
  H.invalidate()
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
    S.query = value or ''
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
