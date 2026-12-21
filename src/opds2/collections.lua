local Util = dofile('src/opds2/util.lua')
local Links = dofile('src/opds2/links.lua')
local Publication = dofile('src/opds2/publication.lua')

local Collections = {}

Collections.MAX_ENTRIES = 64

local add_entry = function(feed, entry)
  if #feed.entries >= Collections.MAX_ENTRIES then
    return false
  end
  feed.entries[#feed.entries + 1] = entry
  return true
end

Collections.add_navigation = function(feed, raw, base, null)
  local links = Links.list(raw, base, null)
  for _, link in ipairs(links) do
    if #feed.entries >= Collections.MAX_ENTRIES then
      return
    end
    local title = Util.trim(link.title or '')
    if title == '' then
      title = Util.clip(link.href, Util.MAX_FIELD)
    end
    add_entry(feed, {
      title = title,
      summary = '',
      author = '',
      links = { link },
      acquisitions = {},
      navigation = link.href,
    })
  end
end

Collections.add_publications = function(feed, raw, base, null)
  if type(raw) ~= 'table' or raw == null then
    return
  end
  for i = 1, #raw do
    if #feed.entries >= Collections.MAX_ENTRIES then
      return
    end
    local entry = Publication.parse(raw[i], base, null)
    if entry then
      add_entry(feed, entry)
    end
  end
end

Collections.add_groups = function(feed, raw, base, null)
  if type(raw) ~= 'table' or raw == null then
    return
  end
  for i = 1, #raw do
    local group = raw[i]
    if type(group) == 'table' and group ~= null then
      Collections.add_navigation(feed, Util.get(group, 'navigation', null), base, null)
      Collections.add_publications(feed, Util.get(group, 'publications', null), base, null)
    end
    if #feed.entries >= Collections.MAX_ENTRIES then
      return
    end
  end
end

return Collections
