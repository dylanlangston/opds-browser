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
  local a, b = buf:find('<entry[%s>/]', init)
  local c, d = buf:find('<[%w%._%-]+:entry[%s>/]', init)
  local s, e
  if a and c then
    s, e = c < a and c or a, c < a and d or b
  else
    s, e = c and c or a, c and d or b
  end
  if not s then
    return nil
  end
  local prefix = buf:sub(s, e):match('^<([%w%._%-]+:)') or ''
  return s, e, prefix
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

local skip = function(buf, buf_at)
  local n = find_entry(buf, 2)
  if n then
    return buf:sub(n), buf_at + n - 1
  end
  local keep = 16
  return buf:sub(-keep), buf_at + #buf - keep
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
    header_done = false,
    in_entry = false,
    waiting = false,
    full = false,
    page_entries = 0,
    page_bytes = 0,
  }
end

Pages.step = function(job)
  local feed, base = job.feed, job.base
  local chunk = job.reader:read(Pages.STEP_BYTES)
  if not chunk then
    return 'done'
  end
  job.buf = job.buf .. chunk
  while true do
    local s, _, prefix = find_entry(job.buf)
    if not s then
      break
    end
    if not job.header_done then
      take(feed, header(job.buf:sub(1, s - 1), base))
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
    job.buf = job.buf:sub(s)
    job.buf_at = job.buf_at + s - 1
    job.in_entry = true
    local e = job.buf:find('</' .. (prefix or '') .. 'entry>', 1, true)
    if not e then
      if #job.buf > Pages.MAX_ENTRY_BYTES then
        job.buf, job.buf_at = skip(job.buf, job.buf_at)
        job.in_entry, job.waiting = false, true
      end
      break
    end
    local slice = job.buf:sub(1, e + 7 + #(prefix or ''))
    job.buf = job.buf:sub(e + 8 + #(prefix or ''))
    job.buf_at = job.buf_at + e + 7 + #(prefix or '')
    job.in_entry = false
    job.page_entries = job.page_entries + 1
    job.page_bytes = job.page_bytes + #slice
    if #feed.pages == 1 and not job.waiting then
      local entries = (Stream.parse(slice, base) or {}).entries
      if entries and entries[1] then
        feed.entries[#feed.entries + 1] = entries[1]
      end
    end
    if job.page_entries >= job.per_page or job.page_bytes >= Pages.MAX_PAGE_BYTES then
      job.waiting = true
    end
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
  local text, entries, at = reader:range(first, last), {}, 1
  while #entries < (per_page or 64) do
    local s, _, prefix = find_entry(text, at)
    local e = s and text:find('</' .. (prefix or '') .. 'entry>', s, true)
    if not e then
      break
    end
    local entry = (Stream.parse(text:sub(s, e + 7 + #(prefix or '')), feed.base) or {}).entries
    if entry and entry[1] then
      entries[#entries + 1] = entry[1]
    end
    at = e + 8 + #(prefix or '')
  end
  return entries
end

return Pages
