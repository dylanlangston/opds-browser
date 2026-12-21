local DataURL = {}

DataURL.MAX_BYTES = 1048576

local meta_of = function(url)
  return tostring(url or ''):match('^[Dd][Aa][Tt][Aa]:([^,]*)')
end

DataURL.mime = function(url)
  local meta = meta_of(url)
  if not meta then
    return nil
  end
  local mime = meta:match('^([^;]*)') or ''
  return mime:lower():match('^%s*(.-)%s*$')
end

DataURL.is = function(url)
  local mime = DataURL.mime(url)
  return mime ~= nil and mime ~= ''
end

local percent_decode = function(s)
  return (s:gsub('%%(%x%x)', function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

DataURL.decode = function(ctx, url)
  local meta, data = tostring(url or ''):match('^[Dd][Aa][Tt][Aa]:([^,]*),(.*)$')
  if not meta or not data then
    return nil
  end
  local mime = DataURL.mime(url)
  if not mime or mime:sub(1, 6) ~= 'image/' then
    return nil
  end
  local payload
  if meta:lower():find(';base64', 1, true) then
    if #data > DataURL.MAX_BYTES * 2 then
      return nil
    end
    local base64 = ctx and ctx.base64
    local decode = base64 and base64.decode
    if type(decode) ~= 'function' then
      return nil
    end
    local ok, bytes = pcall(decode, base64, (data:gsub('%s+', '')))
    if not ok or type(bytes) ~= 'string' then
      return nil
    end
    payload = bytes
  else
    payload = percent_decode(data)
  end
  if #payload > DataURL.MAX_BYTES then
    return nil
  end
  return payload, mime
end

return DataURL
