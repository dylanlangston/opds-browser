-- Range-part book download with redirect, content and final-size checks.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local MODELS = dofile('src/models.lua')
local NET = dofile('src/net.lua')
local LOG = dofile('src/log.lua')
local ALERT = dofile('src/ui/alert.lua')

local PART = 131072
local MAX_PARTS = 400

local Download = {}

local EXT3 = {
  djvu = 'dju',
  epub = 'epu',
  html = 'htm',
  jpeg = 'jpg',
  mobi = 'mob',
  xhtml = 'xht',
}
local short_hash = function(text)
  local h = 0
  for i = 1, #text do
    h = (h * 131 + text:byte(i)) % 65536
  end
  return string.format('%04x', h)
end
local file_stem = function(title, href)
  local s = tostring(title or ''):lower()
  s = s:gsub('[^a-z0-9]+', ''):gsub('^0+', '')
  if s == '' then
    s = 'book'
  end
  return s:sub(1, 4) .. short_hash(tostring(title or '') .. '|' .. tostring(href or ''))
end

local file_extension = function(acq)
  local ext = MODELS.extension(acq.type, acq.href)
  ext = tostring(ext or ''):lower():gsub('[^a-z0-9]', '')
  if ext == '' then
    return '.bin'
  end
  return '.' .. (EXT3[ext] or ext:sub(1, 3))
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
  if ext ~= '.epub' or body:sub(1, 2) == 'PK' then
    return false
  end
  local encoding = tostring(NET.header(headers, 'content-encoding') or ''):lower()
  return encoding == '' or encoding == 'identity'
end

local target_name = function(book)
  return file_stem(book.title, book.href) .. file_extension(book)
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
    H.toast(H.T('book.failed'))
    H.invalidate()
    return
  end
  local name = target_name(book)
  local begin
  begin = function()
    LOG.info('download', 'start ' .. name .. ' <- ' .. book.href)
    S.download = MODELS.Download:new({ name = name, status = 'running' })
    local offset, parts = 0, 0
    local finish
    finish = function(err)
      if not err and S.download.total then
        local sized, size = pcall(function()
          return tonumber(folder:size(name) or 0)
        end)
        if not sized or size < S.download.total then
          err = true
        end
      end
      if err then
        LOG.error('download', 'failed ' .. name)
        S.download.status = 'error'
        H.toast(H.T('book.failed'))
        pcall(function()
          folder:remove(name)
        end)
      else
        LOG.info('download', 'done ' .. name .. ' ' .. tostring(S.download.bytes) .. ' bytes')
        S.download.status = 'done'
        H.toast(H.T('book.saved', { name = name }))
      end
      H.invalidate()
    end
    local step
    step = function()
      parts = parts + 1
      if parts > MAX_PARTS then
        return finish(true)
      end
      local range = { Range = 'bytes=' .. offset .. '-' .. (offset + PART - 1) }
      H.request(book.href, function(body, err, headers, nbytes, status)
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
          local first, total
          if cr then
            first, _, total = tostring(cr):match('bytes%s+(%d+)%-(%d+)/(%d+)')
          end
          if status == 200 and offset > 0 then
            folder:remove(name)
            offset, S.download.total = 0, 0
          elseif status == 206 and not cr then
            return nil
          elseif first and tonumber(first) ~= offset then
            return nil
          end
          local wrote = offset == 0 and folder:write(name, body) or folder:append(name, body)
          if not wrote then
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
        if not fine or saved ~= 'more' then
          return finish(not fine or saved ~= 'done')
        end
        step()
      end, range)
    end
    step()
  end
  if folder:exists(name) then
    return ALERT.yesno({
      title = H.T('book.download'),
      message = H.T('book.redownload', { name = name }),
      on_yes = begin,
    })
  end
  begin()
end

return Download
