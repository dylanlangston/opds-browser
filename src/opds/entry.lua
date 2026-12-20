local XML = dofile('src/xml.lua')
local URL = dofile('src/opds/url.lua')

local Entry = {}

local starts = function(s, prefix)
  return s:sub(1, #prefix) == prefix
end

local first = function(t, pred)
  for _, v in ipairs(t) do
    if pred(v) then
      return v
    end
  end
end

local trim = function(s)
  return (s or ''):match('^%s*(.-)%s*$')
end

Entry.new = function()
  return { title = '', summary = '', author = '', links = {} }
end

Entry.link = function(base, attrs)
  return {
    rel = attrs.rel and XML.unescape(attrs.rel),
    href = URL.resolve(base, XML.unescape(attrs.href)),
    type = attrs.type and XML.unescape(attrs.type),
    title = attrs.title and XML.unescape(attrs.title),
    length = attrs.length and XML.unescape(attrs.length),
  }
end

local acquisitions_of = function(links)
  local out = {}
  for _, l in ipairs(links) do
    if starts(l.rel or '', 'http://opds-spec.org/acquisition') then
      out[#out + 1] = l
    end
  end
  return out
end

local is_http = function(href)
  return href ~= nil and href:match('^https?://') ~= nil
end

local host_of = function(url)
  local auth = tostring(url or ''):match('^%a[%w+.-]*://([^/?#]+)')
  if not auth then
    return nil
  end
  return (auth:gsub('^.*@', ''):lower():gsub('^www%.', ''))
end

local same_host = function(a, b)
  local ha, hb = host_of(a), host_of(b)
  return ha ~= nil and ha == hb
end

local images_of = function(links)
  local images = {}
  for _, l in ipairs(links) do
    if is_http(l.href) then
      images[#images + 1] = l
    end
  end
  local with_rel = function(rel)
    return first(images, function(l)
      return l.rel == rel
    end)
  end
  local full = with_rel('http://opds-spec.org/image')
  local thumb = with_rel('http://opds-spec.org/image/thumbnail')
  return full and full.href, thumb and thumb.href
end

local navigation_of = function(links, base)
  local local_link = function(l)
    return l.href ~= nil and same_host(base, l.href)
  end
  local sub = first(links, function(l)
    return l.rel == 'subsection' and local_link(l)
  end)
  local cat = first(links, function(l)
    return (l.rel or '') == '' and (l.type or ''):find('opds-catalog', 1, true) ~= nil and local_link(l)
  end)
  return (sub or cat or {}).href
end

Entry.finish = function(e, base)
  e.title = trim(e.title)
  e.summary = trim(e.summary)
  e.author = trim(e.author)
  e.id = trim(e.id)
  if e.id == '' then
    e.id = nil
  end
  e.acquisitions = acquisitions_of(e.links)
  local full, thumb = images_of(e.links)
  e.cover, e.cover_thumb = full or thumb, thumb
  if #e.acquisitions == 0 then
    e.navigation = navigation_of(e.links, base)
  end
  return e
end

Entry.actionable = function(e)
  return #(e.acquisitions or {}) > 0 or e.navigation ~= nil
end

return Entry
