local XML = dofile('src/xml.lua')
local URL = dofile('src/opds/url.lua')
local Stream = dofile('src/opds/stream.lua')
local Template = dofile('src/opds/template.lua')
local Dispatch = dofile('src/opds/dispatch.lua')
local OPDS2 = dofile('src/opds2.lua')

local OPDS = {}

OPDS.MAX_ENTRIES = Stream.MAX_ENTRIES
OPDS.MAX_FEED_BYTES = Stream.MAX_FEED_BYTES
OPDS.MAX_SEARCH_BYTES = 65536
OPDS.MAX_JSON_BYTES = OPDS2.MAX_BYTES
OPDS.resolve = URL.resolve
OPDS.urlencode = URL.urlencode
OPDS.parse = function(text, base, ctx, opts)
  if type(text) == 'string' then
    local head = text:match('^%s*(.)')
    if head == '{' or head == '[' then
      return OPDS2.parse(text, base, ctx, opts)
    end
  end
  return Stream.parse(text, base)
end
OPDS.parse_json = OPDS2.parse
OPDS.parse_json_file = Dispatch.parse_json_file
OPDS.kind = Dispatch.kind
OPDS.paginate = OPDS2.paginate

OPDS.search_url = function(feed, query, params)
  local t = feed and feed.search
  if not t then
    return nil
  end
  return Template.search_url(t, query, params)
end

local osd_score = function(c)
  if not c.attrs.template or c.attrs.template == '' then
    return nil
  end
  local method = tostring(c.attrs.method or ''):match('^%s*(.-)%s*$'):upper()
  if method ~= '' and method ~= 'GET' then
    return nil
  end
  local typ = tostring(c.attrs.type or ''):lower()
  if not typ:find('application/atom+xml', 1, true) and not typ:find('opds-catalog', 1, true) then
    return nil
  end
  if typ:find('kind=acquisition', 1, true) then
    return 3
  end
  if typ:find('opds-catalog', 1, true) then
    return 2
  end
  return 1
end

OPDS.parse_search_description = function(text, base)
  if type(text) ~= 'string' or #text > OPDS.MAX_SEARCH_BYTES then
    return nil
  end
  local root = XML.parse(text)
  if not root then
    return nil
  end
  local best, best_score
  for _, c in ipairs(root.children) do
    if XML.local_name(c.name) == 'Url' then
      local score = osd_score(c)
      if score and (not best_score or score > best_score) then
        best, best_score = c.attrs.template, score
      end
    end
  end
  if best and base and base ~= '' then
    return URL.resolve(base, best)
  end
  return best
end

return OPDS
