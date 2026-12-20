local Text = {}

Text.width = function(font, s)
  return font:measure(s) or 0
end
local measure = Text.width

local CACHE, COUNT, LIMIT = {}, 0, 256

local key_of = function(font, s, width)
  return (font.name or 'font') .. '\1' .. width .. '\1' .. s
end

local cached = function(key, make)
  local hit = CACHE[key]
  if hit then
    return hit
  end
  local value = make()
  if COUNT >= LIMIT then
    CACHE, COUNT = {}, 0
  end
  CACHE[key] = value
  COUNT = COUNT + 1
  return value
end

Text.wrap = function(font, s, width)
  return cached(key_of(font, s, width), function()
    local lines, line = {}, ''
    for word in tostring(s or ''):gmatch('%S+') do
      local trial = line == '' and word or line .. ' ' .. word
      if line ~= '' and measure(font, trial) > width then
        lines[#lines + 1] = line
        line = word
      else
        line = trial
      end
    end
    if line ~= '' then
      lines[#lines + 1] = line
    end
    return lines
  end)
end

Text.short = function(font, s, width)
  s = tostring(s or '')
  if measure(font, s) <= width then
    return s
  end
  return cached(key_of(font, s, width), function()
    local ell = '…'
    local count = utf8.len(s) or #s
    for n = count - 1, 1, -1 do
      local cut = utf8.offset(s, n + 1)
      if cut then
        local trial = s:sub(1, cut - 1) .. ell
        if measure(font, trial) <= width then
          return trial
        end
      end
    end
    return ell
  end)
end

Text.scrolled = function(font, s, width, offset)
  s = tostring(s or '')
  if s == '' then
    return ''
  end
  local source = s .. '    ' .. s
  local start = utf8.offset(source, (offset or 0) + 1) or 1
  local out = ''
  local i = start
  while i <= #source do
    local nxt = utf8.offset(source, 2, i) or (#source + 1)
    local ch = source:sub(i, nxt - 1)
    if measure(font, out .. ch) > width then
      break
    end
    out = out .. ch
    i = nxt
  end
  return out
end

return Text
