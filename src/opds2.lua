local Json = dofile('src/opds/json.lua')
local Feed = dofile('src/opds2/feed.lua')
local Reader = dofile('src/opds/reader.lua')

local OPDS2 = {}

OPDS2.MAX_BYTES = Json.MAX_BYTES
OPDS2.MAX_ENTRIES = Feed.MAX_ENTRIES
OPDS2.paginate = Feed.paginate

OPDS2.parse_value = function(value, base, null, opts)
  return Feed.parse(value, base, null, opts)
end

OPDS2.parse = function(text, base, ctx, opts)
  if type(text) ~= 'string' then
    return nil, 'malformed'
  end
  local value, err, null = Json.decode(text, ctx)
  if value == nil then
    return nil, err or 'malformed'
  end
  return Feed.parse(value, base, null, opts)
end

OPDS2.read_file = function(backend, name, base, ctx, opts)
  local reader = Reader.new(backend, name)
  if not reader then
    return nil, 'io_error'
  end
  if reader.size == 0 then
    return nil, 'empty'
  end
  if reader.size > Json.MAX_BYTES then
    return nil, 'too_large'
  end
  local parts, at = {}, 0
  while at < reader.size do
    local chunk = reader:read(math.min(65536, reader.size - at))
    if not chunk or chunk == '' then
      break
    end
    parts[#parts + 1] = chunk
    at = at + #chunk
  end
  if at == 0 then
    return nil, 'empty'
  end
  if at < reader.size then
    return nil, 'io_error'
  end
  local text = table.concat(parts)
  if text:sub(1, 3) == '\239\187\191' then
    text = text:sub(4)
  end
  return OPDS2.parse(text, base, ctx, opts)
end

return OPDS2
