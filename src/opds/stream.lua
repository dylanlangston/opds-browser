-- Streaming SAX parse of an OPDS feed into entries, links and search info.
local Scan = dofile('src/xml_scan.lua')
local XML = dofile('src/xml.lua')
local URL = dofile('src/opds/url.lua')
local Entry = dofile('src/opds/entry.lua')
local Html = dofile('src/html.lua')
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
  local feed = { entries = {}, links = {}, base = base }
  local names, holders, fields = {}, {}, {}
  local field_parts, field_bytes = {}, {}
  local bases, link_stack, specials = {}, {}, {}
  local norm = {}
  local entry
  local root
  local root_base = base
  local summary_depth = 0
  local summary_builder = nil
  local summary_html_parts = nil
  local summary_html_mode = false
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
    local parent_base = bases[n - 1] or base
    local ebase = parent_base
    if tag.attrs and tag.attrs['xml:base'] then
      ebase = URL.resolve(parent_base, XML.unescape(tag.attrs['xml:base']))
    end
    bases[n] = ebase
    if n == 1 then
      root_base = ebase
    end
    local in_summary = entry and summary_depth > 0
    if name == 'content' or name == 'summary' then
      summary_depth = summary_depth + 1
      if entry then
        local typ = tag.attrs and tag.attrs.type and XML.unescape(tag.attrs.type):lower() or ''
        if typ:find('html', 1, true) and not typ:find('xhtml', 1, true) and not typ:find('xml', 1, true) then
          summary_html_mode = true
        end
      end
    end
    if
      in_summary
      and not summary_html_mode
      and name ~= 'content'
      and name ~= 'summary'
      and summary_builder
    then
      summary_builder:tag(name, false)
    end
    if name == 'entry' then
      entry = Entry.new()
      summary_builder = Html.builder()
      summary_html_parts = nil
      summary_html_mode = false
      summary_bytes = 0
      link_stack[n] = link_stack[n - 1]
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
    local parent_link = link_stack[n - 1]
    if name == 'link' then
      local link
      if tag.attrs and tag.attrs.href then
        link = Entry.link(ebase, tag.attrs)
        local list = entry and entry.links or feed.links
        if #list < Stream.MAX_LINKS then
          list[#list + 1] = link
        end
      end
      link_stack[n] = link
    else
      link_stack[n] = parent_link
      if parent_link and name == 'price' then
        holders[n] = parent_link
        specials[n] = {
          kind = 'price',
          link = parent_link,
          currency = tag.attrs
              and (tag.attrs.currencycode or tag.attrs.currencyCode or tag.attrs.currency)
              and XML.unescape(tag.attrs.currencycode or tag.attrs.currencyCode or tag.attrs.currency)
            or nil,
        }
      elseif parent_link and name == 'indirectAcquisition' and tag.attrs and tag.attrs.type then
        local typ = XML.unescape(tag.attrs.type)
        if typ ~= '' then
          local list = parent_link.indirect
          if not list then
            list = {}
            parent_link.indirect = list
            parent_link.indirect_acquisitions = list
          end
          list[#list + 1] = typ
        end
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
        summary_bytes = summary_bytes + #s
        if summary_html_mode then
          summary_html_parts = summary_html_parts or {}
          summary_html_parts[#summary_html_parts + 1] = s
        elseif summary_builder then
          summary_builder:text(s)
        end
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
        summary_bytes = summary_bytes + #t
        if summary_html_mode then
          summary_html_parts = summary_html_parts or {}
          summary_html_parts[#summary_html_parts + 1] = t
        elseif summary_builder then
          summary_builder:text(t)
        end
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
    if
      entry
      and summary_depth > 0
      and not summary_html_mode
      and name ~= 'content'
      and name ~= 'summary'
      and summary_builder
    then
      summary_builder:tag(name, true)
    end
    local n = #names
    local element_base = bases[n] or base
    local spec = specials[n]
    if spec and spec.kind == 'price' and field_parts[n] then
      local amount = trim(table.concat(field_parts[n]))
      if amount ~= '' then
        spec.link.price = amount
        if spec.currency and spec.currency ~= '' then
          spec.link.currency = spec.currency
        end
      end
    end
    specials[n] = nil
    local holder, field = holders[n], fields[n]
    if holder and field and field_parts[n] then
      holder[field] = table.concat(field_parts[n])
    end
    names[n], holders[n], fields[n] = nil, nil, nil
    field_parts[n], field_bytes[n] = nil, 0
    bases[n], link_stack[n] = nil, nil
    if (name == 'content' or name == 'summary') and summary_depth > 0 then
      summary_depth = summary_depth - 1
    end
    if name == 'entry' and entry then
      local summary = ''
      if summary_html_mode and summary_html_parts and #summary_html_parts > 0 then
        summary = Html.to_text(table.concat(summary_html_parts))
      elseif summary_builder then
        summary = summary_builder:finish()
      end
      if #summary > Stream.MAX_SUMMARY_BYTES then
        summary = summary:sub(1, Stream.MAX_SUMMARY_BYTES)
      end
      if summary ~= '' then
        entry.summary = summary
      end
      summary_builder = nil
      summary_html_parts = nil
      summary_html_mode = false
      summary_bytes = 0
      if #feed.entries < Stream.MAX_ENTRIES then
        local done = Entry.finish(entry, element_base)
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
  feed.base = root_base
  for _, l in ipairs(feed.links) do
    if l.rel == 'next' then
      feed.next = l.href
    elseif l.rel == 'previous' or l.rel == 'prev' then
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
