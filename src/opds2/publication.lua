local Util = dofile('src/opds2/util.lua')
local Links = dofile('src/opds2/links.lua')
local Images = dofile('src/opds2/images.lua')
local Acquisition = dofile('src/opds2/acquisition.lua')
local Html = dofile('src/html.lua')

local Publication = {}

Publication.MAX_OPEN_ACCESS = 4

local name_of = function(value, null)
  if type(value) == 'string' then
    return value
  end
  if type(value) ~= 'table' or value == null then
    return nil
  end
  local name = Util.get(value, 'name', null)
  if type(name) == 'string' then
    return name
  end
  local parts = {}
  for i = 1, #value do
    local entry = value[i]
    if type(entry) == 'string' then
      parts[#parts + 1] = entry
    elseif type(entry) == 'table' and entry ~= null then
      local item_name = Util.get(entry, 'name', null)
      if type(item_name) == 'string' then
        parts[#parts + 1] = item_name
      end
    end
  end
  if #parts > 0 then
    return table.concat(parts, ', ')
  end
  return nil
end

local author_of = function(meta, null)
  local author = name_of(Util.get(meta, 'author', null), null)
  if not author then
    author = name_of(Util.get(meta, 'creator', null), null)
  end
  return Util.clip(Util.trim(author), Util.MAX_FIELD)
end

local identifier_of = function(meta, null)
  local id = Util.get(meta, 'identifier', null)
  if type(id) == 'table' and id ~= null then
    id = Util.get(id, 'value', null) or Util.get(id, 'identifier', null)
  end
  local value = Util.scalar(id, null)
  if value then
    return Util.trim(value)
  end
  local at_id = Util.scalar(Util.get(meta, '@id', null), null)
  return at_id and Util.trim(at_id) or nil
end

local summary_of = function(meta, null)
  local text = Util.get(meta, 'description', null)
  if type(text) ~= 'string' then
    text = Util.get(meta, 'summary', null)
  end
  if type(text) ~= 'string' then
    return ''
  end
  return Util.clip(Html.to_text(Util.clip(text, Util.MAX_SUMMARY)), Util.MAX_SUMMARY)
end

local offer_rel = function(props, null)
  if type(props) ~= 'table' or props == null then
    return nil
  end
  local edition = Util.get(props, 'edition', null)
  local offer = edition and Util.get(edition, 'offer', null) or Util.get(props, 'offer', null)
  if type(offer) == 'table' and offer ~= null then
    local rel = Util.get(offer, 'rel', null)
    if type(rel) == 'string' then
      return rel
    end
  elseif type(offer) == 'string' then
    return offer
  end
  return nil
end

Publication.parse = function(raw, base, null)
  if type(raw) ~= 'table' or raw == null then
    return nil
  end
  local meta = Util.object(Util.get(raw, 'metadata', null), null) or {}
  local links = Links.list(Util.get(raw, 'links', null), base, null)
  local images = Links.list(Util.get(raw, 'images', null), base, null)
  local title = Util.clip(Util.trim(Util.string(Util.get(meta, 'title', null), null)), Util.MAX_FIELD)
  local entry = {
    title = title,
    author = author_of(meta, null),
    summary = summary_of(meta, null),
    id = identifier_of(meta, null),
    links = links,
    acquisitions = Acquisition.select(links, null),
    open_access = {},
  }
  if entry.summary == '' then
    for _, link in ipairs(links) do
      local kind = type(link.type) == 'string' and link.type:lower():match('^%s*([^;%s]+)') or ''
      if kind == 'application/json' and Links.has_rel(link, 'alternate') then
        entry.summary_url = link.href
        break
      end
    end
  end
  for _, link in ipairs(links) do
    if #entry.open_access >= Publication.MAX_OPEN_ACCESS then
      break
    end
    local kind = type(link.type) == 'string' and link.type:lower():match('^%s*([^;%s]+)') or ''
    local offer = offer_rel(link.properties, null)
    if
      kind == 'application/opds-publication+json'
      and Links.has_rel(link, 'alternate')
      and offer
      and offer:lower():find('open-access', 1, true)
    then
      entry.open_access[#entry.open_access + 1] = link.href
    end
  end
  local full, thumb = Images.select(images)
  entry.cover = full or thumb
  entry.cover_thumb = thumb
  if entry.title == '' and entry.id == nil then
    return nil
  end
  return entry
end

return Publication
