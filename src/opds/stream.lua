-- Streaming SAX parse of an OPDS feed into entries, links and search info.
local XmlParser = VENDOR.XmlParser
local XML = dofile('src/xml.lua')
local URL = dofile('src/opds/url.lua')
local Entry = dofile('src/opds/entry.lua')
local LOG = dofile('src/log.lua')

local Stream = {}

Stream.MAX_ENTRIES = 64
Stream.MAX_FEED_BYTES = 8388608

local ENTRY_FIELDS = { title = 'title', id = 'id' }
local FEED_FIELDS = { title = 'title', subtitle = 'subtitle' }

local local_name = function(name)
  return (name:gsub('^.*:', ''))
end

local trim = function(s)
  return (s or ''):match('^%s*(.-)%s*$')
end

Stream.parse = function(text, base)
  if type(text) ~= 'string' then
    return nil, 'malformed'
  end
  LOG.verbose('opds', 'parse ' .. #text .. ' bytes')
  local feed = { entries = {}, links = {} }
  local names = {}
  local entry
  local root
  local summary_depth = 0

  local target = function()
    local top = names[#names]
    if entry and top == 'name' and names[#names - 1] == 'author' then
      return entry, 'author'
    end
    local field = (entry and ENTRY_FIELDS or FEED_FIELDS)[top]
    if field then
      return entry or feed, field
    end
  end

  local handler = {}
  function handler:starttag(tag)
    local name = local_name(tag.name)
    root = root or name
    names[#names + 1] = name
    if name == 'content' or name == 'summary' then
      summary_depth = summary_depth + 1
    end
    if name == 'entry' then
      entry = Entry.new()
      return
    end
    if name == 'link' and tag.attrs.href then
      local link = Entry.link(base, tag.attrs)
      if entry then
        entry.links[#entry.links + 1] = link
      else
        feed.links[#feed.links + 1] = link
      end
    end
  end
  function handler:text(t)
    if entry and summary_depth > 0 then
      entry.summary = (entry.summary or '') .. XML.unescape(t)
      return
    end
    local holder, field = target()
    if holder then
      holder[field] = (holder[field] or '') .. XML.unescape(t)
    end
  end
  function handler:cdata(t)
    if entry and summary_depth > 0 then
      entry.summary = (entry.summary or '') .. t
      return
    end
    local holder, field = target()
    if holder then
      holder[field] = (holder[field] or '') .. t
    end
  end
  function handler:endtag(tag)
    local name = local_name(tag.name)
    names[#names] = nil
    if (name == 'content' or name == 'summary') and summary_depth > 0 then
      summary_depth = summary_depth - 1
    end
    if name == 'entry' and entry then
      if #feed.entries < Stream.MAX_ENTRIES then
        local done = Entry.finish(entry)
        if done.title ~= '' or done.id ~= nil then
          feed.entries[#feed.entries + 1] = done
        end
      end
      entry = nil
    end
  end

  local parser = XmlParser.new(handler, {})
  local ok = pcall(function()
    parser:parse(text, true)
  end)
  if not ok or #names > 0 or entry then
    LOG.warn('opds', 'malformed feed')
    return nil, 'malformed'
  end
  if root ~= 'feed' and root ~= 'entry' then
    LOG.warn('opds', 'not an OPDS document: ' .. tostring(root))
    return nil, 'not_feed'
  end
  feed.title = trim(feed.title)
  feed.subtitle = trim(feed.subtitle)
  for _, l in ipairs(feed.links) do
    if l.rel == 'next' then
      feed.next = l.href
    elseif l.rel == 'previous' then
      feed.prev = l.href
    elseif (l.rel == 'up' or l.rel == 'start') and not feed.up then
      feed.up = l.href
    elseif l.rel == 'search' then
      feed.search, feed.search_type = l.href, l.type
    end
  end
  LOG.debug('opds', tostring(feed.title) .. ': ' .. #feed.entries .. ' entries')
  return feed
end

return Stream
