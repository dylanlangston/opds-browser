local URL = dofile('src/opds/url.lua')
local Util = dofile('src/opds2/util.lua')

local Links = {}

Links.MAX = 64

local KINDS = {
  acquisition = true,
  borrow = true,
  buy = true,
  download = true,
  preview = true,
  subscribe = true,
}

local ALIASES = {
  ['open-access'] = 'download',
  sample = 'preview',
  preview = 'preview',
  borrow = 'borrow',
  buy = 'buy',
  subscribe = 'subscribe',
  download = 'download',
}

local kind_of = function(rel)
  if type(rel) ~= 'string' then
    return nil
  end
  local low = rel:lower()
  if KINDS[low] then
    return low
  end
  if low:match('^https?://opds%-spec%.org/acquisition') then
    local suffix = low:match('^https?://opds%-spec%.org/acquisition/([^/?#]+)')
    return ALIASES[suffix or ''] or 'acquisition'
  end
  return nil
end

local rel_values = function(rel)
  if type(rel) == 'string' then
    return { rel }
  end
  local out = {}
  if type(rel) == 'table' then
    for i = 1, #rel do
      if type(rel[i]) == 'string' then
        out[#out + 1] = rel[i]
      end
    end
  end
  return out
end

Links.has_rel = function(link, wanted)
  if type(link) ~= 'table' then
    return false
  end
  for _, rel in ipairs(rel_values(link.rel)) do
    if rel:lower() == wanted:lower() then
      return true
    end
  end
  return false
end

Links.acquisition_kind = function(link)
  local kinds, order = {}, {}
  for _, rel in ipairs(rel_values(link.rel)) do
    local kind = kind_of(rel)
    if kind and not kinds[kind] then
      kinds[kind] = true
      order[#order + 1] = kind
    end
  end
  if #order == 0 then
    return nil
  end
  local priority = { 'download', 'acquisition', 'preview', 'buy', 'borrow', 'subscribe' }
  for _, kind in ipairs(priority) do
    if kinds[kind] then
      return kind
    end
  end
  return order[1]
end

Links.is_acquisition = function(link)
  return Links.acquisition_kind(link) ~= nil
end

local normalize_rel = function(rel)
  if type(rel) == 'string' then
    return rel
  end
  if type(rel) == 'table' then
    local out = {}
    for i = 1, #rel do
      if type(rel[i]) == 'string' then
        out[#out + 1] = rel[i]
      end
    end
    if #out > 0 then
      return out
    end
  end
  return nil
end

Links.normalize = function(raw, base, null)
  if type(raw) ~= 'table' or raw == null then
    return nil
  end
  local href = Util.get(raw, 'href', null)
  if type(href) ~= 'string' or href == '' then
    return nil
  end
  local link = {
    href = URL.resolve(base, href),
    rel = normalize_rel(Util.get(raw, 'rel', null)),
    type = Util.string(Util.get(raw, 'type', null), null, 256),
    title = Util.string(Util.get(raw, 'title', null), null, Util.MAX_FIELD),
    length = Util.scalar(Util.get(raw, 'length', null), null),
    templated = Util.boolean(Util.get(raw, 'templated', null)),
    properties = Util.object(Util.get(raw, 'properties', null), null),
    width = Util.number(Util.get(raw, 'width', null), null),
    height = Util.number(Util.get(raw, 'height', null), null),
  }
  return link
end

Links.list = function(raw, base, null)
  local out = {}
  if type(raw) ~= 'table' or raw == null then
    return out
  end
  for i = 1, #raw do
    if #out >= Links.MAX then
      break
    end
    local link = Links.normalize(raw[i], base, null)
    if link then
      out[#out + 1] = link
    end
  end
  return out
end

return Links
