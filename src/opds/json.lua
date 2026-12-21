local Decode = dofile('src/opds/json_decode.lua')

local Json = {}

Json.MAX_BYTES = Decode.MAX_BYTES
Json.NULL = Decode.NULL

Json.available = function(ctx)
  local api = type(ctx) == 'table' and ctx.json or nil
  return type(api) == 'table' and type(api.decode) == 'function'
end

Json.decode = function(text, ctx)
  if type(text) ~= 'string' then
    return nil, 'malformed'
  end
  if #text > Json.MAX_BYTES then
    return nil, 'too_large'
  end
  if Json.available(ctx) then
    local api = ctx.json
    local ok, value, err = pcall(api.decode, api, text)
    if not ok or value == nil then
      return nil, 'malformed'
    end
    local marker = api.null
    if marker == nil then
      marker = Json.NULL
    end
    return value, nil, marker, true
  end
  local value, err = Decode.parse(text)
  if value == nil then
    return nil, err or 'malformed'
  end
  return value, nil, Decode.NULL, false
end

return Json
