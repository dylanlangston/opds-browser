local Util = dofile('src/opds2/util.lua')
local Links = dofile('src/opds2/links.lua')
local Publication = dofile('src/opds2/publication.lua')
local Collections = dofile('src/opds2/collections.lua')

local Feed = {}

Feed.MAX_ENTRIES = Collections.MAX_ENTRIES

local apply_links = function(feed, raw, base, null)
  local links = Links.list(raw, base, null)
  feed.links = links
  for _, link in ipairs(links) do
    if Links.has_rel(link, 'self') and not feed.self then
      feed.self = link.href
    end
    if Links.has_rel(link, 'next') then
      feed.next = link.href
    end
    if Links.has_rel(link, 'previous') or Links.has_rel(link, 'prev') then
      feed.prev = link.href
    end
    if Links.has_rel(link, 'first') and not feed.first then
      feed.first = link.href
    end
    if Links.has_rel(link, 'last') and not feed.last then
      feed.last = link.href
    end
    if (Links.has_rel(link, 'up') or Links.has_rel(link, 'start')) and not feed.up then
      feed.up = link.href
    end
    if Links.has_rel(link, 'search') and not feed.search then
      feed.search = link.href
      feed.search_type = link.type
      feed.search_templated = link.templated
    end
  end
end

local apply_metadata = function(feed, meta, null)
  feed.title = Util.clip(Util.trim(Util.string(Util.get(meta, 'title', null), null)), Util.MAX_FIELD)
  feed.subtitle = Util.clip(Util.trim(Util.string(Util.get(meta, 'subtitle', null), null)), Util.MAX_FIELD)
  feed.number_of_items = Util.number(Util.get(meta, 'numberOfItems', null), null)
  feed.items_per_page = Util.number(Util.get(meta, 'itemsPerPage', null), null)
  feed.current_page = Util.number(Util.get(meta, 'currentPage', null), null)
end

local looks_like_publication = function(root, base, null)
  if
    Util.has(root, 'publications', null)
    or Util.has(root, 'navigation', null)
    or Util.has(root, 'groups', null)
  then
    return false
  end
  local links = Links.list(Util.get(root, 'links', null), base, null)
  for _, link in ipairs(links) do
    if Links.is_acquisition(link) then
      return true
    end
  end
  return false
end

local standalone = function(root, base, null)
  local entry = Publication.parse(root, base, null)
  if not entry then
    return nil, 'not_feed'
  end
  local feed = {
    title = entry.title,
    subtitle = '',
    entries = { entry },
    links = {},
    base = base,
  }
  apply_metadata(feed, Util.object(Util.get(root, 'metadata', null), null) or {}, null)
  feed.title = entry.title ~= '' and entry.title or feed.title
  apply_links(feed, Util.get(root, 'links', null), base, null)
  feed.images = Links.list(Util.get(root, 'images', null), base, null)
  return feed
end

Feed.parse = function(root, base, null, opts)
  if type(root) ~= 'table' or root == null or root[1] ~= nil then
    return nil, 'not_feed'
  end
  local publication = opts and opts.publication or false
  if publication or looks_like_publication(root, base, null) then
    return standalone(root, base, null)
  end
  local meta = Util.object(Util.get(root, 'metadata', null), null)
  local has_collections = Util.has(root, 'publications', null)
    or Util.has(root, 'navigation', null)
    or Util.has(root, 'groups', null)
  if not meta and not Util.has(root, 'links', null) and not has_collections then
    return nil, 'not_feed'
  end
  local feed = {
    entries = {},
    links = {},
    base = base,
  }
  apply_metadata(feed, meta or {}, null)
  apply_links(feed, Util.get(root, 'links', null), base, null)
  feed.images = Links.list(Util.get(root, 'images', null), base, null)
  Collections.add_navigation(feed, Util.get(root, 'navigation', null), base, null)
  Collections.add_publications(feed, Util.get(root, 'publications', null), base, null)
  Collections.add_groups(feed, Util.get(root, 'groups', null), base, null)
  return feed
end

Feed.paginate = function(feed, per_page)
  if not feed then
    return feed
  end
  per_page = tonumber(per_page) or 7
  if per_page < 1 then
    per_page = 7
  end
  local all = feed.entries or {}
  local pages = {}
  for i = 1, #all, per_page do
    local page = {}
    local stop = math.min(#all, i + per_page - 1)
    for j = i, stop do
      page[#page + 1] = all[j]
    end
    pages[#pages + 1] = page
  end
  if #pages == 0 then
    pages[1] = {}
  end
  feed.json_pages = pages
  feed.pages = {}
  for i = 1, #pages do
    feed.pages[i] = i
  end
  feed.page = 1
  feed.entries = pages[1]
  feed.page_next = #pages > 1 and 2 or nil
  feed.page_prev = nil
  return feed
end

return Feed
