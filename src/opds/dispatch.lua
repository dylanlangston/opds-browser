local OPDS2 = dofile('src/opds2.lua')

local Dispatch = {}

local header = function(headers, name)
  if type(headers) ~= 'table' then
    return nil
  end
  local wanted = name:lower()
  for key, value in pairs(headers) do
    if tostring(key):lower() == wanted then
      return value
    end
  end
  return nil
end

local media_type = function(headers)
  local raw = header(headers, 'content-type')
  if type(raw) ~= 'string' then
    return ''
  end
  return raw:lower():match('^%s*([^;%s]+)') or ''
end

local kind_from_type = function(mt)
  if mt == '' then
    return nil
  end
  if
    mt == 'application/json'
    or mt == 'application/opds+json'
    or mt == 'application/opds-publication+json'
    or mt:match('%+json$')
  then
    return 'json'
  end
  if
    mt == 'application/atom+xml'
    or mt == 'application/xml'
    or mt == 'text/xml'
    or mt == 'application/opds+xml'
    or mt:match('+xml$')
  then
    return 'xml'
  end
  return nil
end

local sniff = function(backend, name)
  if not backend or not name then
    return nil
  end
  local ok, data = pcall(backend.read, backend, name, 0, 256)
  if not ok or type(data) ~= 'string' then
    return nil
  end
  if data:sub(1, 3) == '\239\187\191' then
    data = data:sub(4)
  end
  local c = data:match('^%s*(.)')
  if c == '{' or c == '[' then
    return 'json'
  end
  if c == '<' then
    return 'xml'
  end
  return nil
end

Dispatch.header = header

Dispatch.kind = function(headers, backend, name)
  local kind = kind_from_type(media_type(headers))
  if kind then
    return kind
  end
  return sniff(backend, name) or 'xml'
end

Dispatch.parse_json_file = function(backend, name, base, ctx, headers)
  local opts = {}
  if media_type(headers) == 'application/opds-publication+json' then
    opts.publication = true
  end
  return OPDS2.read_file(backend, name, base, ctx, opts)
end

return Dispatch
