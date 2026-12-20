-- Paginated feed file: scan once for page offsets, then load one page at a time.
local Reader = dofile('src/opds/reader.lua')
local Stream = dofile('src/opds/stream.lua')
local LOG = dofile('src/log.lua')

local Pages = {}

Pages.MAX_ENTRY_BYTES = 65536
Pages.MAX_PAGE_BYTES = 131072
Pages.MAX_PAGES = 512
Pages.STEP_BYTES = 16384
local find_entry = function(buf, init)
  local s, e, prefix = buf:find('<([%w%._%-]*:?)entry[%s>/]', init)
  if not s then
    return nil
  end
  return s, e, prefix or ''
end

local take = function(feed, meta)
  if not meta then
    return
  end
  feed.title = feed.title or meta.title
  feed.subtitle = feed.subtitle or meta.subtitle
  feed.next = feed.next or meta.next
  feed.prev = feed.prev or meta.prev
  feed.up = feed.up or meta.up
  feed.search = feed.search or meta.search
  feed.search_type = feed.search_type or meta.search_type
end

local header = function(text, base)
  local prefix = text:match('^%s*<([%w%._%-]+:)') or ''
  return Stream.parse(text .. '</' .. prefix .. 'feed>', base)
end
local tail = function(text, base)
  local body = text:gsub('</[%w%._%-:]*feed%s*>%s*$', '')
  return Stream.parse('<feed>' .. body .. '</feed>', base)
end

Pages.start = function(backend, name, base, per_page)
  local reader = Reader.new(backend, name)
  if not reader or reader.size == 0 then
    return nil, 'empty'
  end
  LOG.info('pages', name .. ' ' .. reader.size .. ' bytes')
  return {
    reader = reader,
    base = base,
    per_page = per_page,
    feed = { entries = {}, pages = {}, base = base, file = name, page = 1 },
    buf = '',
    buf_at = 0,
    pos = 1,
    header_done = false,
    in_entry = false,
    waiting = false,
    full = false,
    page_entries = 0,
    page_bytes = 0,
    first_parts = {},
  }
end

Pages.step = function(job)
  local feed, base = job.feed, job.base
  local chunk = job.reader:read(Pages.STEP_BYTES)
  if not chunk then
    return 'done'
  end
  job.buf = job.buf .. chunk
  local buf = job.buf
  local pos = job.pos
  while true do
    local s, _, prefix = find_entry(buf, pos)
    if not s then
      break
    end
    if not job.header_done then
      take(feed, header(buf:sub(1, s - 1), base))
      job.header_done = true
    end
    if #feed.pages == 0 then
      feed.pages[1] = job.buf_at + s - 1
    elseif job.waiting then
      if #feed.pages >= Pages.MAX_PAGES then
        job.full = true
        break
      end
      feed.pages[#feed.pages + 1] = job.buf_at + s - 1
      job.waiting, job.page_entries, job.page_bytes = false, 0, 0
    end
    job.in_entry = true
    if job.close_prefix ~= prefix then
      job.close_prefix = prefix
      job.close_tag = '</' .. prefix .. 'entry>'
    end
    local close = job.close_tag
    local e = buf:find(close, s, true)
    if not e then
      if #buf - s + 1 > Pages.MAX_ENTRY_BYTES then
        local n = find_entry(buf, s + 1)
        if n then
          pos = n
        else
          local keep = buf:sub(-16)
          job.buf_at = job.buf_at + #buf - #keep
          job.buf = keep
          job.pos = 1
          job.in_entry, job.waiting = false, true
          return job.full and 'done' or 'more'
        end
        job.in_entry, job.waiting = false, true
      end
      break
    end
    local stop = e + #close - 1
    local slice = buf:sub(s, stop)
    pos = e + #close
    job.in_entry = false
    job.page_entries = job.page_entries + 1
    job.page_bytes = job.page_bytes + #slice
    if #feed.pages == 1 and not job.waiting then
      job.first_parts[#job.first_parts + 1] = slice
    end
    if job.page_entries >= job.per_page or job.page_bytes >= Pages.MAX_PAGE_BYTES then
      job.waiting = true
    end
  end
  local consumed = pos - 1
  if consumed > 0 then
    job.buf = buf:sub(pos)
    job.buf_at = job.buf_at + consumed
    job.pos = 1
  else
    job.buf = buf
    job.pos = pos
  end
  return job.full and 'done' or 'more'
end

Pages.finish = function(job)
  local feed = job.feed
  if not job.header_done then
    local whole = Stream.parse(job.buf, job.base)
    if not whole then
      return nil, 'malformed'
    end
    return whole
  end
  if job.in_entry and not job.full then
    return nil, 'malformed'
  end
  if not job.full then
    take(feed, tail(job.buf, job.base))
  end
  if #job.first_parts > 0 then
    local parsed = Stream.parse('<feed>' .. table.concat(job.first_parts) .. '</feed>', job.base)
    if parsed then
      for _, e in ipairs(parsed.entries) do
        if #feed.entries < Stream.MAX_ENTRIES then
          feed.entries[#feed.entries + 1] = e
        end
      end
    else
      for _, slice in ipairs(job.first_parts) do
        local entries = (Stream.parse(slice, job.base) or {}).entries
        if entries and entries[1] then
          feed.entries[#feed.entries + 1] = entries[1]
        end
      end
    end
    job.first_parts = {}
  end
  feed.tail = job.buf_at
  feed.page_next = feed.pages[2] and 2 or nil
  return feed
end

Pages.open = function(backend, name, base, per_page)
  local job, err = Pages.start(backend, name, base, per_page)
  if not job then
    return nil, err
  end
  local state = Pages.step(job)
  while state == 'more' do
    state = Pages.step(job)
  end
  return Pages.finish(job)
end

Pages.page = function(backend, feed, page, per_page)
  local first = feed.pages and feed.pages[page]
  if not first then
    return nil
  end
  local reader = Reader.new(backend, feed.file)
  if not reader then
    return nil
  end
  local last = feed.pages[page + 1] or feed.tail or reader.size
  local text = reader:range(first, last)
  local parsed = Stream.parse('<feed>' .. text .. '</feed>', feed.base)
  if parsed then
    local entries = parsed.entries
    local cap = per_page or 64
    for i = #entries, cap + 1, -1 do
      entries[i] = nil
    end
    return entries
  end
  local entries, at = {}, 1
  while #entries < (per_page or 64) do
    local s, _, prefix = find_entry(text, at)
    local e = s and text:find('</' .. prefix .. 'entry>', s, true)
    if not e then
      break
    end
    local entry = (Stream.parse(text:sub(s, e + 7 + #prefix), feed.base) or {}).entries
    if entry and entry[1] then
      entries[#entries + 1] = entry[1]
    end
    at = e + 8 + #prefix
  end
  return entries
end

return Pages
