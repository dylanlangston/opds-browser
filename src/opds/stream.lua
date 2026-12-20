-- Streaming SAX parse of an OPDS feed into entries, links and search info.
local Scan = dofile('src/xml_scan.lua')
local XML = dofile('src/xml.lua')
local URL = dofile('src/opds/url.lua')
local Entry = dofile('src/opds/entry.lua')
local LOG = dofile('src/log.lua')

local Stream = {}

Stream.MAX_ENTRIES = 64
Stream.MAX_FEED_BYTES = 8388608
Stream.MAX_DEPTH = 64
Stream.MAX_NODES = 4096
Stream.MAX_LINKS = 64
Stream.MAX_FIELD_BYTES = 16384
Stream.MAX_SUMMARY_BYTES = 65536

local ENTRY_FIELDS = { title = 'title', id = 'id' }
local FEED_FIELDS = { title = 'title', subtitle = 'subtitle' }

local local_name = function(name)
  if not name:find(':', 1, true) then
    return name
  end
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
  local names, holders, fields = {}, {}, {}
  local field_parts, field_bytes = {}, {}
  local norm = {}
  local entry
  local root
  local summary_depth = 0
  local summary_parts = {}
  local summary_bytes = 0
  local node_count = 0

  local lname = function(name)
    local hit = norm[name]
    if hit then
      return hit
    end
    if not name:find(':', 1, true) then
      hit = name
    else
      hit = (name:gsub('^.*:', ''))
    end
    norm[name] = hit
    return hit
  end

  local add_text = function(n, value)
    local have = field_bytes[n] or 0
    if have >= Stream.MAX_FIELD_BYTES then
      return
    end
    local room = Stream.MAX_FIELD_BYTES - have
    if #value > room then
      value = value:sub(1, room)
    end
    local parts = field_parts[n]
    if not parts then
      parts = {}
      field_parts[n] = parts
    end
    parts[#parts + 1] = value
    field_bytes[n] = have + #value
  end

  local handler = {}
  function handler:starttag(tag)
    node_count = node_count + 1
    if node_count > Stream.MAX_NODES or #names >= Stream.MAX_DEPTH then
      error('document too large')
    end
    local name = lname(tag.name)
    root = root or name
    local n = #names + 1
    names[n] = name
    field_parts[n], field_bytes[n] = nil, 0
    if name == 'content' or name == 'summary' then
      summary_depth = summary_depth + 1
    end
    if name == 'entry' then
      entry = Entry.new()
      summary_parts = {}
      summary_bytes = 0
      return
    end
    local holder, field
    if entry then
      if name == 'name' and names[n - 1] == 'author' then
        holder, field = entry, 'author'
      else
        field = ENTRY_FIELDS[name]
        if field then
          holder = entry
        end
      end
    else
      field = FEED_FIELDS[name]
      if field then
        holder = feed
      end
    end
    holders[n], fields[n] = holder, field
    if name == 'link' and tag.attrs and tag.attrs.href then
      local link = Entry.link(base, tag.attrs)
      local list = entry and entry.links or feed.links
      if #list < Stream.MAX_LINKS then
        list[#list + 1] = link
      end
    end
  end
  function handler:text(t)
    if entry and summary_depth > 0 then
      local room = Stream.MAX_SUMMARY_BYTES - summary_bytes
      if room > 0 then
        local s = XML.unescape(t)
        if #s > room then
          s = s:sub(1, room)
        end
        summary_parts[#summary_parts + 1] = s
        summary_bytes = summary_bytes + #s
      end
      return
    end
    local n = #names
    if holders[n] then
      add_text(n, XML.unescape(t))
    end
  end
  function handler:cdata(t)
    if entry and summary_depth > 0 then
      local room = Stream.MAX_SUMMARY_BYTES - summary_bytes
      if room > 0 then
        if #t > room then
          t = t:sub(1, room)
        end
        summary_parts[#summary_parts + 1] = t
        summary_bytes = summary_bytes + #t
      end
      return
    end
    local n = #names
    if holders[n] then
      add_text(n, t)
    end
  end
  function handler:endtag(tag)
    local name = lname(tag.name)
    local n = #names
    local holder, field = holders[n], fields[n]
    if holder and field and field_parts[n] then
      holder[field] = table.concat(field_parts[n])
    end
    names[n], holders[n], fields[n] = nil, nil, nil
    field_parts[n], field_bytes[n] = nil, 0
    if (name == 'content' or name == 'summary') and summary_depth > 0 then
      summary_depth = summary_depth - 1
    end
    if name == 'entry' and entry then
      if #summary_parts > 0 then
        entry.summary = table.concat(summary_parts)
        summary_parts = {}
        summary_bytes = 0
      end
      if #feed.entries < Stream.MAX_ENTRIES then
        local done = Entry.finish(entry, base)
        if (done.title ~= '' or done.id ~= nil) and Entry.actionable(done) then
          feed.entries[#feed.entries + 1] = done
        end
      end
      entry = nil
    end
  end

  local ok = pcall(Scan.parse, text, handler)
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
