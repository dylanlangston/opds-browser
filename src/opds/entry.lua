local XML = dofile('src/xml.lua')
local URL = dofile('src/opds/url.lua')
local Links = dofile('src/opds/links.lua')
local Images = dofile('src/opds/images.lua')
local Acquisition = dofile('src/opds/acquisition.lua')

local Entry = {}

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

Entry.finish = function(e, base)
  e.title = trim(e.title)
  e.summary = trim(e.summary)
  e.author = trim(e.author)
  e.id = trim(e.id)
  if e.id == '' then
    e.id = nil
  end
  e.acquisitions = Acquisition.filter(e.links)
  local full, thumb = Images.of(e.links)
  e.cover, e.cover_thumb = full or thumb, thumb
  if #e.acquisitions == 0 then
    e.navigation = Links.navigation(e.links, base)
  end
  return e
end

Entry.actionable = function(e)
  return #(e.acquisitions or {}) > 0 or e.navigation ~= nil
end

return Entry
