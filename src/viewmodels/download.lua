-- Range-part book download with redirect, content and final-size checks.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local MODELS = dofile('src/models.lua')
local NET = dofile('src/net.lua')
local LOG = dofile('src/log.lua')
local ALERT = dofile('src/ui/alert.lua')

local PART = 131072
local MAX_PARTS = 2000

local Download = {}

local MAX_NAME = 128
local RESERVED = {}
for _, name in ipairs({
  'CON',
  'PRN',
  'AUX',
  'NUL',
  'COM1',
  'COM2',
  'COM3',
  'COM4',
  'COM5',
  'COM6',
  'COM7',
  'COM8',
  'COM9',
  'LPT1',
  'LPT2',
  'LPT3',
  'LPT4',
  'LPT5',
  'LPT6',
  'LPT7',
  'LPT8',
  'LPT9',
}) do
  RESERVED[name] = true
end

local truncate = function(s, limit)
  if #s <= limit then
    return s
  end
  local cut = limit
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 128 or b >= 192 then
      break
    end
    cut = cut - 1
  end
  return s:sub(1, cut)
end

local trim_edges = function(s)
  return (s:gsub('^[%s%.]+', ''):gsub('[%s%.]+$', ''))
end

local avoid_reserved = function(s)
  local dot = s:find('.', 1, true)
  local head = dot and s:sub(1, dot - 1) or s
  if RESERVED[head:upper()] then
    return head .. '_' .. s:sub(#head + 1)
  end
  return s
end

local file_stem = function(title, limit)
  local s = tostring(title or '')
  s = s:gsub('%c', ' '):gsub('[\\/:*?"<>|~]', ' '):gsub('%s+', ' ')
  s = trim_edges(s)
  if s == '' then
    s = 'book'
  end
  if #s > limit then
    s = trim_edges(truncate(s, limit))
    if s == '' then
      s = 'book'
    end
  end
  s = avoid_reserved(s)
  if #s > limit then
    s = trim_edges(truncate(s, limit))
    if s == '' then
      s = 'book'
    end
  end
  return s
end

local file_extension = function(acq)
  local ext = MODELS.extension(acq.type, acq.href)
  ext = tostring(ext or ''):lower():gsub('[^a-z0-9]', '')
  if ext == '' then
    return '.bin'
  end
  return '.' .. ext:sub(1, 16)
end
local looks_html = function(body, headers)
  local ct = tostring(NET.header(headers, 'content-type') or ''):lower()
  if ct:find('text/html', 1, true) then
    return true
  end
  local head = body:sub(1, 256):lower()
  return head:find('<!doctype html', 1, true) ~= nil or head:find('<html', 1, true) ~= nil
end

local bad_ebook = function(body, headers, ext)
  if (ext ~= '.epub' and ext ~= '.epu') or body:sub(1, 2) == 'PK' then
    return false
  end
  local encoding = tostring(NET.header(headers, 'content-encoding') or ''):lower()
  return encoding == '' or encoding == 'identity'
end

local target_name = function(book)
  local ext = file_extension(book)
  return file_stem(book.title, MAX_NAME - #ext) .. ext
end
local active_cancel = nil
local extend_budget = function()
  pcall(function()
    S.ctx.budget:extend()
  end)
end

Download.cancel = function()
  if active_cancel then
    active_cancel()
  end
end

Download.start = function()
  local book = S.book
  if not book or book.href == '' then
    H.toast(H.T('book.no_file'))
    H.invalidate()
    return
  end
  if S.download and S.download.status == 'running' then
    return
  end
  local ok, folder = pcall(function()
    return S.ctx.files:folder(S.settings.folder)
  end)
  if not ok or not folder then
    LOG.warn('download', 'folder ' .. tostring(S.settings.folder) .. ' unavailable: ' .. tostring(folder))
    H.toast(H.T('book.failed'))
    H.invalidate()
    return
  end
  local name = target_name(book)
  local has_old = false
  local exists_ok, exists = pcall(function()
    return folder:exists(name)
  end)
  if not exists_ok then
    H.toast(H.T('book.failed'))
    H.invalidate()
    return
  end
  has_old = exists and true or false
  local begin
  begin = function()
    LOG.info('download', 'start ' .. name .. ' <- ' .. book.href)
    S.download = MODELS.Download:new({ name = name, status = 'running' })
    local offset, parts = 0, 0
    local job_cancel, cancelled = nil, false
    local use_temp = has_old and type(folder.read) == 'function' and type(folder.write) == 'function'
    local target = name
    if use_temp then
      target = name:gsub('%.[^.]*$', '.tmp')
      if target == name then
        target = name .. '.tmp'
      end
    end
    local finish
    finish = function(err)
      if cancelled then
        return
      end
      active_cancel = nil
      if not err and (S.download.total or 0) > 0 then
        local sized, size = pcall(function()
          return tonumber(folder:size(target) or 0)
        end)
        if not sized or size < S.download.total then
          err = true
        end
      end
      if not err and use_temp then
        local copied = pcall(function()
          local sized, size = pcall(function()
            return tonumber(folder:size(target) or 0)
          end)
          if not sized or not size or size <= 0 then
            error('empty')
          end
          local at, first = 0, true
          while at < size do
            local chunk = folder:read(target, at, math.min(32768, size - at))
            if type(chunk) ~= 'string' or chunk == '' then
              error('read')
            end
            local wrote
            if first then
              first = false
              wrote = folder:write(name, chunk)
            else
              wrote = folder:append(name, chunk)
            end
            if not wrote then
              error('write')
            end
            at = at + #chunk
          end
          if at < size then
            error('short')
          end
        end)
        if not copied then
          err = true
        end
      end
      if target ~= name then
        pcall(function()
          folder:remove(target)
        end)
      end
      if err then
        LOG.error('download', 'failed ' .. name .. ' ' .. tostring(err))
        S.download.status = 'error'
        H.toast(H.T('book.failed'))
        if target == name then
          pcall(function()
            folder:remove(name)
          end)
        end
      else
        LOG.info('download', 'done ' .. name .. ' ' .. tostring(S.download.bytes) .. ' bytes')
        S.download.status = 'done'
        H.toast(H.T('book.saved', { name = name }))
      end
      H.invalidate()
    end
    local stop = function()
      if cancelled then
        return
      end
      cancelled = true
      active_cancel = nil
      if job_cancel then
        pcall(job_cancel)
        job_cancel = nil
      end
      pcall(function()
        folder:remove(target)
      end)
      S.download = nil
      H.invalidate()
    end
    active_cancel = stop
    local step
    step = function()
      if cancelled then
        return
      end
      parts = parts + 1
      if parts > MAX_PARTS then
        return finish(true)
      end
      local accept = book.type ~= '' and book.type or '*/*'
      local range = {
        Range = 'bytes=' .. offset .. '-' .. (offset + PART - 1),
        ['Accept'] = accept,
      }
      job_cancel = H.request(book.href, function(body, err, headers, nbytes, status)
        job_cancel = nil
        if cancelled then
          return
        end
        extend_budget()
        local ext = file_extension(book)
        local html_book = tostring(book.type or ''):lower():find('html', 1, true) ~= nil
        local fine, saved = pcall(function()
          if err or not body or body == '' or (not html_book and looks_html(body, headers)) then
            return nil
          end
          if offset == 0 and bad_ebook(body, headers, ext) then
            return nil
          end
          local cr = NET.header(headers, 'content-range')
          local first, last, total
          if cr then
            local raw = tostring(cr)
            local f, l, t = raw:match('^bytes%s+(%d+)%-(%d+)/(%d+)$')
            if not f then
              f, l = raw:match('^bytes%s+(%d+)%-(%d+)/%*$')
              t = nil
            end
            if not f then
              return nil
            end
            first, last, total = tonumber(f), tonumber(l), tonumber(t)
            if not first or not last or last < first then
              return nil
            end
            if total and (total < last + 1 or total < 1) then
              return nil
            end
          end
          if status == 200 and offset > 0 then
            folder:remove(target)
            offset, S.download.total = 0, 0
          elseif status == 206 and not cr then
            return nil
          elseif status == 206 and cr then
            if first ~= offset then
              return nil
            end
            if #body > last - first + 1 then
              return nil
            end
            if total and offset + #body > total then
              return nil
            end
          elseif cr and first ~= offset then
            return nil
          end
          local wrote, werr
          if offset == 0 then
            wrote, werr = folder:write(target, body)
          else
            wrote, werr = folder:append(target, body)
          end
          if not wrote then
            LOG.warn('download', 'write failed ' .. tostring(werr))
            return nil
          end
          total = tonumber(total)
          if total then
            S.download.total = math.floor(total)
          end
          offset = offset + #body
          S.download.bytes = math.floor(offset)
          H.invalidate()
          if not cr then
            if nbytes and nbytes > #body then
              return 'truncated'
            end
            return 'done'
          end
          if total and offset >= total then
            return 'done'
          end
          return 'more'
        end)
        if cancelled then
          return
        end
        if not fine or saved ~= 'more' then
          return finish(not fine or saved ~= 'done')
        end
        step()
      end, range)
    end
    step()
  end
  if has_old then
    return ALERT.yesno({
      title = H.T('book.download'),
      message = H.T('book.redownload', { name = name }),
      on_yes = begin,
    })
  end
  begin()
end

return Download
