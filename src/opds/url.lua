local URL = {}

local normalize = function(segs)
  local out = {}
  for _, seg in ipairs(segs) do
    if seg == '..' then
      table.remove(out)
    elseif seg ~= '.' and seg ~= '' then
      out[#out + 1] = seg
    end
  end
  return out
end

local split = function(s)
  local out = {}
  for part in (s or ''):gmatch('[^/]+') do
    out[#out + 1] = part
  end
  return out
end

local cache_base, cache_scheme, cache_auth, cache_path, cache_dir

local parse_base = function(base)
  if base == cache_base then
    return cache_scheme, cache_auth, cache_path, cache_dir
  end
  local scheme, auth, path = (base or ''):match('^(%a[%w+.-]*)://([^/?#]*)([^#]*)')
  cache_base, cache_scheme, cache_auth, cache_path = base, scheme, auth, path
  cache_dir = scheme and (path:match('^(.*/)') or '/') or nil
  return cache_scheme, cache_auth, cache_path, cache_dir
end

URL.resolve = function(base, href)
  if not href or href == '' then
    return base
  end
  local colon = href:find(':', 1, true)
  if colon and href:match('^%a[%w+.-]*:') then
    return href
  end
  local scheme, auth, path, dir = parse_base(base)
  if not scheme then
    return href
  end
  if href:sub(1, 2) == '//' then
    return scheme .. ':' .. href
  end
  if href:sub(1, 1) == '/' then
    return scheme .. '://' .. auth .. href
  end
  local switch = href:sub(1, 1)
  if switch == '?' or switch == '#' then
    local keep = switch == '?' and path:gsub('[?#].*$', '') or path:gsub('#.*$', '')
    return scheme .. '://' .. auth .. keep .. href
  end
  local joined = dir .. href
  local tail = joined:match('([?#].*)$') or ''
  local body = joined:sub(1, #joined - #tail)
  if not body:find('//', 1, true) and not body:find('/.', 1, true) then
    return scheme .. '://' .. auth .. body .. tail
  end
  local segs = normalize(split(body))
  local slash = body:sub(-1) == '/' and #segs > 0 and '/' or ''
  return scheme .. '://' .. auth .. '/' .. table.concat(segs, '/') .. slash .. tail
end

URL.urlencode = function(s)
  return (tostring(s):gsub('[^%w%-%._~]', function(c)
    return string.format('%%%02X', c:byte())
  end))
end

return URL
