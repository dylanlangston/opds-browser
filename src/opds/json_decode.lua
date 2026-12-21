local Token = dofile('src/opds/json_token.lua')

local Decode = {}

local NULL = setmetatable({}, {
  __tostring = function()
    return 'null'
  end,
})

Decode.NULL = NULL
Decode.MAX_BYTES = 1048576
Decode.MAX_DEPTH = 64

local parse_value

local function parse_object(text, at, depth)
  if depth >= Decode.MAX_DEPTH then
    Token.fail()
  end
  local obj = {}
  at = Token.skip(text, at + 1)
  if text:sub(at, at) == '}' then
    return obj, at + 1
  end
  while true do
    at = Token.skip(text, at)
    if text:sub(at, at) ~= '"' then
      Token.fail()
    end
    local key
    key, at = Token.string_at(text, at)
    at = Token.skip(text, at)
    if text:sub(at, at) ~= ':' then
      Token.fail()
    end
    local value
    value, at = parse_value(text, at + 1, depth + 1)
    obj[key] = value
    at = Token.skip(text, at)
    local sep = text:sub(at, at)
    if sep == '}' then
      return obj, at + 1
    end
    if sep ~= ',' then
      Token.fail()
    end
    at = at + 1
  end
end

local function parse_array(text, at, depth)
  if depth >= Decode.MAX_DEPTH then
    Token.fail()
  end
  local arr, n = {}, 0
  at = Token.skip(text, at + 1)
  if text:sub(at, at) == ']' then
    return arr, at + 1
  end
  while true do
    local value
    value, at = parse_value(text, at, depth + 1)
    n = n + 1
    arr[n] = value
    at = Token.skip(text, at)
    local sep = text:sub(at, at)
    if sep == ']' then
      return arr, at + 1
    end
    if sep ~= ',' then
      Token.fail()
    end
    at = at + 1
  end
end

parse_value = function(text, at, depth)
  at = Token.skip(text, at)
  local c = text:sub(at, at)
  if c == '{' then
    return parse_object(text, at, depth)
  elseif c == '[' then
    return parse_array(text, at, depth)
  elseif c == '"' then
    return Token.string_at(text, at)
  elseif c == 't' then
    if text:sub(at, at + 3) ~= 'true' then
      Token.fail()
    end
    return true, at + 4
  elseif c == 'f' then
    if text:sub(at, at + 4) ~= 'false' then
      Token.fail()
    end
    return false, at + 5
  elseif c == 'n' then
    if text:sub(at, at + 3) ~= 'null' then
      Token.fail()
    end
    return NULL, at + 4
  elseif c == '-' or c:match('%d') then
    return Token.number_at(text, at)
  end
  Token.fail()
end

Decode.parse = function(text)
  if type(text) ~= 'string' then
    return nil, 'malformed'
  end
  if #text > Decode.MAX_BYTES then
    return nil, 'too_large'
  end
  local ok, value, at = pcall(parse_value, text, 1, 0)
  if not ok then
    return nil, 'malformed'
  end
  at = Token.skip(text, at)
  if at <= #text then
    return nil, 'malformed'
  end
  return value
end

return Decode
