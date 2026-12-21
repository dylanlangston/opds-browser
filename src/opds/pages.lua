-- Paginated feed file: scan once for page offsets, then load one page at a time.
local Reader = dofile('src/opds/reader.lua')
local Stream = dofile('src/opds/stream.lua')
local LOG = dofile('src/log.lua')

local Pages = {}

Pages.MAX_ENTRY_BYTES = 65536
Pages.MAX_PAGE_BYTES = 131072
Pages.MAX_PAGES = 512
Pages.STEP_BYTES = 16384
Pages.MAX_HEADER_BYTES = 65536
Pages.MAX_GAP_BYTES = 8192
local KEEP = 64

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
  if meta.base then
    feed.base = meta.base
  end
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
    feed = { entries = {}, pages = {}, ends = {}, base = base, file = name, page = 1 },
    buf = '',
    buf_at = 0,
    pos = 1,
    eof = false,
    header_done = false,
    header_keep = '',
    in_entry = false,
    entry_abs = 0,
    close_tag = '',
    waiting = false,
    full = false,
    page_entries = 0,
    page_bytes = 0,
    current_page = 0,
    first_parts = {},
    gap_keep = '',
    size = reader.size,
  }
end

local drop = function(job, n)
  if n <= 0 then
    return
  end
  job.buf = job.buf:sub(n + 1)
  job.buf_at = job.buf_at + n
  job.pos = 1
end

local skip_entry = function(job)
  if #job.feed.pages > 0 then
    job.waiting = true
  end
  job.gap_keep = ''
end

local actionable = function(job, buf, s, stop)
  local parsed = Stream.parse(buf:sub(s, stop), job.base)
  return parsed ~= nil and #parsed.entries > 0
end

local accept = function(job, buf, s, stop)
  local feed = job.feed
  local start_abs = job.buf_at + s - 1
  local end_abs = job.buf_at + stop
  local len = stop - s + 1
  if #feed.pages == 0 then
    feed.pages[1] = start_abs
    job.current_page = 1
    job.page_entries, job.page_bytes = 0, 0
    job.waiting = false
  elseif job.waiting then
    if #feed.pages >= Pages.MAX_PAGES then
      job.full = true
      return false
    end
    feed.pages[#feed.pages + 1] = start_abs
    job.current_page = #feed.pages
    job.page_entries, job.page_bytes = 0, 0
    job.waiting = false
  end
  job.page_entries = job.page_entries + 1
  job.page_bytes = job.page_bytes + len
  feed.ends[job.current_page] = end_abs
  if job.current_page == 1 then
    job.first_parts[#job.first_parts + 1] = buf:sub(s, stop)
  end
  if job.page_entries >= job.per_page or job.page_bytes >= Pages.MAX_PAGE_BYTES then
    job.waiting = true
  end
  return true
end

local capture_gap = function(job, buf, drop_n)
  if #job.gap_keep < Pages.MAX_GAP_BYTES then
    local add = math.min(Pages.MAX_GAP_BYTES - #job.gap_keep, drop_n)
    job.gap_keep = job.gap_keep .. buf:sub(1, add)
  end
  drop(job, drop_n)
end

Pages.step = function(job)
  if job.full then
    return 'done'
  end
  if not job.eof then
    local chunk = job.reader:read(Pages.STEP_BYTES)
    if chunk and chunk ~= '' then
      job.buf = job.buf .. chunk
    else
      job.eof = true
    end
  end
  local buf = job.buf
  local pos = job.pos or 1
  while true do
    if job.full then
      break
    end
    if job.in_entry then
      local close = job.close_tag
      local e = buf:find(close, 1, true)
      local stop = e and (e + #close - 1) or nil
      if stop and stop > Pages.MAX_ENTRY_BYTES then
        stop = nil
      end
      if stop then
        local ok = true
        if actionable(job, buf, 1, stop) then
          ok = accept(job, buf, 1, stop)
        end
        pos = stop + 1
        job.in_entry = false
        if not ok then
          break
        end
      elseif #buf > Pages.MAX_ENTRY_BYTES then
        local n = find_entry(buf, 2)
        job.in_entry = false
        if n then
          drop(job, n - 1)
          buf = job.buf
          pos = 1
          skip_entry(job)
        else
          drop(job, #buf - KEEP)
          buf = job.buf
          pos = 1
          skip_entry(job)
          break
        end
      else
        break
      end
    else
      local s, _, prefix = find_entry(buf, pos)
      if s then
        if not job.header_done then
          local cap = Pages.MAX_HEADER_BYTES
          local text = job.header_keep
          if #text < cap then
            text = text .. buf:sub(1, math.min(cap - #text, s - 1))
          end
          local meta = header(text, job.base)
          take(job.feed, meta)
          if meta and meta.base then
            job.base = meta.base
          end
          job.header_done = true
          job.header_keep = ''
        end
        job.gap_keep = ''
        local close = '</' .. prefix .. 'entry>'
        local e = buf:find(close, s, true)
        local stop = e and (e + #close - 1) or nil
        if stop and stop - s + 1 > Pages.MAX_ENTRY_BYTES then
          stop = nil
        end
        if stop then
          if actionable(job, buf, s, stop) then
            local ok = accept(job, buf, s, stop)
            pos = stop + 1
            if not ok then
              break
            end
          else
            pos = stop + 1
          end
        elseif #buf - s + 1 > Pages.MAX_ENTRY_BYTES then
          local n = find_entry(buf, s + 1)
          if n then
            drop(job, n - 1)
            buf = job.buf
            pos = 1
            skip_entry(job)
          else
            if #buf > KEEP then
              drop(job, #buf - KEEP)
              buf = job.buf
            end
            pos = 1
            skip_entry(job)
            break
          end
        else
          if s > 1 then
            drop(job, s - 1)
            buf = job.buf
            pos = 1
          end
          job.in_entry = true
          job.entry_abs = job.buf_at
          job.close_tag = close
          break
        end
      else
        if pos > 1 then
          drop(job, pos - 1)
          buf = job.buf
          pos = 1
        end
        if not job.header_done then
          if #buf > KEEP then
            local drop_n = #buf - KEEP
            local have = #job.header_keep
            if have < Pages.MAX_HEADER_BYTES then
              local add = math.min(drop_n, Pages.MAX_HEADER_BYTES - have)
              job.header_keep = job.header_keep .. buf:sub(1, add)
            end
            drop(job, drop_n)
            buf = job.buf
            pos = 1
          end
        elseif #buf > Pages.MAX_GAP_BYTES + KEEP then
          capture_gap(job, buf, #buf - KEEP)
          buf = job.buf
          pos = 1
        end
        break
      end
    end
  end
  if not job.in_entry and not job.full and pos > 1 then
    drop(job, pos - 1)
  end
  if job.full then
    return 'done'
  end
  if job.eof then
    return 'done'
  end
  return 'more'
end

Pages.finish = function(job)
  local feed = job.feed
  if not job.header_done then
    local whole = Stream.parse(job.header_keep .. job.buf, job.base)
    if not whole then
      return nil, 'malformed'
    end
    return whole
  end
  if job.in_entry and not job.full then
    return nil, 'malformed'
  end
  if not job.full then
    take(feed, tail(job.gap_keep .. job.buf, job.base))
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
  feed.tail = job.size or job.buf_at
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
  local last = (feed.ends and feed.ends[page]) or feed.pages[page + 1] or feed.tail or reader.size
  last = math.min(last, first + Pages.MAX_PAGE_BYTES + Pages.MAX_ENTRY_BYTES, reader.size)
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
