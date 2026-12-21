local Token = {}

Token.fail = function()
  error('invalid json', 0)
end

local utf8_char = function(cp)
  if cp < 0x80 then
    return string.char(cp)
  elseif cp < 0x800 then
    return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
  elseif cp < 0x10000 then
    return string.char(
      0xE0 + math.floor(cp / 0x1000),
      0x80 + math.floor((cp % 0x1000) / 0x40),
      0x80 + cp % 0x40
    )
  end
  return string.char(
    0xF0 + math.floor(cp / 0x40000),
    0x80 + math.floor((cp % 0x40000) / 0x1000),
    0x80 + math.floor((cp % 0x1000) / 0x40),
    0x80 + cp % 0x40
  )
end

Token.skip = function(text, at)
  return text:find('[^ \t\r\n]', at) or (#text + 1)
end

Token.string_at = function(text, at)
  local parts, pos = {}, at + 1
  while pos <= #text do
    local c = text:sub(pos, pos)
    if c == '"' then
      return table.concat(parts), pos + 1
    end
    if c == '\\' then
      local esc = text:sub(pos + 1, pos + 1)
      if esc == '"' or esc == '\\' or esc == '/' then
        parts[#parts + 1] = esc
        pos = pos + 2
      elseif esc == 'b' or esc == 'f' or esc == 'n' or esc == 'r' or esc == 't' then
        parts[#parts + 1] = ({ b = '\b', f = '\f', n = '\n', r = '\r', t = '\t' })[esc]
        pos = pos + 2
      elseif esc == 'u' then
        local hex = text:sub(pos + 2, pos + 5)
        if not hex:match('^%x%x%x%x$') then
          Token.fail()
        end
        local cp = tonumber(hex, 16)
        pos = pos + 6
        if cp >= 0xD800 and cp <= 0xDBFF then
          local next_hex = text:sub(pos + 2, pos + 5)
          if text:sub(pos, pos + 1) ~= '\\u' or not next_hex:match('^%x%x%x%x$') then
            Token.fail()
          end
          local low = tonumber(next_hex, 16)
          if low < 0xDC00 or low > 0xDFFF then
            Token.fail()
          end
          cp = 0x10000 + (cp - 0xD800) * 0x400 + (low - 0xDC00)
          pos = pos + 6
        elseif cp >= 0xDC00 and cp <= 0xDFFF then
          Token.fail()
        end
        parts[#parts + 1] = utf8_char(cp)
      else
        Token.fail()
      end
    elseif c:byte() < 32 then
      Token.fail()
    else
      parts[#parts + 1] = c
      pos = pos + 1
    end
  end
  Token.fail()
end

local scan_digits = function(text, at)
  repeat
    at = at + 1
  until not text:sub(at, at):match('%d')
  return at
end

Token.number_at = function(text, at)
  local start = at
  if text:sub(at, at) == '-' then
    at = at + 1
  end
  local c = text:sub(at, at)
  if c == '0' then
    at = at + 1
  elseif c:match('[1-9]') then
    at = scan_digits(text, at)
  else
    Token.fail()
  end
  if text:sub(at, at) == '.' then
    at = at + 1
    if not text:sub(at, at):match('%d') then
      Token.fail()
    end
    at = scan_digits(text, at)
  end
  local e = text:sub(at, at)
  if e == 'e' or e == 'E' then
    at = at + 1
    local sign = text:sub(at, at)
    if sign == '+' or sign == '-' then
      at = at + 1
    end
    if not text:sub(at, at):match('%d') then
      Token.fail()
    end
    at = scan_digits(text, at)
  end
  local n = tonumber(text:sub(start, at - 1))
  if not n or n ~= n or n == math.huge or n == -math.huge then
    Token.fail()
  end
  return n, at
end

return Token
