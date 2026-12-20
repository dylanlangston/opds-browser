local XML = dofile('src/xml.lua')
local URL = dofile('src/opds/url.lua')
local Stream = dofile('src/opds/stream.lua')

local OPDS = {}

OPDS.MAX_ENTRIES = Stream.MAX_ENTRIES
OPDS.MAX_FEED_BYTES = Stream.MAX_FEED_BYTES
OPDS.MAX_SEARCH_BYTES = 65536
OPDS.resolve = URL.resolve
OPDS.urlencode = URL.urlencode
OPDS.parse = Stream.parse

OPDS.search_url = function(feed, query)
  local t = feed and feed.search
  if not t then
    return nil
  end
  local q = OPDS.urlencode(query)
  if t:find('{searchTerms}', 1, true) then
    return (t:gsub('{searchTerms}', function()
      return q
    end))
  end
  if t:find('%s', 1, true) then
    return (t:gsub('%%s', function()
      return q
    end))
  end
  return t .. q
end

OPDS.parse_search_description = function(text)
  if type(text) ~= 'string' or #text > OPDS.MAX_SEARCH_BYTES then
    return nil
  end
  local root = XML.parse(text)
  if not root then
    return nil
  end
  for _, c in ipairs(root.children) do
    if XML.local_name(c.name) == 'Url' and c.attrs.template then
      return c.attrs.template
    end
  end
  return nil
end

return OPDS
