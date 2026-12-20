local mimetypes = VENDOR.mimetypes

local Mime = {}

local PREFERRED = {
  ['application/epub+zip'] = 'epub',
  ['application/pdf'] = 'pdf',
  ['application/x-mobipocket-ebook'] = 'mobi',
  ['application/vnd.amazon.ebook'] = 'azw',
  ['application/x-fictionbook+xml'] = 'fb2',
  ['application/vnd.comicbook+zip'] = 'cbz',
  ['application/vnd.comicbook-rar'] = 'cbr',
  ['application/x-cbz'] = 'cbz',
  ['application/x-cbr'] = 'cbr',
  ['application/x-djvu'] = 'djvu',
  ['image/vnd.djvu'] = 'djvu',
  ['application/rtf'] = 'rtf',
  ['text/plain'] = 'txt',
  ['text/html'] = 'html',
  ['application/xhtml+xml'] = 'xhtml',
}

local ext_by_mime = (function()
  local by = {}
  for ext, mime in pairs(mimetypes.copy().extensions) do
    by[mime] = by[mime] or {}
    table.insert(by[mime], ext)
  end
  for mime, list in pairs(by) do
    local named = function(ext)
      return mime:find(ext, 1, true) ~= nil
    end
    table.sort(list, function(a, b)
      if named(a) ~= named(b) then
        return named(a)
      end
      if #a ~= #b then
        return #a < #b
      end
      return a < b
    end)
  end
  return by
end)()

local base_of = function(mime)
  local base = tostring(mime or ''):match('^([^;]+)') or ''
  return base:lower():match('^%s*(.-)%s*$')
end

Mime.extension = function(mime, href)
  local base = base_of(mime)
  local from_url = tostring(href or ''):match('%.([%w]+)$')
  from_url = from_url and from_url:lower()
  if base == '' or base == 'application/octet-stream' then
    return from_url
  end
  if PREFERRED[base] then
    return PREFERRED[base]
  end
  local list = ext_by_mime[base]
  local subtype = base:match('/([^/+]+)')
  if list and subtype then
    for _, ext in ipairs(list) do
      if ext == subtype then
        return ext
      end
    end
  end
  if list then
    return list[1]
  end
  return from_url
end

Mime.label = function(mime)
  if type(mime) ~= 'string' or mime == '' then
    return ''
  end
  local ext = Mime.extension(mime)
  return ext and ext:upper() or ''
end

return Mime
